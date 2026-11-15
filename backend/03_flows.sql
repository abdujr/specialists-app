-- Buyer + provider flows: booking, escrow lifecycle, chat, custom requests, visits
create or replace function app.pay_ok(meth text) returns void language plpgsql set search_path=app,public,extensions as $$
begin
  if coalesce(app.cfg('payment_mode') #>> '{}','test') <> 'test' then perform app.err('Online payment is not connected yet','الدفع الإلكتروني لسه مش متفعل'); end if;
  if coalesce(meth,'') not in ('card','wallet','fawry') then perform app.err('Choose a payment method','اختار طريقة الدفع'); end if;
end $$;

create or replace function app.comm_pct(pr app.providers) returns numeric language sql stable set search_path=app,public,extensions as $$
  select case when pr.completed_orders < app.cfn('new_spec_free_orders') then 0
              when app.is_pro(pr) then app.cfn('pro_commission_pct') else app.cfn('commission_pct') end $$;

create or replace function app.chat_thread(b uuid, pid uuid) returns uuid language plpgsql set search_path=app,public,extensions as $$
declare t uuid;
begin
  select id into t from app.threads where buyer_id=b and provider_id=pid and kind='chat' limit 1;
  if t is null then insert into app.threads(buyer_id,provider_id,kind) values (b,pid,'chat') returning id into t; end if;
  return t;
end $$;

create or replace function app.sysmsg(th uuid, body text, k text default 'system', m jsonb default '{}') returns void language plpgsql set search_path=app,public,extensions as $$
begin
  insert into app.messages(thread_id,kind,body,meta) values (th,k,body,m);
  update app.threads set last_at=now() where id=th;
end $$;

create or replace function app.date_free(pr app.providers, d date, skip uuid default null) returns void language plpgsql set search_path=app,public,extensions as $$
begin
  if pr.mode<>'appointment' then return; end if;
  if d is null then perform app.err('Pick a date','اختار تاريخ'); end if;
  if d < current_date + pr.min_notice_days then perform app.err('This specialist needs at least '||pr.min_notice_days||' days notice','المتخصص محتاج إشعار قبلها بـ '||pr.min_notice_days||' يوم على الأقل'); end if;
  if pr.unavailable ? d::text or exists(select 1 from app.orders where provider_id=pr.id and date=d and status in ('deposit_paid','in_prep','balance_paid','delivered') and id is distinct from skip)
    then perform app.err('That date is no longer available','التاريخ ده مبقاش متاح'); end if;
end $$;

create or replace function app.bookable(u app.users, pr app.providers) returns void language plpgsql set search_path=app,public,extensions as $$
begin
  if u.status<>'active' then perform app.err('Your account is restricted. Contact support.','حسابك مقيد. تواصل مع الدعم.'); end if;
  if pr.id is null then perform app.err('Specialist not found','المتخصص مش موجود'); end if;
  if pr.user_id=u.id then perform app.err('You can''t book yourself','مينفعش تحجز من نفسك'); end if;
  if pr.status='pending' then perform app.err('This specialist is still pending verification and can''t be booked yet','المتخصص ده لسه تحت المراجعة ومينفعش يتحجز دلوقتي'); end if;
  if pr.status<>'verified' then perform app.err('This specialist is not taking bookings','المتخصص ده مش بيستقبل حجوزات'); end if;
end $$;

create or replace function app.ojson(o app.orders, viewer uuid) returns jsonb language plpgsql stable set search_path=app,public,extensions as $$
declare pr app.providers; b app.users; cat app.categories; role text; d app.disputes; j jsonb;
begin
  select * into pr from app.providers where id=o.provider_id; select * into b from app.users where id=o.buyer_id;
  select * into cat from app.categories where id=pr.category_id;
  select * into d from app.disputes where order_id=o.id order by id desc limit 1;
  role := case when viewer=o.buyer_id then 'buyer' when viewer=pr.user_id then 'provider' else 'admin' end;
  j := jsonb_build_object('id',o.id,'code',o.code,'title',o.title,'items',o.items,'total',o.total,'deposit_due',o.deposit_due,'paid',o.paid,'credit',o.credit,
    'status',o.status,'prev_status',o.prev_status,'date',o.date,'timeline',o.timeline,'details',o.details,'pending_change',o.pending_change,'stalled',o.stalled,
    'refund_amt',o.refund_amt,'allow_full',o.allow_full,'created_at',o.created_at,'delivered_at',o.delivered_at,'completed_at',o.completed_at,'cancel_reason',o.cancel_reason,
    'role',role,'event_id',o.event_id,'mode',pr.mode,'kind',pr.kind,'needs_address',cat.needs_address,'category_id',pr.category_id,
    'auto_complete_at', case when o.status='delivered' then o.delivered_at + (app.cfn('auto_complete_hours')||' hours')::interval end,
    'provider',jsonb_build_object('id',pr.id,'name',pr.name,'cover',pr.thumb,'safety_share',pr.safety_share) || case when o.paid>0 and o.status<>'awaiting_deposit' then jsonb_build_object('phone',pr.phone,'social',pr.social) else '{}' end,
    'buyer',jsonb_build_object('id',b.id,'name',split_part(b.name,' ',1),'rating',case when b.rating_count>0 then round(b.rating_sum/b.rating_count,1) end) || case when role<>'buyer' and o.paid>0 and o.status<>'awaiting_deposit' then jsonb_build_object('phone',b.phone,'full_name',b.name) else '{}' end,
    'has_address', o.address is not null,
    'address', case when role in ('buyer','admin') or o.paid>=o.total then o.address end,
    'thread_id', coalesce(o.thread_id,(select id from app.threads where buyer_id=o.buyer_id and provider_id=o.provider_id order by (kind='chat') desc limit 1)),
    'reviewed', exists(select 1 from app.reviews r where r.order_id=o.id and r.from_user=viewer),
    'dispute', case when d.id is not null then jsonb_build_object('reason',d.reason,'status',d.status,'role',d.role,'note',d.admin_note,'refund',d.refund_amt,'release',d.release_amt) end);
  if role<>'buyer' then j := j || jsonb_build_object('commission_pct',coalesce(o.commission_pct,app.comm_pct(pr)),'commission_amt',o.commission_amt,'payout_amt',o.payout_amt); end if;
  return j;
end $$;

-- money movements --------------------------------------------------------------
create or replace function app.refund(o app.orders, amt numeric, note text) returns void language plpgsql set search_path=app,public,extensions as $$
begin
  if amt<=0 then return; end if;
  perform app.tx(o.id,null,o.buyer_id,o.provider_id,'refund',amt,null,note);
  update app.orders set refund_amt=refund_amt+amt where id=o.id;
  perform app.notify(o.buyer_id,'Refund on the way','EGP '||amt||' for order '||o.code||' is being refunded. Refunds take '||(app.cfg('refund_days')#>>'{}')||'.','order:'||o.id);
end $$;

-- release `amt` of the held money to the provider, commission deducted at this point only
create or replace function app.release(o app.orders, amt numeric, note text, base numeric default null) returns void language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; pct numeric; com numeric;
begin
  if amt<=0 then return; end if;
  select * into pr from app.providers where id=o.provider_id;
  pct := app.comm_pct(pr); com := round(coalesce(base,amt)*pct/100);
  if com>amt then com:=amt; end if;
  perform app.tx(o.id,null,o.buyer_id,o.provider_id,'release',amt-com,null,note);
  if com>0 then perform app.tx(o.id,null,o.buyer_id,o.provider_id,'commission',com,null,pct||'% commission'); end if;
  insert into app.payouts(provider_id,order_id,amount,note) values (o.provider_id,o.id,amt-com,note);
  update app.orders set commission_pct=pct, commission_amt=commission_amt+com, payout_amt=payout_amt+amt-com where id=o.id;
  perform app.notify(pr.user_id,'Money released 💸','EGP '||(amt-com)||' from order '||o.code||' was released to you'||case when com>0 then ' (after '||pct||'% commission)' else ' (0% commission)' end||'.','order:'||o.id);
end $$;

create or replace function app.complete(o app.orders, auto boolean) returns void language plpgsql set search_path=app,public,extensions as $$
begin
  perform app.release(o, o.paid, case when auto then 'auto-release after no response' else 'buyer confirmed' end, o.total);
  update app.orders set status='completed', completed_at=now() where id=o.id;
  update app.providers set completed_orders=completed_orders+1 where id=o.provider_id;
  perform app.notify(o.buyer_id,'Order completed ✅','Order '||o.code||' is complete. Leave a review to help others.','order:'||o.id);
end $$;

create or replace function app.strike(pid uuid, why text) returns void language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers;
begin
  update app.providers set strikes=strikes+1 where id=pid returning * into pr;
  if pr.strikes >= app.cfn('strikes_to_suspend') and pr.status='verified' then
    update app.providers set status='suspended' where id=pid;
    perform app.notify(pr.user_id,'Account suspended','Your profile is suspended pending investigation after repeated cancellations/no-shows. Active orders can still be finished.','me');
    perform app.notify_admins('Specialist auto-suspended', pr.name||' reached '||pr.strikes||' strikes ('||why||')','providers');
  end if;
end $$;

-- settle a commitment / visit fee when a thread ends without an order
create or replace function app.settle_fee(t app.threads, why text) returns void language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers;
begin
  if t.fee_status<>'held' or t.fee<=0 then update app.threads set status='closed' where id=t.id; return; end if;
  select * into pr from app.providers where id=t.provider_id;
  if t.kind='visit' and t.visited then
    perform app.tx(null,t.id,t.buyer_id,t.provider_id,'fee_earned',t.fee,null,'visit fee earned');
    insert into app.payouts(provider_id,thread_id,amount,note) values (t.provider_id,t.id,t.fee,'visit fee');
    update app.threads set status='closed', fee_status='earned' where id=t.id;
    perform app.notify(pr.user_id,'Visit fee released','EGP '||t.fee||' visit fee was released to you.','thread:'||t.id);
  else
    perform app.tx(null,t.id,t.buyer_id,t.provider_id,'refund',t.fee,null,why);
    update app.threads set status='closed', fee_status='refunded' where id=t.id;
    perform app.notify(t.buyer_id,'Fee refunded','Your EGP '||t.fee||' fee is being refunded ('||why||'). Refunds take '||(app.cfg('refund_days')#>>'{}')||'.','thread:'||t.id);
  end if;
  perform app.sysmsg(t.id,'Request closed — '||why);
end $$;

-- booking ------------------------------------------------------------------------
create or replace function app.usr_book(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; k app.packages; o app.orders; dep numeric; d date := nullif(p->>'date','')::date; th uuid;
begin
  select * into pr from app.providers where id=(p->>'provider_id')::uuid for update;
  perform app.bookable(u,pr);
  select * into k from app.packages where id=(p->>'package_id')::uuid and provider_id=pr.id and active;
  if k.id is null then perform app.err('Package not found','الباقة مش موجودة'); end if;
  if app.guard(u.id,null,'order_details',p->>'details') then return app.blocked(); end if;
  if pr.mode='appointment' then perform app.date_free(pr,d);
  elsif app.active_orders(pr.id) >= pr.capacity_limit then perform app.err('This specialist is at capacity right now. Try again soon.','المتخصص مشغول بالكامل دلوقتي. جرب بعدين.'); end if;
  perform app.pay_ok(p->>'method');
  dep := ceil(k.price * app.cfn('deposit_pct')/100);
  insert into app.orders(code,buyer_id,provider_id,package_id,event_id,title,items,total,deposit_due,paid,status,date,timeline,details,deposit_at)
    values ('ORD-'||nextval('app.order_seq'),u.id,pr.id,k.id,nullif(p->>'event_id','')::uuid,k.name,jsonb_build_array(jsonb_build_object('name',k.name,'price',k.price)),
            k.price,dep,dep,'deposit_paid',case when pr.mode='appointment' then d end,k.timeline,nullif(p->>'details',''),now()) returning * into o;
  perform app.tx(o.id,null,u.id,pr.id,'payment',dep,p->>'method','deposit');
  th := app.chat_thread(u.id,pr.id);
  perform app.sysmsg(th,'Deposit paid for '||o.code||' — '||k.name||'. Contact details are now unlocked for this order.');
  perform app.notify(pr.user_id,'New booking 🎉',split_part(u.name,' ',1)||' booked "'||k.name||'" and paid the deposit.','order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_thread_open(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers;
begin
  select * into pr from app.providers where id=(p->>'provider_id')::uuid;
  if pr.id is null or pr.status not in ('verified','pending') then perform app.err('Not available','مش متاح'); end if;
  if pr.user_id=u.id then perform app.err('This is your own profile','ده بروفايلك'); end if;
  return jsonb_build_object('thread_id', app.chat_thread(u.id,pr.id));
end $$;

-- custom request (commitment fee) and Home Pro visit request (visit fee)
create or replace function app.usr_request(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; cat app.categories; fee numeric; t app.threads; knd text;
begin
  select * into pr from app.providers where id=(p->>'provider_id')::uuid;
  perform app.bookable(u,pr);
  select * into cat from app.categories where id=pr.category_id;
  knd := case when pr.kind='homepro' then 'visit' else 'custom' end;
  if knd='custom' and not pr.accepts_custom then perform app.err('This specialist doesn''t take custom requests','المتخصص ده مش بيقبل طلبات خاصة'); end if;
  if length(trim(coalesce(p->>'description','')))<10 then perform app.err('Describe what you need (at least a sentence)','اوصف اللي محتاجه (جملة على الأقل)'); end if;
  if app.guard(u.id,null,'request',p->>'description') or app.guard(u.id,null,'request_links',regexp_replace(coalesce(p->>'links',''),'(https?://|www\.)\S+',' ','g')) then return app.blocked(); end if;
  fee := case when knd='visit' then coalesce(pr.visit_fee,cat.visit_fee,0) else coalesce(pr.commitment_fee,cat.commitment_fee,0) end;
  if fee>0 then perform app.pay_ok(p->>'method'); end if;
  insert into app.threads(buyer_id,provider_id,kind,fee,fee_status,description,links,urgency,event_id,price_frozen_at)
    values (u.id,pr.id,knd,fee,case when fee>0 then 'held' else 'none' end,p->>'description',nullif(p->>'links',''),p->>'urgency',nullif(p->>'event_id','')::uuid,
            case when nullif(p->>'links','') is not null then now() end) returning * into t;
  if fee>0 then perform app.tx(null,t.id,u.id,pr.id,'payment',fee,p->>'method',case when knd='visit' then 'visit fee' else 'commitment fee' end); end if;
  insert into app.messages(thread_id,sender_id,body,meta) values (t.id,u.id,p->>'description',jsonb_build_object('links',p->>'links','urgency',p->>'urgency'));
  perform app.notify(pr.user_id,case when knd='visit' then 'New visit request 🔧' else 'New custom request ✨' end,split_part(u.name,' ',1)||': '||left(p->>'description',80)||' — reply within '||app.cfn('response_hours')||'h or the fee is refunded.','thread:'||t.id);
  return jsonb_build_object('thread_id',t.id);
end $$;

create or replace function app.tjson(t app.threads, viewer uuid) returns jsonb language plpgsql stable set search_path=app,public,extensions as $$
declare pr app.providers; b app.users; mine boolean; lm app.messages;
begin
  select * into pr from app.providers where id=t.provider_id; select * into b from app.users where id=t.buyer_id;
  mine := (viewer=t.buyer_id);
  select * into lm from app.messages where thread_id=t.id order by id desc limit 1;
  return jsonb_build_object('id',t.id,'kind',t.kind,'status',t.status,'fee',t.fee,'fee_status',t.fee_status,'description',t.description,'links',t.links,'urgency',t.urgency,
    'visited',t.visited,'event_id',t.event_id,'price_frozen_at',t.price_frozen_at,'created_at',t.created_at,'last_at',t.last_at,'role',case when mine then 'buyer' else 'provider' end,
    'provider_id',pr.id,'provider_kind',pr.kind,'provider_mode',pr.mode,'category_id',pr.category_id,
    'other',case when mine then pr.name else split_part(b.name,' ',1) end,'other_rating',case when not mine and b.rating_count>0 then round(b.rating_sum/b.rating_count,1) end,
    'cover',case when mine then pr.thumb end,'last',left(coalesce(lm.body,''),70),
    'unread',t.last_at > case when mine then t.buyer_read else t.provider_read end,
    'unlocked',app.unlocked(t.buyer_id,t.provider_id),'respond_by',case when t.fee_status='held' and not t.responded then t.created_at+(app.cfn('response_hours')||' hours')::interval end);
end $$;

create or replace function app.my_thread(u app.users, tid uuid) returns app.threads language plpgsql set search_path=app,public,extensions as $$
declare t app.threads;
begin
  select th.* into t from app.threads th join app.providers pr on pr.id=th.provider_id where th.id=tid and (th.buyer_id=u.id or pr.user_id=u.id or u.role='admin');
  if t.id is null then perform app.err('Conversation not found','المحادثة مش موجودة'); end if;
  return t;
end $$;

create or replace function app.usr_threads(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(app.tjson(t,u.id) order by t.last_at desc),'[]') from app.threads t
  where t.buyer_id=u.id or t.provider_id=(select id from app.providers where user_id=u.id) $$;

create or replace function app.usr_messages(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.threads := app.my_thread(u,(p->>'thread_id')::uuid);
begin
  if t.buyer_id=u.id then update app.threads set buyer_read=now() where id=t.id; elsif u.role<>'admin' or exists(select 1 from app.providers where id=t.provider_id and user_id=u.id) then update app.threads set provider_read=now() where id=t.id; end if;
  return jsonb_build_object('thread',app.tjson(t,u.id),
    'messages',(select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'kind',m.kind,'body',m.body,'meta',m.meta,'at',m.created_at,'mine',m.sender_id=u.id,
        'order',case when m.kind='offer' then (select app.ojson(o,u.id) from app.orders o where o.id=(m.meta->>'order_id')::uuid) end) order by m.id),'[]')
      from app.messages m where m.thread_id=t.id and m.id > coalesce((p->>'after')::bigint,0)));
end $$;

create or replace function app.usr_send(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.threads := app.my_thread(u,(p->>'thread_id')::uuid); pr app.providers; body text := trim(coalesce(p->>'body',''));
begin
  if t.status='closed' then perform app.err('This conversation is closed','المحادثة دي مقفولة'); end if;
  if body='' or length(body)>2000 then perform app.err('Write a message','اكتب رسالة'); end if;
  if u.status<>'active' then perform app.err('Your account is restricted','حسابك مقيد'); end if;
  select * into pr from app.providers where id=t.provider_id;
  if not app.unlocked(t.buyer_id,t.provider_id) and app.guard(u.id,t.id,'chat',body) then return app.blocked(); end if;
  insert into app.messages(thread_id,sender_id,body) values (t.id,u.id,body);
  if u.id=pr.user_id then
    update app.threads set last_at=now(), provider_read=now(), responded=true where id=t.id;
    perform app.notify(t.buyer_id,'New message from '||pr.name,left(body,80),'thread:'||t.id);
  else
    update app.threads set last_at=now(), buyer_read=now() where id=t.id;
    perform app.notify(pr.user_id,'New message from '||split_part(u.name,' ',1),left(body,80),'thread:'||t.id);
  end if;
  return '{"ok":true}';
end $$;

create or replace function app.usr_thread_close(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.threads := app.my_thread(u,(p->>'thread_id')::uuid);
begin
  if t.status<>'open' or t.kind='chat' then perform app.err('Nothing to close','مفيش حاجة تتقفل'); end if;
  update app.orders set status='cancelled', cancel_reason='request closed' where thread_id=t.id and status='awaiting_deposit';
  perform app.settle_fee(t, case when t.kind='visit' and t.visited then 'quote declined after visit' else 'no agreement reached' end);
  return '{"ok":true}';
end $$;

create or replace function app.usr_visit_done(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.threads := app.my_thread(u,(p->>'thread_id')::uuid);
begin
  if t.kind<>'visit' or t.buyer_id=u.id then perform app.err('Not allowed','غير مسموح'); end if;
  update app.threads set visited=true, responded=true where id=t.id;
  perform app.sysmsg(t.id,'The pro marked the visit as done. The visit fee is now earned even if the quote is declined.');
  perform app.notify(t.buyer_id,'Visit done','Your pro marked the visit as done and will send a quote.','thread:'||t.id);
  return '{"ok":true}';
end $$;

-- provider sends an itemised order request / quote from a thread
create or replace function app.usr_offer(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.threads := app.my_thread(u,(p->>'thread_id')::uuid); pr app.providers; tot numeric; o app.orders; d date := nullif(p->>'date','')::date; it jsonb;
begin
  select * into pr from app.providers where id=t.provider_id;
  if pr.user_id<>u.id then perform app.err('Only the specialist can send an order request','المتخصص بس اللي يقدر يبعت طلب'); end if;
  if pr.status not in ('verified','suspended') then perform app.err('You need to be verified first','لازم يتم توثيقك الأول'); end if;
  if t.status='closed' then perform app.err('This conversation is closed','المحادثة دي مقفولة'); end if;
  if exists(select 1 from app.orders where thread_id=t.id and status='awaiting_deposit') then perform app.err('You already have an open order request here','عندك طلب مفتوح هنا بالفعل'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('name',x->>'name','price',(x->>'price')::numeric)),'[]'), coalesce(sum((x->>'price')::numeric),0) into it, tot
    from jsonb_array_elements(coalesce(p->'items','[]')) x where trim(coalesce(x->>'name',''))<>'' and (x->>'price')::numeric>0;
  if tot<=0 then perform app.err('Add at least one priced item','ضيف بند واحد بسعر على الأقل'); end if;
  if not app.unlocked(t.buyer_id,pr.id) and app.guard(u.id,t.id,'offer',it::text||' '||coalesce(p->>'timeline','')) then return app.blocked(); end if;
  if pr.mode='appointment' then perform app.date_free(pr,d); end if;
  insert into app.orders(code,buyer_id,provider_id,thread_id,event_id,title,items,total,deposit_due,status,date,timeline,allow_full)
    values ('ORD-'||nextval('app.order_seq'),t.buyer_id,pr.id,t.id,t.event_id,coalesce(nullif(p->>'title',''),case when t.kind='visit' then 'Job quote' else 'Custom order' end),it,tot,
            ceil(tot*app.cfn('deposit_pct')/100),'awaiting_deposit',case when pr.mode='appointment' then d end,p->>'timeline',pr.category_id='buyforme') returning * into o;
  update app.threads set responded=true where id=t.id;
  perform app.sysmsg(t.id,'Order request '||o.code||' — EGP '||tot,'offer',jsonb_build_object('order_id',o.id));
  perform app.notify(t.buyer_id,'Order request from '||pr.name,'EGP '||tot||' — review the breakdown and pay the deposit to confirm.','thread:'||t.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.my_order(u app.users, oid uuid, lock_ boolean default true) returns app.orders language plpgsql set search_path=app,public,extensions as $$
declare o app.orders;
begin
  select ord.* into o from app.orders ord join app.providers pr on pr.id=ord.provider_id where ord.id=oid and (ord.buyer_id=u.id or pr.user_id=u.id or u.role='admin') for update of ord;
  if o.id is null then perform app.err('Order not found','الطلب مش موجود'); end if;
  return o;
end $$;
create or replace function app.is_buyer(u app.users, o app.orders) returns void language plpgsql as $$ begin if o.buyer_id<>u.id then perform app.err('Only the buyer can do this','المشتري بس اللي يقدر يعمل كده'); end if; end $$;
create or replace function app.is_prov(u app.users, o app.orders) returns void language plpgsql set search_path=app,public,extensions as $$ begin if not exists(select 1 from app.providers where id=o.provider_id and user_id=u.id) then perform app.err('Only the specialist can do this','المتخصص بس اللي يقدر يعمل كده'); end if; end $$;

create or replace function app.usr_pay_deposit(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid); t app.threads; pr app.providers; cr numeric := 0; due numeric; fullp boolean := coalesce((p->>'full')::boolean,false);
begin
  perform app.is_buyer(u,o);
  if o.status<>'awaiting_deposit' then perform app.err('This order request is no longer open','الطلب ده مبقاش مفتوح'); end if;
  select * into pr from app.providers where id=o.provider_id for update;
  if pr.mode='appointment' then perform app.date_free(pr,o.date); end if;
  select * into t from app.threads where id=o.thread_id;
  if t.fee_status='held' then cr := least(t.fee, o.deposit_due); end if;   -- fee already paid is credited, not charged twice
  due := case when fullp and o.allow_full then o.total else o.deposit_due end - cr;
  if due>0 then perform app.pay_ok(p->>'method'); perform app.tx(o.id,t.id,u.id,pr.id,'payment',due,p->>'method',case when fullp and o.allow_full then 'paid in full' else 'deposit' end); end if;
  update app.orders set paid=cr+due, credit=cr, status='deposit_paid', deposit_at=now() where id=o.id returning * into o;
  if t.id is not null then
    update app.threads set status='converted', fee_status=case when fee_status='held' then 'credited' else fee_status end where id=t.id;
    perform app.sysmsg(t.id,'Deposit paid for '||o.code||case when cr>0 then ' (EGP '||cr||' fee credited)' else '' end||'. Contact details are now unlocked.');
  end if;
  perform app.notify(pr.user_id,'Deposit received 🎉',o.code||': the buyer accepted and paid. You can start.','order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_decline_offer(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid);
begin
  if o.status<>'awaiting_deposit' then perform app.err('This order request is no longer open','الطلب ده مبقاش مفتوح'); end if;
  update app.orders set status='cancelled', cancel_reason='order request declined/withdrawn' where id=o.id;
  if o.thread_id is not null then perform app.sysmsg(o.thread_id,'Order request '||o.code||' was declined. You can keep talking or close the request.'); end if;
  return '{"ok":true}';
end $$;

create or replace function app.usr_pay_balance(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid); cat app.categories; due numeric; addr text := nullif(trim(coalesce(p->>'address','')),''); pr app.providers;
begin
  perform app.is_buyer(u,o);
  if o.status not in ('deposit_paid','in_prep') or o.paid>=o.total then perform app.err('Nothing to pay on this order right now','مفيش مبلغ مطلوب على الطلب ده دلوقتي'); end if;
  if o.pending_change is not null then perform app.err('Respond to the price change first','رد على تغيير السعر الأول'); end if;
  select * into pr from app.providers where id=o.provider_id; select * into cat from app.categories where id=pr.category_id;
  if cat.needs_address and addr is null and o.address is null then perform app.err('Add the delivery / visit address','اكتب عنوان التوصيل / الزيارة'); end if;
  perform app.pay_ok(p->>'method');
  due := o.total-o.paid;
  perform app.tx(o.id,null,u.id,pr.id,'payment',due,p->>'method','balance');
  update app.orders set paid=total, address=coalesce(addr,address), status=case when status='in_prep' then 'balance_paid' else status end where id=o.id returning * into o;
  perform app.notify(pr.user_id,'Balance paid','Order '||o.code||' is paid in full'||case when cat.needs_address then ' — the address is now visible to you.' else '.' end,'order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_order_details(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid);
begin
  perform app.is_buyer(u,o);
  if o.paid<=0 and app.guard(u.id,null,'order_details',p->>'details') then return app.blocked(); end if;
  update app.orders set details=p->>'details', stalled=false where id=o.id returning * into o;
  perform app.notify((select user_id from app.providers where id=o.provider_id),'Buyer sent details','Order '||o.code||' has new details from the buyer.','order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_orders(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(app.ojson(o,u.id) order by o.created_at desc),'[]') from app.orders o
  where (o.buyer_id=u.id or o.provider_id=(select id from app.providers where user_id=u.id)) $$;
create or replace function app.usr_order(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as
$$ begin return app.ojson(app.my_order(u,(p->>'order_id')::uuid),u.id); end $$;

create or replace function app.usr_start_prep(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid);
begin
  perform app.is_prov(u,o);
  if o.status<>'deposit_paid' then perform app.err('Order is not waiting to start','الطلب مش في مرحلة البدء'); end if;
  update app.orders set status=case when paid>=total then 'balance_paid' else 'in_prep' end where id=o.id returning * into o;
  perform app.notify(o.buyer_id,'Work started','Your specialist started preparing order '||o.code||'. Cancelling from now on carries a fee.','order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_deliver(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid);
begin
  perform app.is_prov(u,o);
  if o.status not in ('in_prep','balance_paid') then perform app.err('Start preparation first','ابدأ التحضير الأول'); end if;
  if o.paid<o.total then perform app.err('The buyer must pay the balance before delivery','المشتري لازم يدفع الباقي قبل التسليم'); end if;
  if o.pending_change is not null then perform app.err('Wait for the buyer to answer the price change','استنى رد المشتري على تغيير السعر'); end if;
  update app.orders set status='delivered', delivered_at=now() where id=o.id returning * into o;
  perform app.notify(o.buyer_id,'Delivered — please confirm','Order '||o.code||' was marked delivered. Confirm within '||app.cfn('auto_complete_hours')||'h or it completes automatically.','order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_confirm(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid);
begin
  perform app.is_buyer(u,o);
  if o.status<>'delivered' then perform app.err('Order is not delivered yet','الطلب لسه متسلمش'); end if;
  perform app.complete(o,false);
  select * into o from app.orders where id=o.id;
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_cancel(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid); pr app.providers; fee numeric := 0; isb boolean;
begin
  select * into pr from app.providers where id=o.provider_id; isb := (o.buyer_id=u.id);
  if o.status not in ('awaiting_deposit','deposit_paid','in_prep','balance_paid') then perform app.err('This order can''t be cancelled now — report a problem instead','الطلب ده مينفعش يتلغي دلوقتي — بلغ عن مشكلة'); end if;
  if o.status='awaiting_deposit' then
    update app.orders set status='cancelled', cancel_reason=p->>'reason' where id=o.id;
  elsif isb then
    if o.status in ('in_prep','balance_paid') then fee := least(o.paid, round(o.total*app.cfn('cancel_fee_pct')/100)); end if;
    update app.orders set status='cancelled', cancel_reason=coalesce(p->>'reason','cancelled by buyer') where id=o.id;
    if fee>0 then perform app.release(o,fee,'cancellation fee'); end if;
    select * into o from app.orders where id=o.id;
    perform app.refund(o,o.paid-fee,'buyer cancelled'||case when fee>0 then ' (fee EGP '||fee||' kept)' else '' end);
    perform app.notify(pr.user_id,'Order cancelled','The buyer cancelled '||o.code||case when fee>0 then '. A cancellation fee of EGP '||fee||' was released to you.' else '.' end,'order:'||o.id);
  else  -- provider cancels: full refund + strike
    update app.orders set status='cancelled', cancel_reason=coalesce(p->>'reason','cancelled by specialist') where id=o.id;
    perform app.refund(o,o.paid,'specialist cancelled');
    perform app.strike(pr.id,'cancelled '||o.code);
  end if;
  select * into o from app.orders where id=o.id;
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_reschedule(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid); pr app.providers; d date := (p->>'date')::date;
begin
  select * into pr from app.providers where id=o.provider_id;
  if pr.mode<>'appointment' or o.status not in ('deposit_paid','in_prep','balance_paid') then perform app.err('This order can''t be rescheduled','الطلب ده مينفعش يتأجل'); end if;
  perform app.date_free(pr,d,o.id);
  update app.orders set date=d where id=o.id returning * into o;
  perform app.notify(case when u.id=o.buyer_id then pr.user_id else o.buyer_id end,'Booking rescheduled',o.code||' moved to '||to_char(d,'DD Mon YYYY')||' (no fee).','order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_modify(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid); nt numeric := (p->>'total')::numeric;
begin
  perform app.is_prov(u,o);
  if o.status not in ('deposit_paid','in_prep','balance_paid') then perform app.err('This order can''t be changed now','الطلب ده مينفعش يتعدل دلوقتي'); end if;
  if nt is null or nt<=0 or nt=o.total then perform app.err('Enter the new total','اكتب الإجمالي الجديد'); end if;
  if length(trim(coalesce(p->>'note','')))<3 then perform app.err('Explain the change to the buyer','اشرح التغيير للمشتري'); end if;
  update app.orders set pending_change=jsonb_build_object('total',nt,'note',p->>'note','at',now()) where id=o.id returning * into o;
  perform app.notify(o.buyer_id,'Price change on '||o.code,'New total EGP '||nt||' (was EGP '||o.total||'): '||(p->>'note')||'. Accept or decline in the order.','order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_change_respond(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid); nt numeric; over numeric;
begin
  perform app.is_buyer(u,o);
  if o.pending_change is null then perform app.err('No change is waiting','مفيش تغيير منتظر'); end if;
  nt := (o.pending_change->>'total')::numeric;
  if coalesce((p->>'accept')::boolean,false) then
    over := greatest(0, o.paid-nt);
    update app.orders set total=nt, items=items||jsonb_build_array(jsonb_build_object('name','Change: '||(o.pending_change->>'note'),'price',nt-o.total)), pending_change=null,
      paid=least(paid,nt), status=case when status='balance_paid' and paid<nt then 'in_prep' when status='in_prep' and paid>=nt then 'balance_paid' else status end where id=o.id returning * into o;
    if over>0 then perform app.refund(o,over,'price reduced'); end if;
  else update app.orders set pending_change=null where id=o.id returning * into o; end if;
  perform app.notify((select user_id from app.providers where id=o.provider_id),'Price change '||case when (p->>'accept')::boolean then 'accepted' else 'declined' end,'Order '||o.code,'order:'||o.id);
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_dispute(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid); r text := case when o.buyer_id=u.id then 'buyer' else 'provider' end;
begin
  if o.status not in ('deposit_paid','in_prep','balance_paid','delivered') then perform app.err('You can''t report a problem on this order now','مينفعش تبلغ عن مشكلة في الطلب ده دلوقتي'); end if;
  if length(trim(coalesce(p->>'reason','')))<10 then perform app.err('Describe the problem','اوصف المشكلة'); end if;
  insert into app.disputes(order_id,opened_by,role,reason) values (o.id,u.id,r,p->>'reason');
  update app.orders set prev_status=status, status='disputed' where id=o.id returning * into o;
  perform app.notify(case when r='buyer' then (select user_id from app.providers where id=o.provider_id) else o.buyer_id end,'Problem reported on '||o.code,'The payment is on hold while our team reviews it.','order:'||o.id);
  perform app.notify_admins('New dispute — '||o.code, r||': '||left(p->>'reason',100),'disputes');
  return app.ojson(o,u.id);
end $$;

create or replace function app.usr_review(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders := app.my_order(u,(p->>'order_id')::uuid); dir text := case when o.buyer_id=u.id then 'b2p' else 'p2b' end; r int := (p->>'rating')::int;
begin
  if o.status<>'completed' then perform app.err('Reviews open once the order is completed and paid','التقييم بيتفتح بعد اكتمال ودفع الطلب'); end if;
  if r is null or r<1 or r>5 then perform app.err('Pick 1 to 5 stars','اختار من ١ ل ٥ نجوم'); end if;
  if exists(select 1 from app.reviews where order_id=o.id and direction=dir) then perform app.err('You already reviewed this order','انت قيمت الطلب ده قبل كده'); end if;
  if app.guard(u.id,null,'review',p->>'body') then return app.blocked(); end if;
  insert into app.reviews(order_id,from_user,provider_id,buyer_id,direction,rating,body) values (o.id,u.id,o.provider_id,o.buyer_id,dir,r,nullif(trim(p->>'body'),''));
  if dir='b2p' then update app.providers set rating_sum=rating_sum+r, rating_count=rating_count+1 where id=o.provider_id;
    perform app.notify((select user_id from app.providers where id=o.provider_id),'New '||r||'★ review','On order '||o.code,'order:'||o.id);
  else update app.users set rating_sum=rating_sum+r, rating_count=rating_count+1 where id=o.buyer_id; end if;
  return '{"ok":true}';
end $$;

-- events, favourites, notifications, support -------------------------------------
create or replace function app.usr_events(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as
$$ select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]') from app.events e where e.user_id=u.id $$;
create or replace function app.usr_event_save(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare e app.events;
begin
  if p->>'id' is null then
    update app.events set active=false where user_id=u.id;
    insert into app.events(user_id,occasion_id,name,date) values (u.id,p->>'occasion_id',coalesce(nullif(trim(p->>'name'),''),'My event'),nullif(p->>'date','')::date) returning * into e;
  elsif coalesce((p->>'delete')::boolean,false) then
    update app.orders set event_id=null where event_id=(p->>'id')::uuid and buyer_id=u.id;
    delete from app.events where id=(p->>'id')::uuid and user_id=u.id; return '{"ok":true}';
  else
    if (p->>'active')::boolean then update app.events set active=false where user_id=u.id; end if;
    update app.events set name=coalesce(nullif(trim(p->>'name'),''),name), date=coalesce(nullif(p->>'date','')::date,date), active=coalesce((p->>'active')::boolean,active)
      where id=(p->>'id')::uuid and user_id=u.id returning * into e;
  end if;
  return to_jsonb(e);
end $$;
create or replace function app.usr_favorite(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
begin
  delete from app.favorites where user_id=u.id and provider_id=(p->>'provider_id')::uuid;
  if not found then insert into app.favorites values (u.id,(p->>'provider_id')::uuid); return '{"favorite":true}'; end if;
  return '{"favorite":false}';
end $$;
create or replace function app.usr_favorites(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as
$$ select coalesce(jsonb_agg(app.pjson(pr,u.id,false)),'[]') from app.favorites f join app.providers pr on pr.id=f.provider_id where f.user_id=u.id and pr.status in ('verified','pending') $$;
create or replace function app.usr_notifications(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare j jsonb;
begin
  select coalesce(jsonb_agg(to_jsonb(n) order by n.id desc),'[]') into j from (select * from app.notifications where user_id=u.id order by id desc limit 60) n;
  if coalesce((p->>'mark')::boolean,false) then update app.notifications set read=true where user_id=u.id and not read; end if;
  return j;
end $$;
create or replace function app.usr_ticket(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
begin
  if length(trim(coalesce(p->>'body','')))<5 then perform app.err('Write your message','اكتب رسالتك'); end if;
  insert into app.tickets(user_id,kind,subject,body,target) values (u.id,coalesce(p->>'kind','support'),left(p->>'subject',120),left(p->>'body',2000),p->>'target');
  perform app.notify_admins('New '||coalesce(p->>'kind','support')||' ticket',u.name||': '||left(p->>'body',80),'tickets');
  return '{"ok":true}';
end $$;
create or replace function app.usr_tickets(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as
$$ select coalesce(jsonb_agg(to_jsonb(t) order by t.id desc),'[]') from app.tickets t where t.user_id=u.id $$;

-- provider side -------------------------------------------------------------------
create or replace function app.usr_provider_save(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; cat app.categories; cap int;
begin
  select * into pr from app.providers where user_id=u.id;
  select * into cat from app.categories where id=coalesce(p->>'category_id',pr.category_id) and active;
  if cat.id is null then perform app.err('Choose a category','اختار قسم'); end if;
  if pr.id is not null and pr.status in ('verified','suspended','blacklisted') and cat.id<>pr.category_id then perform app.err('Category can''t be changed after verification — contact support','القسم مينفعش يتغير بعد التوثيق — تواصل مع الدعم'); end if;
  if length(trim(coalesce(p->>'name',pr.name,'')))<2 then perform app.err('Enter your name or business name','اكتب اسمك أو اسم نشاطك'); end if;
  if app.guard(u.id,null,'bio',coalesce(p->>'name','')||' '||coalesce(p->>'bio','')||' '||coalesce((p->'answers')::text,'')) then return app.blocked(); end if;
  cap := case when pr.id is not null and app.is_pro(pr) then 12 else 6 end;
  if jsonb_array_length(coalesce(p->'portfolio','[]'))>cap then perform app.err('Portfolio is limited to '||cap||' photos on your plan','معرض الأعمال محدود بـ '||cap||' صور في باقتك'); end if;
  if length(coalesce((p->'portfolio')::text,''))>1600000 or length(coalesce(p->>'id_photo',''))>500000 then perform app.err('Photos are too large','الصور حجمها كبير'); end if;
  if pr.id is null then
    insert into app.providers(user_id,kind,name,category_id,mode,phone) values (u.id,cat.kind,trim(p->>'name'),cat.id,cat.mode,u.phone) returning * into pr;
  end if;
  update app.providers set name=coalesce(nullif(trim(p->>'name'),''),name), category_id=cat.id, kind=cat.kind, mode=case when cat.kind='homepro' then 'production' else coalesce(nullif(p->>'mode',''),cat.mode) end,
    services=coalesce(p->'services',services), modes=coalesce(p->'modes',modes), city=coalesce(p->>'city',city), area=coalesce(p->>'area',area), bio=coalesce(p->>'bio',bio),
    years=coalesce((p->>'years')::int,years), answers=coalesce(p->'answers',answers), capacity_limit=greatest(1,coalesce((p->>'capacity_limit')::int,capacity_limit)),
    min_notice_days=coalesce((p->>'min_notice_days')::int,min_notice_days), accepts_custom=coalesce((p->>'accepts_custom')::boolean,accepts_custom),
    commitment_fee=case when p ? 'commitment_fee' then nullif(p->>'commitment_fee','')::numeric else commitment_fee end,
    visit_fee=case when p ? 'visit_fee' then nullif(p->>'visit_fee','')::numeric else visit_fee end,
    unavailable=coalesce(p->'unavailable',unavailable), safety_share=coalesce((p->>'safety_share')::boolean,safety_share),
    phone=coalesce(nullif(p->>'phone',''),phone), social=coalesce(p->>'social',social), id_photo=coalesce(nullif(p->>'id_photo',''),id_photo),
    payout=coalesce(p->'payout',payout), portfolio=coalesce(p->'portfolio',portfolio), thumb=case when p ? 'thumb' then p->>'thumb' else thumb end where id=pr.id returning * into pr;
  return app.pjson(pr,u.id,true);
end $$;

create or replace function app.usr_package_save(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; cat app.categories; cap int; prc numeric := (p->>'price')::numeric;
begin
  select * into pr from app.providers where user_id=u.id; if pr.id is null then perform app.err('Create your profile first','اعمل بروفايلك الأول'); end if;
  select * into cat from app.categories where id=pr.category_id;
  if coalesce((p->>'delete')::boolean,false) then update app.packages set active=false where id=(p->>'id')::uuid and provider_id=pr.id; return app.pjson(pr,u.id,true); end if;
  if length(trim(coalesce(p->>'name','')))<2 or prc is null or prc<=0 then perform app.err('Package needs a name and a price','الباقة محتاجة اسم وسعر'); end if;
  if prc < cat.min_price then perform app.err('Minimum package price in this category is EGP '||cat.min_price,'أقل سعر باقة في القسم ده '||cat.min_price||' جنيه'); end if;
  if app.guard(u.id,null,'package',coalesce(p->>'name','')||' '||coalesce(p->>'includes','')||' '||coalesce(p->>'timeline','')) then return app.blocked(); end if;
  cap := case when app.is_pro(pr) then 6 else 3 end;
  if p->>'id' is null then
    if (select count(*) from app.packages where provider_id=pr.id and active)>=cap then perform app.err('You can have up to '||cap||' packages on your plan','تقدر تضيف لحد '||cap||' باقات في باقتك'); end if;
    insert into app.packages(provider_id,name,price,timeline,includes) values (pr.id,trim(p->>'name'),prc,p->>'timeline',p->>'includes');
  else update app.packages set name=trim(p->>'name'), price=prc, timeline=p->>'timeline', includes=p->>'includes' where id=(p->>'id')::uuid and provider_id=pr.id; end if;
  return app.pjson(pr,u.id,true);
end $$;

create or replace function app.usr_submit_verification(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; fee numeric := app.cfn('verification_fee');
begin
  select * into pr from app.providers where user_id=u.id;
  if pr.id is null or pr.status not in ('draft','rejected') then perform app.err('Nothing to submit','مفيش حاجة تتقدم'); end if;
  if pr.id_photo is null then perform app.err('Upload your national ID photo','ارفع صورة البطاقة'); end if;
  if coalesce(pr.payout->>'number','')='' then perform app.err('Add your payout method','ضيف طريقة استلام الفلوس'); end if;
  if pr.kind='specialist' and not exists(select 1 from app.packages where provider_id=pr.id and active) then perform app.err('Add at least one package','ضيف باقة واحدة على الأقل'); end if;
  if fee>0 and not pr.verification_fee_paid then perform app.pay_ok(p->>'method'); perform app.tx(null,null,u.id,pr.id,'verification',fee,p->>'method','verification fee'); end if;
  update app.providers set status='pending', verification_fee_paid=true, reject_reason=null where id=pr.id returning * into pr;
  perform app.notify_admins('Verification request',pr.name||' submitted their profile for review','providers');
  return app.pjson(pr,u.id,true);
end $$;

create or replace function app.usr_buy_ad(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; cat app.categories; days int := coalesce((p->>'days')::int,1); s date := coalesce(nullif(p->>'start','')::date,current_date); amt numeric; d date;
begin
  select * into pr from app.providers where user_id=u.id; select * into cat from app.categories where id=pr.category_id;
  if pr.status<>'verified' then perform app.err('Ads unlock after verification','الإعلانات بتتفتح بعد التوثيق'); end if;
  if days not between 1 and 7 or s<current_date then perform app.err('Choose 1 to 7 days from today','اختار من ١ ل ٧ أيام من النهارده'); end if;
  if days=7 and not app.is_pro(pr) then perform app.err('The weekly bundle is a Pro perk','باقة الأسبوع ميزة لمشتركي برو'); end if;
  for d in select generate_series(s, s+days-1, interval '1 day')::date loop
    if (select count(*) from app.ads where category_id=cat.id and status='active' and d between start_date and end_date)>=2 then perform app.err('Both ad slots are taken on '||to_char(d,'DD Mon')||'. Try other days.','الخانتين محجوزين يوم '||to_char(d,'DD/MM')||'. جرب أيام تانية.'); end if;
  end loop;
  amt := cat.ad_price_day*days; if days=7 then amt := round(amt*(100-app.cfn('ad_week_discount_pct'))/100); end if;
  perform app.pay_ok(p->>'method');
  insert into app.ads(provider_id,category_id,start_date,end_date,amount) values (pr.id,cat.id,s,s+days-1,amt);
  perform app.tx(null,null,u.id,pr.id,'ad',amt,p->>'method',days||' day ad slot');
  return jsonb_build_object('ok',true,'amount',amt);
end $$;

create or replace function app.usr_tier(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; price numeric := app.cfn('pro_price_month');
begin
  select * into pr from app.providers where user_id=u.id;
  if pr.status<>'verified' then perform app.err('Pro unlocks after verification','برو بيتفتح بعد التوثيق'); end if;
  perform app.pay_ok(p->>'method');
  update app.providers set tier='pro', tier_until=greatest(coalesce(tier_until,now()),now())+interval '30 days' where id=pr.id returning * into pr;
  perform app.tx(null,null,u.id,pr.id,'tier',price,p->>'method','Pro — 30 days');
  return app.pjson(pr,u.id,true);
end $$;

create or replace function app.usr_earnings(u app.users, p jsonb) returns jsonb language plpgsql stable set search_path=app,public,extensions as $$
declare pr app.providers;
begin
  select * into pr from app.providers where user_id=u.id; if pr.id is null then return '{}'; end if;
  return jsonb_build_object(
    'held',(select coalesce(sum(paid),0) from app.orders where provider_id=pr.id and status in ('deposit_paid','in_prep','balance_paid','delivered','disputed')),
    'pending',(select coalesce(sum(amount),0) from app.payouts where provider_id=pr.id and status='pending'),
    'paid',(select coalesce(sum(amount),0) from app.payouts where provider_id=pr.id and status='paid'),
    'commission_pct',app.comm_pct(pr),'views',pr.views,'completed',pr.completed_orders,
    'orders_total',(select count(*) from app.orders where provider_id=pr.id and status<>'awaiting_deposit'),
    'top_package',(select title from app.orders where provider_id=pr.id and package_id is not null group by title order by count(*) desc limit 1),
    'repeat_buyers',(select count(*) from (select buyer_id from app.orders where provider_id=pr.id and status='completed' group by buyer_id having count(*)>1) q),
    'ads',(select coalesce(jsonb_agg(to_jsonb(a) order by a.id desc),'[]') from app.ads a where a.provider_id=pr.id and a.end_date>=current_date and a.status='active'),
    'payouts',(select coalesce(jsonb_agg(to_jsonb(y) order by y.id desc),'[]') from (select * from app.payouts where provider_id=pr.id order by id desc limit 40) y));
end $$;

-- time-based rules (run opportunistically, at most once a minute) --------------------
create or replace function app.jobs() returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders; t app.threads; n int := 0;
begin
  for o in select * from app.orders where status='delivered' and delivered_at < now() - (app.cfn('auto_complete_hours')||' hours')::interval for update skip locked loop
    perform app.complete(o,true); n := n+1; end loop;
  for t in select * from app.threads where status='open' and fee_status='held' and not responded and created_at < now() - (app.cfn('response_hours')||' hours')::interval for update skip locked loop
    perform app.settle_fee(t,'no response within '||app.cfn('response_hours')||' hours'); n := n+1; end loop;
  for o in select * from app.orders where status='deposit_paid' and thread_id is not null and details is null and not stalled and deposit_at < now() - (app.cfn('stalled_hours')||' hours')::interval for update skip locked loop
    update app.orders set stalled=true where id=o.id;
    perform app.notify(o.buyer_id,'We need your details','You paid a deposit on '||o.code||' but haven''t sent the details your specialist needs. Please add them in the order.','order:'||o.id);
    perform app.notify_admins('Stalled order — '||o.code,'Deposit paid '||app.cfn('stalled_hours')||'h ago with no details. Held by the platform; contact the buyer.','orders');
    n := n+1; end loop;
  update app.ads set status='ended' where status='active' and end_date<current_date;
  update app.providers set tier='free' where tier='pro' and tier_until<now();
  delete from app.sessions where expires_at<now();
  return jsonb_build_object('processed',n);
end $$;
