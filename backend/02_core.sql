-- Core helpers, auth, public catalogue
create or replace function app.cfg(k text) returns jsonb language sql stable set search_path=app,public,extensions as $$ select value from app.settings where key=k $$;
create or replace function app.cfn(k text) returns numeric language sql stable set search_path=app,public,extensions as $$ select coalesce((value #>> '{}')::numeric,0) from app.settings where key=k $$;
create or replace function app.err(en text, ar text default null) returns void language plpgsql as $$ begin raise exception '%', en || '|' || coalesce(ar,en) using errcode='P0001'; end $$;

create or replace function app.notify(uid uuid, t text, b text, l text default null) returns void language sql set search_path=app,public,extensions as
$$ insert into app.notifications(user_id,title,body,link) select uid,t,b,l where uid is not null $$;
create or replace function app.notify_admins(t text, b text, l text default null) returns void language sql set search_path=app,public,extensions as
$$ insert into app.notifications(user_id,title,body,link) select id,t,b,l from app.users where role='admin' $$;
create or replace function app.tx(o uuid, th uuid, us uuid, pr uuid, ty text, amt numeric, meth text, n text) returns void language sql set search_path=app,public,extensions as
$$ insert into app.transactions(order_id,thread_id,user_id,provider_id,type,amount,method,note) values (o,th,us,pr,ty,amt,meth,n) $$;

-- Contact-info detection (EN + AR, Arabic-Indic digits, spelled-out numbers). Item/inspiration links are exempt.
create or replace function app.contact_reason(txt text) returns text language plpgsql immutable as $$
declare s text; s2 text; d text;
begin
  if txt is null or txt='' then return null; end if;
  s := lower(translate(txt, '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'));
  if s ~ '(whats\s*app|wa\.me|واتس|وتساب|instagram|\yinsta\y|\yig\y|انستا|إنستا|facebook|fb\.com|\yfb\y|فيس\s*بوك|فيسبوك|telegram|t\.me/|تليجرام|تلجرام|تيليجرام|tiktok|تيك\s*توك|snapchat|\ysnap\y|سناب|messenger|ماسنجر|\yviber\y|\yimo\y)' then return 'social'; end if;
  if s ~ '(call me|dm me|text me|message me on|my number|my phone|my mobile|phone number|reach me|contact me|outside the app|pay me directly|vodafone cash|instapay|رقمي|رقم تليفوني|رقم موبايلي|رقم الموبايل|كلمني|كلميني|اتصل بي|اتصلي بي|ابعتلي على|راسلني|بره الابلكيشن|برا التطبيق|فودافون كاش|انستاباي)' then return 'phrase'; end if;
  s2 := regexp_replace(s, '(https?://|www\.)\S+', ' ', 'g');
  if s2 ~ '\d{8,}' then return 'phone'; end if;
  d := regexp_replace(s2, '(\d)[\s\-\.\(\)_/,]+(?=\d)', '\1', 'g');
  if d ~ '(^|\D)(\+?20|0020|0)1[0125]\d{8}' then return 'phone'; end if;
  if s2 ~ '(^|\s)@[a-z0-9_.]{3,}' then return 'handle'; end if;
  if s2 ~ '((zero|oh|one|two|three|four|five|six|seven|eight|nine|صفر|زيرو|واحد|اتنين|اثنين|تلاته|تلاتة|ثلاثة|اربعه|اربعة|أربعة|خمسه|خمسة|سته|ستة|سبعه|سبعة|تمانيه|تمانية|ثمانية|تسعه|تسعة)[\s,\-\.]*){6,}' then return 'spelled'; end if;
  return null;
end $$;

-- Returns true (and logs it for moderation) when text carries contact info. Callers return app.blocked() rather than
-- raising, so the log row is committed.
create or replace function app.guard(uid uuid, th uuid, fld text, txt text) returns boolean language plpgsql set search_path=app,public,extensions as $$
declare r text := app.contact_reason(txt);
begin
  if r is null then return false; end if;
  insert into app.blocked_messages(user_id,thread_id,field,body,reason) values (uid,th,fld,left(txt,500),r);
  return true;
end $$;
create or replace function app.blocked() returns jsonb language sql immutable as
$$ select jsonb_build_object('blocked',true,'error','Contact details (phone numbers, social handles, "call me"…) can''t be shared before a deposit is paid. This keeps your payment protected.|مينفعش مشاركة بيانات التواصل (أرقام، حسابات سوشيال، "كلمني"…) قبل دفع العربون. ده بيحافظ على حماية فلوسك.') $$;

create or replace function app.unlocked(b uuid, pr uuid) returns boolean language sql stable set search_path=app,public,extensions as
$$ select exists(select 1 from app.orders where buyer_id=b and provider_id=pr and paid>0 and status not in ('awaiting_deposit')) $$;

create or replace function app.ujson(u app.users) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select jsonb_build_object('id',u.id,'name',u.name,'phone',u.phone,'email',u.email,'role',u.role,'status',u.status,'lang',u.lang,
    'referral_code',u.referral_code,'rating',case when u.rating_count>0 then round(u.rating_sum/u.rating_count,1) end,'rating_count',u.rating_count) $$;

create or replace function app.is_pro(pr app.providers) returns boolean language sql stable as $$ select pr.tier='pro' and (pr.tier_until is null or pr.tier_until>now()) $$;
create or replace function app.is_new(pr app.providers) returns boolean language sql stable set search_path=app,public,extensions as
$$ select pr.status='verified' and pr.rating_count < app.cfn('new_boost_reviews') and pr.verified_at > now() - (app.cfn('new_boost_days')||' days')::interval $$;
create or replace function app.active_orders(pid uuid) returns int language sql stable set search_path=app,public,extensions as
$$ select count(*)::int from app.orders where provider_id=pid and status in ('deposit_paid','in_prep','balance_paid') $$;

create or replace function app.pjson(pr app.providers, viewer uuid, full_ boolean) returns jsonb language plpgsql stable set search_path=app,public,extensions as $$
declare j jsonb; act int; cat app.categories; unl boolean := false; own boolean := false;
begin
  select * into cat from app.categories where id=pr.category_id;
  act := app.active_orders(pr.id);
  if viewer is not null then own := (viewer = pr.user_id); unl := own or app.unlocked(viewer, pr.id); end if;
  j := jsonb_build_object('id',pr.id,'kind',pr.kind,'name',pr.name,'category_id',pr.category_id,'services',pr.services,'modes',pr.modes,
    'city',pr.city,'area',pr.area,'years',pr.years,'mode',pr.mode,'status',pr.status,'pro',app.is_pro(pr),
    'rating',case when pr.rating_count>0 then round(pr.rating_sum/pr.rating_count,1) end,'rating_count',pr.rating_count,
    'is_new',app.is_new(pr),'free_left',greatest(0, app.cfn('new_spec_free_orders')::int - pr.completed_orders),
    'capacity',case when act>=pr.capacity_limit then 'full' when act>=ceil(pr.capacity_limit*0.6) then 'limited' else 'open' end,
    'from_price',(select min(price) from app.packages where provider_id=pr.id and active),
    'cover',pr.thumb,'accepts_custom',pr.accepts_custom,
    'commitment_fee',coalesce(pr.commitment_fee,cat.commitment_fee,0),'visit_fee',coalesce(pr.visit_fee,cat.visit_fee,0),
    'demo',pr.is_demo,'favorite', viewer is not null and exists(select 1 from app.favorites where user_id=viewer and provider_id=pr.id));
  if full_ then
    j := j || jsonb_build_object('bio',pr.bio,'answers',pr.answers,'portfolio',pr.portfolio,'min_notice_days',pr.min_notice_days,
      'safety_share',pr.safety_share,'unavailable',pr.unavailable,'unlocked',unl,
      'booked',(select coalesce(jsonb_agg(date),'[]') from app.orders where provider_id=pr.id and date is not null and status in ('deposit_paid','in_prep','balance_paid','delivered')),
      'packages',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'price',price,'timeline',timeline,'includes',includes) order by sort,price),'[]') from app.packages where provider_id=pr.id and active),
      'reviews',(select coalesce(jsonb_agg(x),'[]') from (select jsonb_build_object('rating',r.rating,'body',r.body,'at',r.created_at,'by',split_part(us.name,' ',1)) x
                 from app.reviews r join app.users us on us.id=r.from_user where r.provider_id=pr.id and r.direction='b2p' and not r.hidden order by r.id desc limit 30) q));
    if unl then j := j || jsonb_build_object('phone',pr.phone,'social',pr.social); end if;
    if own then j := j || jsonb_build_object('capacity_limit',pr.capacity_limit,'payout',pr.payout,'has_id',pr.id_photo is not null,
      'reject_reason',pr.reject_reason,'strikes',pr.strikes,'views',pr.views,'completed_orders',pr.completed_orders,
      'verification_fee_paid',pr.verification_fee_paid,'tier_until',pr.tier_until,'own_commitment_fee',pr.commitment_fee,'own_visit_fee',pr.visit_fee); end if;
  end if;
  return j;
end $$;

-- ---------- auth ----------
create or replace function app.new_session(uid uuid) returns text language plpgsql set search_path=app,public,extensions as $$
declare t text := encode(gen_random_bytes(24),'hex');
begin
  insert into app.sessions(token,user_id,expires_at) values (encode(digest(t,'sha256'),'hex'), uid, now()+interval '60 days');
  return t;
end $$;

create or replace function app.clean_phone(ph text) returns text language sql immutable as
$$ select regexp_replace(translate(coalesce(ph,''), '٠١٢٣٤٥٦٧٨٩', '0123456789'), '[^0-9a-z]', '', 'gi') $$;

create or replace function app.pub_signup(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare ph text := lower(app.clean_phone(p->>'phone')); nu app.users; refu uuid;
begin
  if ph !~ '^01[0125][0-9]{8}$' then perform app.err('Enter a valid Egyptian mobile number (01XXXXXXXXX)','اكتب رقم موبايل مصري صحيح (01XXXXXXXXX)'); end if;
  if length(coalesce(p->>'password',''))<6 then perform app.err('Password must be at least 6 characters','كلمة السر لازم تكون ٦ حروف على الأقل'); end if;
  if length(trim(coalesce(p->>'name','')))<2 then perform app.err('Please enter your name','من فضلك اكتب اسمك'); end if;
  if coalesce((p->>'accept_terms')::boolean,false) is not true then perform app.err('Please accept the terms to continue','من فضلك وافق على الشروط للمتابعة'); end if;
  if exists(select 1 from app.users where phone=ph) then perform app.err('This number already has an account — log in instead','الرقم ده له حساب بالفعل — سجل دخول'); end if;
  select id into refu from app.users where referral_code = upper(nullif(p->>'ref',''));
  insert into app.users(phone,name,pass_hash,lang,referral_code,referred_by)
    values (ph, trim(p->>'name'), crypt(p->>'password', gen_salt('bf',8)), coalesce(p->>'lang','en'), upper(encode(gen_random_bytes(4),'hex')), refu)
    returning * into nu;
  perform app.notify(nu.id, 'Welcome 👋', 'Payments stay protected inside the app. Never pay a specialist outside it.', null);
  return jsonb_build_object('token', app.new_session(nu.id), 'user', app.ujson(nu));
end $$;

create or replace function app.pub_login(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare ph text := lower(app.clean_phone(p->>'phone')); nu app.users;
begin
  select * into nu from app.users where phone=ph;
  if nu.id is null then perform app.err('Wrong number or password','الرقم أو كلمة السر غلط'); end if;
  if nu.locked_until is not null and nu.locked_until>now() then perform app.err('Too many attempts. Try again in 15 minutes','محاولات كتير. جرب تاني بعد ١٥ دقيقة'); end if;
  if nu.pass_hash <> crypt(coalesce(p->>'password',''), nu.pass_hash) then
    update app.users set fails=fails+1, locked_until=case when fails+1>=8 then now()+interval '15 minutes' end where id=nu.id;
    return jsonb_build_object('error','Wrong number or password|الرقم أو كلمة السر غلط');
  end if;
  if nu.status='banned' then perform app.err('This account has been closed. Contact support.','الحساب ده اتقفل. تواصل مع الدعم.'); end if;
  update app.users set fails=0, locked_until=null, last_seen=now() where id=nu.id;
  return jsonb_build_object('token', app.new_session(nu.id), 'user', app.ujson(nu));
end $$;

create or replace function app.usr_logout(u app.users, p jsonb) returns jsonb language sql set search_path=app,public,extensions as
$$ with d as (delete from app.sessions where token=encode(digest(p->>'_token','sha256'),'hex') returning 1) select '{"ok":true}'::jsonb $$;

create or replace function app.usr_me(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers;
begin
  select * into pr from app.providers where user_id=u.id;
  return jsonb_build_object('user',app.ujson(u),
    'provider', case when pr.id is not null then app.pjson(pr,u.id,true) end,
    'unread', (select count(*) from app.notifications where user_id=u.id and not read),
    'unread_chats', (select count(*) from app.threads t where (t.buyer_id=u.id and t.last_at>t.buyer_read) or (t.provider_id=pr.id and t.last_at>t.provider_read)));
end $$;

create or replace function app.usr_profile_save(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare nu app.users;
begin
  update app.users set name=coalesce(nullif(trim(p->>'name'),''),name), email=coalesce(p->>'email',email), lang=coalesce(p->>'lang',lang) where id=u.id returning * into nu;
  return app.ujson(nu);
end $$;

create or replace function app.usr_password(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
begin
  if u.pass_hash <> crypt(coalesce(p->>'old',''), u.pass_hash) then perform app.err('Current password is wrong','كلمة السر الحالية غلط'); end if;
  if length(coalesce(p->>'new',''))<6 then perform app.err('Password must be at least 6 characters','كلمة السر لازم تكون ٦ حروف على الأقل'); end if;
  update app.users set pass_hash=crypt(p->>'new', gen_salt('bf',8)) where id=u.id;
  delete from app.sessions where user_id=u.id and token<>encode(digest(p->>'_token','sha256'),'hex');
  return '{"ok":true}';
end $$;

create or replace function app.usr_delete_request(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
begin
  update app.users set delete_requested=now() where id=u.id;
  perform app.notify_admins('Account deletion request', u.name||' ('||u.phone||') asked to delete their account', 'users');
  return '{"ok":true}';
end $$;

-- ---------- public catalogue ----------
create or replace function app.pub_config(u app.users, p jsonb) returns jsonb language sql stable set search_path=app,public,extensions as $$
  select jsonb_build_object(
    'settings',(select jsonb_object_agg(key,value) from app.settings where public),
    'categories',(select coalesce(jsonb_agg(to_jsonb(c) order by c.sort),'[]') from app.categories c where c.active),
    'occasions',(select coalesce(jsonb_agg(to_jsonb(o) order by o.sort),'[]') from app.occasions o where o.active)) $$;

create or replace function app.pub_search(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare q text := lower(trim(coalesce(p->>'q',''))); cat text := nullif(p->>'category',''); occ text := nullif(p->>'occasion','');
  cats jsonb; res jsonb; ads jsonb := '[]'; fresh jsonb; d date := nullif(p->>'date','')::date;
begin
  if occ is not null then select categories into cats from app.occasions where id=occ; end if;
  select coalesce(jsonb_agg(app.pjson(x,u.id,false)),'[]') into res from (
    select pr.* from app.providers pr join app.categories c on c.id=pr.category_id
    where pr.status in ('verified','pending') and c.active
      and (p->>'kind' is null or pr.kind=p->>'kind')
      and (cat is null or pr.category_id=cat)
      and (cats is null or cats ? pr.category_id)
      and (nullif(p->>'city','') is null or pr.city=p->>'city')
      and (nullif(p->>'mode','') is null or pr.modes ? (p->>'mode'))
      and (nullif(p->>'min_rating','') is null or (pr.rating_count>0 and pr.rating_sum/pr.rating_count >= (p->>'min_rating')::numeric))
      and (nullif(p->>'max_price','') is null or exists(select 1 from app.packages k where k.provider_id=pr.id and k.active and k.price <= (p->>'max_price')::numeric))
      and (d is null or pr.mode<>'appointment' or (not pr.unavailable ? d::text and not exists(select 1 from app.orders o where o.provider_id=pr.id and o.date=d and o.status in ('deposit_paid','in_prep','balance_paid','delivered'))))
      and (q='' or lower(pr.name) like '%'||q||'%' or lower(coalesce(pr.bio,'')) like '%'||q||'%' or lower(c.name_en) like '%'||q||'%' or c.name_ar like '%'||q||'%'
           or lower(pr.services::text) like '%'||q||'%' or lower(coalesce(pr.area,'')) like '%'||q||'%')
    order by (pr.status='verified') desc, case when pr.rating_count>0 then pr.rating_sum/pr.rating_count else 0 end desc, pr.rating_count desc, pr.created_at
    limit 60) x;
  if cat is not null then
    select coalesce(jsonb_agg(app.pjson(pr,u.id,false)),'[]') into ads from (
      select pr.* from app.ads a join app.providers pr on pr.id=a.provider_id
      where a.category_id=cat and a.status='active' and current_date between a.start_date and a.end_date and pr.status='verified' order by a.id limit 2) pr;
    select app.pjson(pr,u.id,false) into fresh from app.providers pr
      where pr.category_id=cat and pr.rating_count=0 and app.is_new(pr) order by md5(pr.id::text||current_date::text) limit 1;
  end if;
  return jsonb_build_object('ads',ads,'fresh',fresh,'results',res);
end $$;

create or replace function app.pub_provider(u app.users, p jsonb) returns jsonb language plpgsql set search_path=app,public,extensions as $$
declare pr app.providers;
begin
  select * into pr from app.providers where id=(p->>'id')::uuid;
  if pr.id is null or (pr.status not in ('verified','pending') and pr.user_id is distinct from u.id) then perform app.err('This profile is not available','الصفحة دي مش متاحة'); end if;
  if pr.user_id is distinct from u.id then update app.providers set views=views+1 where id=pr.id; end if;
  return app.pjson(pr,u.id,true);
end $$;
