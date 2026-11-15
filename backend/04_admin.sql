-- Admin console API + the single public entry point
create or replace function app.log(u app.users, act text, tgt text, m jsonb default '{}') returns void language sql set search_path=app,public,extensions as
$$ insert into app.audit(admin_id,action,target,meta) values (u.id,act,tgt,m) $$;

create or replace function app.adm_dashboard(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select jsonb_build_object(
    'users',(select count(*) from app.users where role='user' and not is_demo),
    'users_7d',(select count(*) from app.users where created_at>now()-interval '7 days' and not is_demo),
    'providers',(select jsonb_object_agg(status,c) from (select status,count(*) c from app.providers group by 1) q),
    'orders',(select jsonb_object_agg(status,c) from (select status,count(*) c from app.orders group by 1) q),
    'gmv',(select coalesce(sum(total),0) from app.orders where status='completed'),
    'escrow',(select coalesce(sum(paid-refund_amt-payout_amt-commission_amt),0) from app.orders where status in ('deposit_paid','in_prep','balance_paid','delivered','disputed'))
            +(select coalesce(sum(fee),0) from app.threads where fee_status='held'),
    'revenue',(select jsonb_object_agg(type,s) from (select type,sum(amount) s from app.transactions where type in ('commission','ad','tier','verification') group by 1) q),
    'refunds',(select coalesce(sum(amount),0) from app.transactions where type='refund'),
    'payouts_pending',(select coalesce(sum(amount),0) from app.payouts where status='pending'),
    'q_verify',(select count(*) from app.providers where status='pending'),
    'q_disputes',(select count(*) from app.disputes where status='open'),
    'q_tickets',(select count(*) from app.tickets where status='open'),
    'q_stalled',(select count(*) from app.orders where stalled and status='deposit_paid'),
    'q_payouts',(select count(*) from app.payouts where status='pending'),
    'q_deletions',(select count(*) from app.users where delete_requested is not null and status<>'banned'),
    'blocked_7d',(select count(*) from app.blocked_messages where created_at>now()-interval '7 days'),
    'daily',(select coalesce(jsonb_agg(jsonb_build_object('d',to_char(d,'DD Mon'),'orders',(select count(*) from app.orders o where o.created_at::date=d and o.status<>'awaiting_deposit'),
              'paid',(select coalesce(sum(amount),0) from app.transactions t where t.type='payment' and t.created_at::date=d)) order by d),'[]')
            from generate_series(current_date-13,current_date,interval '1 day') d)) $$;

create or replace function app.adm_settings(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as
$$ select coalesce(jsonb_agg(to_jsonb(s) order by s.key),'[]') from app.settings s where s.key not like '\_%' $$;
create or replace function app.adm_settings_save(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare k text; v jsonb;
begin
  for k,v in select * from jsonb_each(p->'values') loop
    update app.settings set value=v where key=k and key not like '\_%';
  end loop;
  perform app.log(u,'settings_save',null,p->'values');
  return '{"ok":true}';
end $$;

create or replace function app.adm_catalog(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select jsonb_build_object('categories',(select coalesce(jsonb_agg(to_jsonb(c)||jsonb_build_object('providers',(select count(*) from app.providers where category_id=c.id)) order by c.kind desc,c.sort),'[]') from app.categories c),
    'occasions',(select coalesce(jsonb_agg(to_jsonb(o) order by o.sort),'[]') from app.occasions o)) $$;
create or replace function app.adm_category_save(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
begin
  insert into app.categories(id,kind,name_en,name_ar,icon,services,questions,mode,needs_address,min_price,commitment_fee,visit_fee,ad_price_day,active,sort)
  values (p->>'id',coalesce(p->>'kind','specialist'),p->>'name_en',p->>'name_ar',coalesce(p->>'icon','✨'),coalesce(p->'services','[]'),coalesce(p->'questions','[]'),coalesce(p->>'mode','production'),
    coalesce((p->>'needs_address')::boolean,true),coalesce((p->>'min_price')::numeric,0),coalesce((p->>'commitment_fee')::numeric,0),coalesce((p->>'visit_fee')::numeric,0),coalesce((p->>'ad_price_day')::numeric,100),
    coalesce((p->>'active')::boolean,true),coalesce((p->>'sort')::int,99))
  on conflict (id) do update set name_en=excluded.name_en,name_ar=excluded.name_ar,icon=excluded.icon,services=excluded.services,questions=excluded.questions,mode=excluded.mode,
    needs_address=excluded.needs_address,min_price=excluded.min_price,commitment_fee=excluded.commitment_fee,visit_fee=excluded.visit_fee,ad_price_day=excluded.ad_price_day,active=excluded.active,sort=excluded.sort;
  perform app.log(u,'category_save',p->>'id'); return '{"ok":true}';
end $$;
create or replace function app.adm_occasion_save(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
begin
  insert into app.occasions(id,name_en,name_ar,icon,categories,active,sort) values (p->>'id',p->>'name_en',p->>'name_ar',coalesce(p->>'icon','🎉'),coalesce(p->'categories','[]'),coalesce((p->>'active')::boolean,true),coalesce((p->>'sort')::int,99))
  on conflict (id) do update set name_en=excluded.name_en,name_ar=excluded.name_ar,icon=excluded.icon,categories=excluded.categories,active=excluded.active,sort=excluded.sort;
  perform app.log(u,'occasion_save',p->>'id'); return '{"ok":true}';
end $$;

create or replace function app.adm_users(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(x),'[]') from (select jsonb_build_object('id',us.id,'name',us.name,'phone',us.phone,'email',us.email,'role',us.role,'status',us.status,'created_at',us.created_at,'last_seen',us.last_seen,
      'is_demo',us.is_demo,'delete_requested',us.delete_requested,'rating',case when us.rating_count>0 then round(us.rating_sum/us.rating_count,1) end,
      'orders',(select count(*) from app.orders where buyer_id=us.id and status<>'awaiting_deposit'),'spent',(select coalesce(sum(total),0) from app.orders where buyer_id=us.id and status='completed'),
      'provider',(select jsonb_build_object('id',id,'name',name,'status',status) from app.providers where user_id=us.id),
      'referrals',(select count(*) from app.users r where r.referred_by=us.id)) x
    from app.users us where (nullif(p->>'q','') is null or lower(us.name) like '%'||lower(p->>'q')||'%' or us.phone like '%'||(p->>'q')||'%')
    order by us.created_at desc limit 300) q $$;
create or replace function app.adm_user_set(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.users;
begin
  select * into t from app.users where id=(p->>'id')::uuid;
  if t.id=u.id and (p ? 'status' or p ? 'role') then perform app.err('You can''t change your own access'); end if;
  if p ? 'status' then update app.users set status=p->>'status' where id=t.id; if p->>'status'<>'active' then delete from app.sessions where user_id=t.id; end if; end if;
  if p ? 'role' then update app.users set role=p->>'role' where id=t.id; end if;
  if nullif(p->>'password','') is not null then
    if length(p->>'password')<8 then perform app.err('Password must be at least 8 characters'); end if;
    update app.users set pass_hash=crypt(p->>'password',gen_salt('bf',8)), fails=0, locked_until=null where id=t.id; delete from app.sessions where user_id=t.id and t.id<>u.id; end if;
  perform app.log(u,'user_set',t.phone,p - 'password' - '_token'); return '{"ok":true}';
end $$;
create or replace function app.adm_admin_create(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
begin
  if length(coalesce(p->>'password',''))<8 or length(app.clean_phone(p->>'phone'))<4 then perform app.err('Username (4+ chars) and password (8+ chars) required'); end if;
  insert into app.users(phone,name,pass_hash,role) values (lower(app.clean_phone(p->>'phone')),coalesce(nullif(p->>'name',''),'Admin'),crypt(p->>'password',gen_salt('bf',8)),'admin');
  perform app.log(u,'admin_create',p->>'phone'); return '{"ok":true}';
end $$;

create or replace function app.adm_providers(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(x),'[]') from (select jsonb_build_object('id',pr.id,'name',pr.name,'kind',pr.kind,'category_id',pr.category_id,'city',pr.city,'status',pr.status,'tier',pr.tier,'strikes',pr.strikes,
      'rating',case when pr.rating_count>0 then round(pr.rating_sum/pr.rating_count,1) end,'rating_count',pr.rating_count,'completed',pr.completed_orders,'views',pr.views,'is_demo',pr.is_demo,
      'created_at',pr.created_at,'owner',us.name,'owner_phone',us.phone,'has_id',pr.id_photo is not null,'packages',(select count(*) from app.packages where provider_id=pr.id and active)) x
    from app.providers pr join app.users us on us.id=pr.user_id
    where (nullif(p->>'status','') is null or pr.status=p->>'status') and (nullif(p->>'q','') is null or lower(pr.name) like '%'||lower(p->>'q')||'%' or us.phone like '%'||(p->>'q')||'%')
    order by (pr.status='pending') desc, pr.created_at desc limit 300) q $$;
create or replace function app.adm_provider(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; j jsonb;
begin
  select * into pr from app.providers where id=(p->>'id')::uuid;
  j := app.pjson(pr,pr.user_id,true) || jsonb_build_object('phone',pr.phone,'social',pr.social,'payout',pr.payout,'strikes',pr.strikes,'tier',pr.tier,'created_at',pr.created_at,'verified_at',pr.verified_at,
    'owner',(select app.ujson(us) from app.users us where us.id=pr.user_id),
    'orders',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'code',code,'title',title,'total',total,'status',status,'created_at',created_at) order by created_at desc),'[]') from app.orders where provider_id=pr.id));
  if coalesce((p->>'with_id')::boolean,false) then   -- ID photo access is deliberate and logged
    j := j || jsonb_build_object('id_photo',pr.id_photo); perform app.log(u,'view_id_photo',pr.name);
  end if;
  return j;
end $$;
create or replace function app.adm_provider_set(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers; a text := p->>'action';
begin
  select * into pr from app.providers where id=(p->>'id')::uuid;
  if a='verify' then update app.providers set status='verified', verified_at=coalesce(verified_at,now()), reject_reason=null where id=pr.id;
    perform app.notify(pr.user_id,'You''re verified ✅','Your profile is live and can now be booked. Your first '||app.cfn('new_spec_free_orders')||' orders are commission-free.','me');
  elsif a='reject' then update app.providers set status='rejected', reject_reason=p->>'reason' where id=pr.id;
    perform app.notify(pr.user_id,'Verification needs changes',coalesce(p->>'reason','Please review your profile and resubmit.'),'me');
  elsif a='suspend' then update app.providers set status='suspended', reject_reason=p->>'reason' where id=pr.id;
    perform app.notify(pr.user_id,'Account suspended',coalesce(p->>'reason','Your profile is suspended pending investigation.')||' Active orders can still be finished. Your Pro subscription is paused without refund.','me');
  elsif a='unsuspend' then update app.providers set status='verified', strikes=0, reject_reason=null where id=pr.id; perform app.notify(pr.user_id,'Account restored','Your profile is live again.','me');
  elsif a='blacklist' then update app.providers set status='blacklisted', reject_reason=p->>'reason' where id=pr.id; update app.ads set status='cancelled' where provider_id=pr.id and status='active';
    perform app.notify(pr.user_id,'Account closed',coalesce(p->>'reason','Your profile was removed for violating the off-app payment policy.'),'me');
  elsif a='strike' then perform app.strike(pr.id,coalesce(p->>'reason','manual strike'));
  elsif a='clear_strikes' then update app.providers set strikes=0 where id=pr.id;
  elsif a='pro_on' then update app.providers set tier='pro', tier_until=now()+interval '30 days' where id=pr.id;
  elsif a='pro_off' then update app.providers set tier='free', tier_until=null where id=pr.id;
  elsif a='delete_id_photo' then update app.providers set id_photo=null where id=pr.id;
  else perform app.err('Unknown action'); end if;
  perform app.log(u,'provider_'||a,pr.name,jsonb_build_object('reason',p->>'reason')); return '{"ok":true}';
end $$;

create or replace function app.adm_orders(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(x),'[]') from (select jsonb_build_object('id',o.id,'code',o.code,'title',o.title,'total',o.total,'paid',o.paid,'status',o.status,'stalled',o.stalled,'date',o.date,'created_at',o.created_at,
      'deposit_at',o.deposit_at,'buyer',b.name,'buyer_phone',b.phone,'provider',pr.name,'commission_amt',o.commission_amt,'refund_amt',o.refund_amt,'payout_amt',o.payout_amt) x
    from app.orders o join app.users b on b.id=o.buyer_id join app.providers pr on pr.id=o.provider_id
    where (nullif(p->>'status','') is null or o.status=p->>'status' or (p->>'status'='stalled' and o.stalled and o.status='deposit_paid'))
      and (nullif(p->>'q','') is null or o.code ilike '%'||(p->>'q')||'%' or b.name ilike '%'||(p->>'q')||'%' or pr.name ilike '%'||(p->>'q')||'%' or b.phone like '%'||(p->>'q')||'%')
    order by o.created_at desc limit 300) q $$;
create or replace function app.adm_order(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders;
begin
  select * into o from app.orders where id=(p->>'id')::uuid;
  return app.ojson(o,u.id) || jsonb_build_object(
    'transactions',(select coalesce(jsonb_agg(to_jsonb(t) order by t.id),'[]') from app.transactions t where t.order_id=o.id or (o.thread_id is not null and t.thread_id=o.thread_id)),
    'disputes',(select coalesce(jsonb_agg(to_jsonb(d) order by d.id),'[]') from app.disputes d where d.order_id=o.id),
    'reviews',(select coalesce(jsonb_agg(to_jsonb(r)),'[]') from app.reviews r where r.order_id=o.id));
end $$;

-- resolve a dispute (full or partial, either direction), dismiss it, or force an order outcome
create or replace function app.adm_resolve(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare o app.orders; pr app.providers; a text := coalesce(p->>'action','split'); rf numeric := coalesce((p->>'refund_amt')::numeric,0); rl numeric := coalesce((p->>'release_amt')::numeric,0);
  flt text := coalesce(p->>'fault','none'); gw numeric := 0; avail numeric;
begin
  select * into o from app.orders where id=(p->>'order_id')::uuid for update;
  if o.status not in ('disputed','deposit_paid','in_prep','balance_paid','delivered') then perform app.err('This order has no held money to resolve'); end if;
  select * into pr from app.providers where id=o.provider_id;
  if a='dismiss' then
    if o.status<>'disputed' then perform app.err('Order is not disputed'); end if;
    update app.orders set status=coalesce(prev_status,'in_prep'), prev_status=null, delivered_at=case when prev_status='delivered' then now() else delivered_at end where id=o.id;
    update app.disputes set status='resolved', admin_note=coalesce(p->>'note','Dismissed — order resumed'), resolved_at=now(), refund_amt=0, release_amt=0 where order_id=o.id and status='open';
    perform app.notify(o.buyer_id,'Report reviewed — '||o.code,coalesce(p->>'note','The order continues as normal.'),'order:'||o.id);
    perform app.notify(pr.user_id,'Report reviewed — '||o.code,coalesce(p->>'note','The order continues as normal.'),'order:'||o.id);
  else
    avail := o.paid - o.refund_amt - o.payout_amt - o.commission_amt;
    if a='refund_full' then rf := avail; rl := 0; elsif a='release_full' then rl := avail; rf := 0; end if;
    if rf<0 or rl<0 or rf+rl<>avail then perform app.err('Refund + release must equal the held amount (EGP '||avail||')'); end if;
    if flt in ('customer','specialist') and rf>0 then gw := round(rf*app.cfn('gateway_fee_pct')/100); end if;
    if flt='customer' then rf := rf-gw; perform app.tx(o.id,null,o.buyer_id,pr.id,'gateway_fee',gw,null,'gateway fee borne by customer');
    elsif flt='specialist' and gw>0 then
      if rl>=gw then rl := rl-gw; perform app.tx(o.id,null,o.buyer_id,pr.id,'gateway_fee',gw,null,'gateway fee borne by specialist');
      else perform app.tx(o.id,null,o.buyer_id,pr.id,'fee_owed',gw,null,'gateway fee owed by specialist (deducted from next payout)');
        insert into app.payouts(provider_id,order_id,amount,note) values (pr.id,o.id,-gw,'gateway fee on refund (specialist fault)'); end if;
    end if;
    update app.orders set status=case when rl>0 then 'completed' else 'refunded' end, completed_at=now(), prev_status=null where id=o.id returning * into o;
    perform app.release(o,rl,'resolution by app team');
    select * into o from app.orders where id=o.id;
    perform app.refund(o,rf,'resolution by app team');
    if rl>0 then update app.providers set completed_orders=completed_orders+1 where id=pr.id; end if;
    if flt='specialist' then perform app.strike(pr.id,'dispute on '||o.code); end if;
    update app.disputes set status='resolved', fault=flt, refund_amt=rf, release_amt=rl, admin_note=p->>'note', resolved_at=now() where order_id=o.id and status='open';
    perform app.notify(o.buyer_id,'Decision on '||o.code,'Refund to you: EGP '||rf||'. '||coalesce(p->>'note',''),'order:'||o.id);
    perform app.notify(pr.user_id,'Decision on '||o.code,'Released to you: EGP '||rl||' (before commission). '||coalesce(p->>'note',''),'order:'||o.id);
  end if;
  perform app.log(u,'resolve_'||a,o.code,jsonb_build_object('refund',rf,'release',rl,'fault',flt,'note',p->>'note'));
  return '{"ok":true}';
end $$;

create or replace function app.adm_disputes(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(to_jsonb(d)||jsonb_build_object('code',o.code,'title',o.title,'total',o.total,'paid',o.paid,'held',o.paid-o.refund_amt-o.payout_amt-o.commission_amt,'order_status',o.status,'prev_status',o.prev_status,
      'buyer',b.name,'buyer_phone',b.phone,'provider',pr.name,'provider_phone',pr.phone,'provider_strikes',pr.strikes,
      'thread_id',(select id from app.threads where buyer_id=o.buyer_id and provider_id=o.provider_id order by (kind='chat') desc limit 1)) order by (d.status='open') desc, d.id desc),'[]')
  from app.disputes d join app.orders o on o.id=d.order_id join app.users b on b.id=o.buyer_id join app.providers pr on pr.id=o.provider_id $$;

create or replace function app.adm_transactions(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(x),'[]') from (select to_jsonb(t)||jsonb_build_object('code',o.code,'user',us.name,'provider',pr.name) x
    from app.transactions t left join app.orders o on o.id=t.order_id left join app.users us on us.id=t.user_id left join app.providers pr on pr.id=t.provider_id
    where nullif(p->>'type','') is null or t.type=p->>'type' order by t.id desc limit 400) q $$;
create or replace function app.adm_payouts(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(x),'[]') from (select to_jsonb(y)||jsonb_build_object('provider',pr.name,'payout',pr.payout,'pro',app.is_pro(pr),'code',o.code) x
    from app.payouts y join app.providers pr on pr.id=y.provider_id left join app.orders o on o.id=y.order_id
    where nullif(p->>'status','') is null or y.status=p->>'status' order by (y.status='pending') desc, y.id desc limit 400) q $$;
create or replace function app.adm_payout_paid(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare y app.payouts;
begin
  update app.payouts set status='paid', paid_at=now() where id=(p->>'id')::bigint and status='pending' returning * into y;
  if y.id is null then perform app.err('Already paid'); end if;
  perform app.notify((select user_id from app.providers where id=y.provider_id),'Payout sent','EGP '||y.amount||' was transferred to your payout method.','earnings');
  perform app.log(u,'payout_paid',y.id::text,jsonb_build_object('amount',y.amount)); return '{"ok":true}';
end $$;

create or replace function app.adm_reviews(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(x),'[]') from (select to_jsonb(r)||jsonb_build_object('code',o.code,'from',us.name,'provider',pr.name) x
    from app.reviews r join app.orders o on o.id=r.order_id join app.users us on us.id=r.from_user join app.providers pr on pr.id=r.provider_id order by r.id desc limit 300) q $$;
create or replace function app.adm_review_hide(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare r app.reviews; h boolean := coalesce((p->>'hidden')::boolean,true); s int;
begin
  select * into r from app.reviews where id=(p->>'id')::bigint; if r.hidden=h then return '{"ok":true}'; end if;
  s := case when h then -1 else 1 end;
  update app.reviews set hidden=h where id=r.id;
  if r.direction='b2p' then update app.providers set rating_sum=rating_sum+s*r.rating, rating_count=rating_count+s where id=r.provider_id;
  else update app.users set rating_sum=rating_sum+s*r.rating, rating_count=rating_count+s where id=r.buyer_id; end if;
  perform app.log(u,case when h then 'review_hide' else 'review_show' end,r.id::text); return '{"ok":true}';
end $$;

create or replace function app.adm_ads(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as
$$ select coalesce(jsonb_agg(to_jsonb(a)||jsonb_build_object('provider',pr.name) order by a.id desc),'[]') from app.ads a join app.providers pr on pr.id=a.provider_id $$;
create or replace function app.adm_ad_cancel(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as
$$ begin update app.ads set status='cancelled' where id=(p->>'id')::bigint; perform app.log(u,'ad_cancel',p->>'id'); return '{"ok":true}'; end $$;

create or replace function app.adm_blocked(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(x),'[]') from (select to_jsonb(b)||jsonb_build_object('user',us.name,'phone',us.phone,'provider',(select name from app.providers where user_id=us.id),
      'count',(select count(*) from app.blocked_messages b2 where b2.user_id=b.user_id)) x
    from app.blocked_messages b left join app.users us on us.id=b.user_id order by b.id desc limit 300) q $$;

create or replace function app.adm_threads(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select coalesce(jsonb_agg(x),'[]') from (select jsonb_build_object('id',t.id,'kind',t.kind,'status',t.status,'fee',t.fee,'fee_status',t.fee_status,'buyer',b.name,'provider',pr.name,'last_at',t.last_at,'created_at',t.created_at,
      'responded',t.responded,'visited',t.visited,'messages',(select count(*) from app.messages where thread_id=t.id)) x
    from app.threads t join app.users b on b.id=t.buyer_id join app.providers pr on pr.id=t.provider_id
    where (nullif(p->>'kind','') is null or t.kind=p->>'kind') order by t.last_at desc limit 300) q $$;
create or replace function app.adm_thread(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.threads;
begin
  select * into t from app.threads where id=(p->>'id')::uuid;
  perform app.log(u,'view_thread',t.id::text);
  return jsonb_build_object('thread',to_jsonb(t),'buyer',(select name from app.users where id=t.buyer_id),'provider',(select name from app.providers where id=t.provider_id),
    'messages',(select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'kind',m.kind,'body',m.body,'at',m.created_at,'from',case when m.sender_id is null then 'system' when m.sender_id=t.buyer_id then 'buyer' else 'provider' end) order by m.id),'[]') from app.messages m where m.thread_id=t.id));
end $$;
create or replace function app.adm_thread_close(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.threads;
begin
  select * into t from app.threads where id=(p->>'id')::uuid for update;
  if t.status<>'open' or t.kind='chat' then perform app.err('Nothing to close'); end if;
  if coalesce((p->>'earned')::boolean,false) then update app.threads set visited=true, kind='visit' where id=t.id returning * into t; end if;
  update app.orders set status='cancelled', cancel_reason='closed by app team' where thread_id=t.id and status='awaiting_deposit';
  perform app.settle_fee(t,'closed by app team'); perform app.log(u,'thread_close',t.id::text,p - '_token'); return '{"ok":true}';
end $$;

create or replace function app.adm_tickets(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as
$$ select coalesce(jsonb_agg(to_jsonb(t)||jsonb_build_object('user',us.name,'phone',us.phone) order by (t.status='open') desc, t.id desc),'[]') from app.tickets t left join app.users us on us.id=t.user_id $$;
create or replace function app.adm_ticket_reply(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare t app.tickets;
begin
  update app.tickets set reply=p->>'reply', status='closed', replied_at=now() where id=(p->>'id')::bigint returning * into t;
  perform app.notify(t.user_id,'Support replied',left(p->>'reply',120),'tickets'); return '{"ok":true}';
end $$;

create or replace function app.adm_broadcast(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare n int;
begin
  if length(trim(coalesce(p->>'title','')))<2 then perform app.err('Title required'); end if;
  insert into app.notifications(user_id,title,body) select us.id,p->>'title',p->>'body' from app.users us
    where us.status='active' and not us.is_demo and (coalesce(p->>'audience','all')='all'
      or (p->>'audience'='providers' and exists(select 1 from app.providers where user_id=us.id))
      or (p->>'audience'='buyers' and not exists(select 1 from app.providers where user_id=us.id)));
  get diagnostics n = row_count;
  perform app.log(u,'broadcast',p->>'audience',jsonb_build_object('title',p->>'title','sent',n)); return jsonb_build_object('sent',n);
end $$;
create or replace function app.adm_audit(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as
$$ select coalesce(jsonb_agg(x),'[]') from (select to_jsonb(a)||jsonb_build_object('admin',us.name) x from app.audit a left join app.users us on us.id=a.admin_id order by a.id desc limit 300) q $$;
create or replace function app.adm_run_jobs(u app.users, p jsonb) returns jsonb language sql set search_path=app,public,extensions as $$ select app.jobs() $$;
create or replace function app.adm_demo_wipe(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare n int;
begin
  if exists(select 1 from app.orders o join app.providers pr on pr.id=o.provider_id where pr.is_demo and o.status in ('deposit_paid','in_prep','balance_paid','delivered','disputed'))
    then perform app.err('Some demo specialists have active orders — resolve or refund those first'); end if;
  delete from app.reviews where provider_id in (select id from app.providers where is_demo);
  delete from app.disputes where order_id in (select o.id from app.orders o join app.providers pr on pr.id=o.provider_id where pr.is_demo);
  delete from app.orders where provider_id in (select id from app.providers where is_demo);
  delete from app.users where is_demo; get diagnostics n = row_count;
  perform app.log(u,'demo_wipe',null,jsonb_build_object('users',n)); return jsonb_build_object('removed',n);
end $$;

-- ------------------------------------------------------------------ public entry point
create or replace function public.api(action text, token text default null, payload jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = app, public, extensions as $$
declare u app.users; res jsonb;
begin
  if action is null or action !~ '^(pub|usr|adm)_[a-z_]+$' or not exists(select 1 from pg_proc pp join pg_namespace n on n.oid=pp.pronamespace where n.nspname='app' and pp.proname=action)
    then raise exception 'Unknown action' using errcode='P0001'; end if;
  if coalesce(token,'')<>'' then
    select us.* into u from app.sessions s join app.users us on us.id=s.user_id where s.token=encode(digest(api.token,'sha256'),'hex') and s.expires_at>now();
  end if;
  if action !~ '^pub_' then
    if u.id is null or u.status='banned' then raise exception 'AUTH' using errcode='P0001'; end if;
    if action ~ '^adm_' and u.role<>'admin' then raise exception 'FORBIDDEN' using errcode='P0001'; end if;
    if u.role<>'admin' and coalesce((app.cfg('maintenance')#>>'{}')::boolean,false) and action not in ('usr_me','usr_logout') then
      perform app.err('We''re doing some maintenance — please try again shortly','بنعمل صيانة — جرب تاني بعد شوية'); end if;
  end if;
  update app.settings set value=to_jsonb(now()) where key='_jobs_at' and (value#>>'{}')::timestamptz < now()-interval '60 seconds';
  if found then perform app.jobs(); end if;
  if u.id is not null and (u.last_seen is null or u.last_seen<now()-interval '10 minutes') then update app.users set last_seen=now() where id=u.id; end if;
  execute format('select app.%I($1,$2)', action) using u, coalesce(payload,'{}'::jsonb) || jsonb_build_object('_token',token) into res;
  return res;
end $$;

revoke all on all functions in schema app from public;
revoke all on function public.api(text,text,jsonb) from public;
grant execute on function public.api(text,text,jsonb) to anon, authenticated;
