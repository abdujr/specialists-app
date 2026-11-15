-- Specialists marketplace: schema. Everything lives in the private "app" schema;
-- the only thing exposed over the REST API is public.api().
drop schema if exists app cascade;
create schema app;
revoke all on schema app from public;

create table app.settings (key text primary key, value jsonb not null, public boolean not null default false, label text);

create table app.categories (
  id text primary key, kind text not null default 'specialist',           -- specialist | homepro
  name_en text not null, name_ar text not null, icon text default '✨',
  services jsonb not null default '[]', questions jsonb not null default '[]',
  mode text not null default 'production',                                 -- appointment | production
  needs_address boolean not null default true,
  min_price numeric not null default 0, commitment_fee numeric not null default 0,
  visit_fee numeric not null default 0, ad_price_day numeric not null default 100,
  active boolean not null default true, sort int not null default 0);

create table app.occasions (id text primary key, name_en text, name_ar text, icon text, categories jsonb not null default '[]', active boolean default true, sort int default 0);

create table app.users (
  id uuid primary key default gen_random_uuid(), phone text unique not null, email text, name text not null,
  pass_hash text not null, role text not null default 'user', status text not null default 'active',
  lang text default 'en', rating_sum numeric default 0, rating_count int default 0,
  referral_code text unique, referred_by uuid, fails int default 0, locked_until timestamptz,
  is_demo boolean default false, delete_requested timestamptz, created_at timestamptz default now(), last_seen timestamptz);

create table app.sessions (token text primary key, user_id uuid not null references app.users on delete cascade, created_at timestamptz default now(), expires_at timestamptz not null);

create table app.providers (
  id uuid primary key default gen_random_uuid(), user_id uuid unique not null references app.users on delete cascade,
  kind text not null default 'specialist', name text not null, category_id text references app.categories,
  services jsonb default '[]', modes jsonb default '[]', city text, area text, bio text, years int default 0,
  answers jsonb default '{}', mode text default 'production', capacity_limit int default 5, min_notice_days int default 2,
  accepts_custom boolean default true, commitment_fee numeric, visit_fee numeric, unavailable jsonb default '[]',
  safety_share boolean default false, phone text, social text, id_photo text, payout jsonb default '{}',
  portfolio jsonb default '[]', thumb text, status text not null default 'draft',     -- draft|pending|verified|rejected|suspended|blacklisted
  reject_reason text, verified_at timestamptz, verification_fee_paid boolean default false, strikes int default 0,
  tier text default 'free', tier_until timestamptz, rating_sum numeric default 0, rating_count int default 0,
  completed_orders int default 0, views int default 0, is_demo boolean default false, created_at timestamptz default now());

create table app.packages (id uuid primary key default gen_random_uuid(), provider_id uuid not null references app.providers on delete cascade,
  name text not null, price numeric not null, timeline text, includes text, active boolean default true, sort int default 0);

create table app.events (id uuid primary key default gen_random_uuid(), user_id uuid not null references app.users on delete cascade,
  occasion_id text, name text not null, date date, active boolean default true, created_at timestamptz default now());

create table app.threads (
  id uuid primary key default gen_random_uuid(), buyer_id uuid not null references app.users on delete cascade,
  provider_id uuid not null references app.providers on delete cascade, kind text not null default 'chat',  -- chat|custom|visit
  status text not null default 'open',                                    -- open|closed|converted
  fee numeric default 0, fee_status text default 'none',                  -- none|held|refunded|credited|earned
  description text, links text, urgency text, visited boolean default false, responded boolean default false,
  price_frozen_at timestamptz, event_id uuid, created_at timestamptz default now(), last_at timestamptz default now(),
  buyer_read timestamptz default now(), provider_read timestamptz default now());

create table app.messages (id bigserial primary key, thread_id uuid not null references app.threads on delete cascade,
  sender_id uuid, kind text default 'text', body text, meta jsonb default '{}', created_at timestamptz default now());

create table app.blocked_messages (id bigserial primary key, user_id uuid, thread_id uuid, field text, body text, reason text, created_at timestamptz default now());

create sequence app.order_seq start 1001;
create table app.orders (
  id uuid primary key default gen_random_uuid(), code text unique not null,
  buyer_id uuid not null references app.users, provider_id uuid not null references app.providers,
  package_id uuid, thread_id uuid, event_id uuid, title text not null, items jsonb default '[]',
  total numeric not null, deposit_due numeric not null, paid numeric not null default 0, credit numeric default 0,
  status text not null default 'awaiting_deposit', prev_status text,
  -- awaiting_deposit|deposit_paid|in_prep|balance_paid|delivered|completed|cancelled|refunded|disputed
  date date, timeline text, address text, details text, allow_full boolean default false,
  pending_change jsonb, stalled boolean default false,
  commission_pct numeric, commission_amt numeric default 0, payout_amt numeric default 0, refund_amt numeric default 0,
  cancel_reason text, deposit_at timestamptz, delivered_at timestamptz, completed_at timestamptz, created_at timestamptz default now());

create table app.transactions (id bigserial primary key, order_id uuid, thread_id uuid, user_id uuid, provider_id uuid,
  type text not null, amount numeric not null, method text, note text, created_at timestamptz default now());
  -- type: payment|refund|release|commission|fee_earned|ad|tier|verification|gateway_fee

create table app.payouts (id bigserial primary key, provider_id uuid not null, order_id uuid, thread_id uuid, amount numeric not null,
  status text default 'pending', note text, created_at timestamptz default now(), paid_at timestamptz);

create table app.disputes (id bigserial primary key, order_id uuid not null references app.orders, opened_by uuid, role text,
  reason text, status text default 'open', fault text, refund_amt numeric, release_amt numeric, admin_note text,
  created_at timestamptz default now(), resolved_at timestamptz);

create table app.reviews (id bigserial primary key, order_id uuid not null references app.orders, from_user uuid, provider_id uuid, buyer_id uuid,
  direction text not null, rating int not null check (rating between 1 and 5), body text, hidden boolean default false,
  created_at timestamptz default now(), unique(order_id, direction));

create table app.ads (id bigserial primary key, provider_id uuid not null references app.providers on delete cascade, category_id text,
  start_date date not null, end_date date not null, amount numeric, status text default 'active', created_at timestamptz default now());

create table app.notifications (id bigserial primary key, user_id uuid not null, title text, body text, link text, read boolean default false, created_at timestamptz default now());
create table app.favorites (user_id uuid, provider_id uuid, primary key(user_id, provider_id));
create table app.tickets (id bigserial primary key, user_id uuid, kind text default 'support', subject text, body text, target text,
  status text default 'open', reply text, created_at timestamptz default now(), replied_at timestamptz);
create table app.audit (id bigserial primary key, admin_id uuid, action text, target text, meta jsonb, created_at timestamptz default now());

create index on app.orders(buyer_id); create index on app.orders(provider_id); create index on app.orders(status);
create index on app.messages(thread_id, id); create index on app.threads(buyer_id); create index on app.threads(provider_id);
create index on app.notifications(user_id, id desc); create index on app.providers(category_id, status);
create index on app.transactions(order_id); create index on app.sessions(user_id);

-- Defence in depth: RLS on, no policies => nothing readable except through app functions.
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname='app' loop
    execute format('alter table app.%I enable row level security', t);
  end loop; end $$;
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
set search_path=app,public,extensions;

insert into app.settings(key,value,public,label) values
('app_name','"Specialists"'::jsonb,true,'App name shown in the app'),
('commission_pct','10'::jsonb,true,'Commission % on each completed order'),
('pro_commission_pct','7'::jsonb,true,'Commission % for Pro specialists'),
('deposit_pct','30'::jsonb,true,'Deposit % of the order total'),
('cancel_fee_pct','15'::jsonb,true,'Cancellation fee % of order total (after preparation started)'),
('auto_complete_hours','48'::jsonb,true,'Hours before a delivered order auto-completes'),
('response_hours','48'::jsonb,true,'Hours a specialist has to answer a paid request before auto-refund'),
('stalled_hours','72'::jsonb,false,'Hours with no buyer details before an order is flagged stalled'),
('stalled_hold_days','7'::jsonb,false,'Extra days a stalled payment is held by the platform'),
('verification_fee','50'::jsonb,true,'One-time verification fee (EGP)'),
('new_spec_free_orders','2'::jsonb,true,'Commission-free orders for a new specialist'),
('new_boost_reviews','3'::jsonb,true,'New-specialist boost ends after this many reviews'),
('new_boost_days','60'::jsonb,false,'New-specialist boost maximum days'),
('strikes_to_suspend','3'::jsonb,false,'Cancellations / no-shows before auto-suspension'),
('refund_days','"7 to 14 business days"'::jsonb,true,'Refund timing text shown to buyers'),
('gateway_fee_pct','2.75'::jsonb,false,'Payment gateway fee % (used when allocating refund fees)'),
('pro_price_month','199'::jsonb,true,'Pro tier price per 30 days (EGP)'),
('ad_week_discount_pct','15'::jsonb,true,'Discount % on the 7-day ad bundle (Pro only)'),
('payment_mode','"test"'::jsonb,true,'Payment mode: test = simulated payments, anything else = payments disabled'),
('maintenance','false'::jsonb,true,'Maintenance mode (blocks everyone except admins)'),
('announcement_en','""'::jsonb,true,'Banner announcement (English)'),
('announcement_ar','""'::jsonb,true,'Banner announcement (Arabic)'),
('support_email','""'::jsonb,true,'Support email shown in the app'),
('cities','[["Cairo", "القاهرة"], ["Giza", "الجيزة"], ["Alexandria", "الإسكندرية"], ["New Cairo", "القاهرة الجديدة"], ["6th of October", "٦ أكتوبر"], ["Sheikh Zayed", "الشيخ زايد"], ["Mansoura", "المنصورة"], ["Tanta", "طنطا"], ["Zagazig", "الزقازيق"], ["Ismailia", "الإسماعيلية"], ["Port Said", "بورسعيد"], ["Suez", "السويس"], ["Assiut", "أسيوط"], ["Luxor", "الأقصر"], ["Aswan", "أسوان"], ["Hurghada", "الغردقة"]]'::jsonb,true,'Cities (English, Arabic)'),
('terms_en','"By using the app you agree that: (1) all payments are made inside the app and held until the order is confirmed; (2) sharing contact details before a deposit is paid is not allowed; (3) asking for or making payment outside the app leads to immediate removal; (4) refunds take 7 to 14 business days; (5) the app team is the final decision-maker on disputes. This is placeholder text — replace it with terms reviewed by a lawyer before launch."'::jsonb,true,'Terms of use (English)'),
('terms_ar','"باستخدامك للتطبيق انت موافق على: (١) كل المدفوعات بتتم جوه التطبيق وبتفضل محجوزة لحد تأكيد الطلب؛ (٢) ممنوع مشاركة بيانات التواصل قبل دفع العربون؛ (٣) طلب أو دفع أي مبلغ بره التطبيق بيؤدي لإيقاف الحساب فوراً؛ (٤) الاسترداد بياخد من ٧ ل ١٤ يوم عمل؛ (٥) فريق التطبيق هو صاحب القرار النهائي في النزاعات. ده نص مؤقت — لازم يتراجع من محامي قبل الإطلاق."'::jsonb,true,'Terms of use (Arabic)'),
('_jobs_at','"2000-01-01T00:00:00Z"'::jsonb,false,null);

insert into app.categories(id,kind,name_en,name_ar,icon,services,questions,mode,needs_address,min_price,commitment_fee,visit_fee,ad_price_day,active,sort) values
('handmade','specialist','Handmade & Crafts','هاند ميد وحرف يدوية','🧶','[{"en": "Crochet", "ar": "كروشيه"}, {"en": "Knitting", "ar": "تريكو"}, {"en": "Embroidery", "ar": "تطريز"}, {"en": "Macramé", "ar": "مكرمية"}, {"en": "Amigurumi toys", "ar": "عرايس أميجورومي"}, {"en": "Candles & soap", "ar": "شموع وصابون"}, {"en": "Resin art", "ar": "ريزن"}, {"en": "Pottery", "ar": "فخار"}]'::jsonb,'[{"k": "materials", "en": "Materials used", "ar": "الخامات المستخدمة", "type": "text"}, {"k": "stock", "en": "Made-to-order or ready stock?", "ar": "حسب الطلب ولا جاهز؟", "type": "select", "opts": [{"en": "Made to order", "ar": "حسب الطلب"}, {"en": "Ready stock", "ar": "جاهز"}, {"en": "Both", "ar": "الاتنين"}]}, {"k": "time", "en": "Production time", "ar": "مدة التنفيذ", "type": "text"}, {"k": "custom", "en": "Custom sizes & colors available", "ar": "مقاسات وألوان حسب الطلب", "type": "bool"}]'::jsonb,'production',true,100,20,0,40,true,0),
('gifts','specialist','Custom Gifts & Personalization','هدايا مخصصة','🎁','[{"en": "Gift boxes", "ar": "بوكسات هدايا"}, {"en": "Engraved items", "ar": "حفر على الهدايا"}, {"en": "Photo frames & albums", "ar": "براويز وألبومات"}, {"en": "Name jewelry", "ar": "إكسسوارات بالاسم"}, {"en": "Personalized stationery", "ar": "أدوات مكتبية مخصصة"}, {"en": "Scrapbooks", "ar": "سكراب بوك"}, {"en": "Corporate gifts", "ar": "هدايا شركات"}]'::jsonb,'[{"k": "what", "en": "What can be personalized", "ar": "إيه اللي ممكن يتخصص", "type": "text"}, {"k": "moq", "en": "Minimum order quantity", "ar": "أقل كمية للطلب", "type": "text"}, {"k": "time", "en": "Production time", "ar": "مدة التنفيذ", "type": "text"}, {"k": "bulk", "en": "Accepts bulk / corporate orders", "ar": "بيقبل طلبات كميات / شركات", "type": "bool"}]'::jsonb,'production',true,100,20,0,40,true,1),
('sewing','specialist','Sewing, Tailoring & Fashion','خياطة وتفصيل وأزياء','🧵','[{"en": "Custom tailoring", "ar": "تفصيل"}, {"en": "Alterations", "ar": "تعديلات"}, {"en": "Dressmaking", "ar": "فساتين"}, {"en": "Abaya design", "ar": "عبايات"}, {"en": "Costume making", "ar": "ملابس تنكرية"}, {"en": "Garment embroidery", "ar": "تطريز ملابس"}]'::jsonb,'[{"k": "type", "en": "Type of work", "ar": "نوع الشغل", "type": "select", "opts": [{"en": "New garments", "ar": "تفصيل جديد"}, {"en": "Alterations", "ar": "تعديلات"}, {"en": "Design", "ar": "تصميم"}, {"en": "All", "ar": "الكل"}]}, {"k": "fabric", "en": "Who supplies fabric?", "ar": "مين بيجيب القماش؟", "type": "select", "opts": [{"en": "Me", "ar": "أنا"}, {"en": "The customer", "ar": "العميل"}, {"en": "Either", "ar": "أي حد"}]}, {"k": "measure", "en": "How measurements are taken", "ar": "طريقة أخذ المقاسات", "type": "text"}, {"k": "fittings", "en": "Fittings included", "ar": "البروفات متضمنة", "type": "bool"}]'::jsonb,'production',true,150,30,0,50,true,2),
('wedding','specialist','Wedding & Engagement','أفراح وخطوبة','💍','[{"en": "Wedding planning", "ar": "تنظيم أفراح"}, {"en": "Engagement planning", "ar": "تنظيم خطوبة"}, {"en": "Katb ketab planning", "ar": "تنظيم كتب كتاب"}, {"en": "Kosha & stage decor", "ar": "كوشة وديكور"}, {"en": "Zaffa band", "ar": "زفة"}, {"en": "DJ & sound", "ar": "دي جي وصوت"}, {"en": "Bouquets", "ar": "بوكيهات ورد"}, {"en": "Bridal car decoration", "ar": "تزيين عربية العروسة"}, {"en": "Favors", "ar": "توزيعات"}]'::jsonb,'[{"k": "events", "en": "Event types covered", "ar": "أنواع المناسبات", "type": "text"}, {"k": "venues", "en": "Venues worked at", "ar": "أماكن اشتغلت فيها", "type": "text"}, {"k": "guests", "en": "Guest capacity", "ar": "عدد المعازيم", "type": "text"}, {"k": "travel", "en": "Travels outside city", "ar": "بيسافر بره المدينة", "type": "bool"}]'::jsonb,'appointment',true,1000,100,0,150,true,3),
('parties','specialist','Parties & Celebrations','حفلات ومناسبات','🎈','[{"en": "Birthday planning", "ar": "أعياد ميلاد"}, {"en": "Balloon decor", "ar": "ديكور بالونات"}, {"en": "Kids entertainers", "ar": "فقرات أطفال"}, {"en": "Baby shower & sebou", "ar": "بيبي شاور وسبوع"}, {"en": "Graduation parties", "ar": "حفلات تخرج"}, {"en": "Custom cakes", "ar": "تورت مخصصة"}, {"en": "Dessert tables", "ar": "ترابيزة حلويات"}, {"en": "Photo booth", "ar": "فوتو بوث"}]'::jsonb,'[{"k": "who", "en": "Who you celebrate with", "ar": "بتنظم لمين", "type": "select", "opts": [{"en": "Kids", "ar": "أطفال"}, {"en": "Adults", "ar": "كبار"}, {"en": "Both", "ar": "الاتنين"}]}, {"k": "guests", "en": "Guest count", "ar": "عدد الضيوف", "type": "text"}, {"k": "themes", "en": "Themes offered", "ar": "الثيمات المتاحة", "type": "text"}, {"k": "setup", "en": "Setup & teardown included", "ar": "التركيب والفك متضمن", "type": "bool"}]'::jsonb,'appointment',true,300,50,0,80,true,4),
('beauty','specialist','Beauty & Styling','تجميل وستايل','💄','[{"en": "Bridal makeup", "ar": "ميكب عرايس"}, {"en": "Party makeup", "ar": "ميكب سواريه"}, {"en": "Hairstyling", "ar": "تصفيف شعر"}, {"en": "Nails", "ar": "أظافر"}, {"en": "Henna", "ar": "حنة"}, {"en": "Lashes & brows", "ar": "رموش وحواجب"}, {"en": "Personal styling", "ar": "ستايلست"}]'::jsonb,'[{"k": "services", "en": "Services offered", "ar": "الخدمات", "type": "text"}, {"k": "where", "en": "Home service or studio", "ar": "في البيت ولا في الاستوديو", "type": "select", "opts": [{"en": "Home service", "ar": "في البيت"}, {"en": "Studio", "ar": "في الاستوديو"}, {"en": "Both", "ar": "الاتنين"}]}, {"k": "clients", "en": "Clients served", "ar": "العملاء", "type": "select", "opts": [{"en": "Women", "ar": "سيدات"}, {"en": "Men", "ar": "رجال"}, {"en": "Both", "ar": "الاتنين"}]}, {"k": "trial", "en": "Offers a bridal trial", "ar": "بروفة للعروسة", "type": "bool"}]'::jsonb,'appointment',true,200,50,0,80,true,5),
('photo','specialist','Photography & Video','تصوير وفيديو','📷','[{"en": "Event photography", "ar": "تصوير مناسبات"}, {"en": "Wedding video", "ar": "فيديو أفراح"}, {"en": "Newborn shoots", "ar": "تصوير مواليد"}, {"en": "Engagement shoots", "ar": "سيشن خطوبة"}, {"en": "Graduation shoots", "ar": "سيشن تخرج"}, {"en": "Drone shots", "ar": "تصوير درون"}, {"en": "Editing", "ar": "مونتاج"}, {"en": "Photo books", "ar": "فوتو بوك"}]'::jsonb,'[{"k": "type", "en": "Photo, video or both", "ar": "صور ولا فيديو ولا الاتنين", "type": "select", "opts": [{"en": "Photo", "ar": "صور"}, {"en": "Video", "ar": "فيديو"}, {"en": "Both", "ar": "الاتنين"}]}, {"k": "events", "en": "Event types", "ar": "أنواع المناسبات", "type": "text"}, {"k": "delivery", "en": "Delivery time", "ar": "مدة التسليم", "type": "text"}, {"k": "drone", "en": "Has a drone permit", "ar": "معاه تصريح درون", "type": "bool"}]'::jsonb,'appointment',false,500,80,0,120,true,6),
('art','specialist','Art, Design & Invitations','فن وتصميم ودعوات','🎨','[{"en": "Portraits & caricatures", "ar": "بورتريه وكاريكاتير"}, {"en": "Arabic calligraphy", "ar": "خط عربي"}, {"en": "Digital illustration", "ar": "رسم ديجيتال"}, {"en": "Invitation design", "ar": "تصميم دعوات"}, {"en": "Video invitations", "ar": "دعوات فيديو"}, {"en": "Hand-painted signs", "ar": "لوحات مرسومة"}, {"en": "Wall murals", "ar": "رسم على الحوائط"}]'::jsonb,'[{"k": "style", "en": "Style", "ar": "الستايل", "type": "text"}, {"k": "formats", "en": "Delivery formats", "ar": "صيغ التسليم", "type": "text"}, {"k": "revisions", "en": "Revisions included", "ar": "عدد التعديلات", "type": "text"}, {"k": "delivery", "en": "Delivery time", "ar": "مدة التسليم", "type": "text"}]'::jsonb,'production',false,100,20,0,40,true,7),
('home','specialist','Home Styling & Decor','ديكور وتنسيق منزلي','🛋️','[{"en": "Interior design", "ar": "تصميم داخلي"}, {"en": "3D visualization", "ar": "تصميم 3D"}, {"en": "Custom curtains", "ar": "ستائر"}, {"en": "Upholstery", "ar": "تنجيد"}, {"en": "Furniture upcycling", "ar": "تجديد أثاث"}, {"en": "Custom woodwork", "ar": "نجارة حسب الطلب"}, {"en": "Home organizing", "ar": "تنظيم البيت"}, {"en": "Plant styling", "ar": "تنسيق نباتات"}]'::jsonb,'[{"k": "services", "en": "Services offered", "ar": "الخدمات", "type": "text"}, {"k": "projects", "en": "Project types", "ar": "أنواع المشاريع", "type": "text"}, {"k": "consult", "en": "Consultation", "ar": "الاستشارة", "type": "select", "opts": [{"en": "On-site", "ar": "في المكان"}, {"en": "Online", "ar": "أونلاين"}, {"en": "Both", "ar": "الاتنين"}]}, {"k": "scope", "en": "Scope", "ar": "نطاق الشغل", "type": "select", "opts": [{"en": "Design only", "ar": "تصميم بس"}, {"en": "Design + execution", "ar": "تصميم وتنفيذ"}]}]'::jsonb,'production',true,500,80,0,120,true,8),
('buyforme','specialist','Buy-for-Me & Importing','اشتريلي واستيراد','🛍️','[{"en": "Shein orders", "ar": "طلبات شي إن"}, {"en": "AliExpress orders", "ar": "طلبات علي إكسبريس"}, {"en": "Temu orders", "ar": "طلبات تيمو"}, {"en": "Amazon orders", "ar": "طلبات أمازون"}, {"en": "iHerb orders", "ar": "طلبات آي هيرب"}, {"en": "Import from China", "ar": "استيراد من الصين"}, {"en": "Import from Turkey", "ar": "استيراد من تركيا"}, {"en": "Bring items from abroad", "ar": "حاجات من بره"}, {"en": "Group orders", "ar": "طلبات جماعية"}, {"en": "Hard-to-find items", "ar": "حاجات صعب تتلاقى"}]'::jsonb,'[{"k": "platforms", "en": "Platforms ordered from", "ar": "المواقع اللي بتطلب منها", "type": "text"}, {"k": "fee", "en": "Flat fee or percentage", "ar": "عمولة ثابتة ولا نسبة", "type": "select", "opts": [{"en": "Flat fee", "ar": "مبلغ ثابت"}, {"en": "Percentage", "ar": "نسبة"}]}, {"k": "ship", "en": "Shipping time", "ar": "مدة الشحن", "type": "text"}, {"k": "customs", "en": "Who pays customs", "ar": "مين بيدفع الجمارك", "type": "select", "opts": [{"en": "Buyer", "ar": "المشتري"}, {"en": "Included in my fee", "ar": "متضمنة في عمولتي"}]}]'::jsonb,'production',true,0,20,0,40,true,9),
('plumber','homepro','Plumber','سباك','🚰','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,100,60,true,20),
('electrician','homepro','Electrician','كهربائي','💡','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,100,60,true,21),
('ac','homepro','AC Technician','فني تكييف','❄️','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,150,60,true,22),
('appliance','homepro','Appliance Repair','صيانة أجهزة','🔌','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,120,60,true,23),
('painter','homepro','Painter','نقاش','🖌️','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,0,60,true,24),
('carpenter','homepro','Carpenter','نجار','🪚','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,100,60,true,25),
('locksmith','homepro','Locksmith','فني أقفال','🔑','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,90,60,true,26),
('cleaning','homepro','Cleaning & Pest Control','تنظيف ومكافحة حشرات','🧹','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,0,60,true,27),
('handyman','homepro','General Handyman','صيانة عامة','🛠️','[]'::jsonb,'[{"k": "jobs", "en": "Typical jobs you take", "ar": "الشغل اللي بتعمله", "type": "text"}, {"k": "tools", "en": "Brings own tools & parts", "ar": "بيجيب العدة وقطع الغيار", "type": "bool"}, {"k": "hours", "en": "Working hours", "ar": "مواعيد الشغل", "type": "text"}, {"k": "emergency", "en": "Takes emergency calls", "ar": "بيقبل طوارئ", "type": "bool"}]'::jsonb,'production',true,0,0,90,60,true,28);

insert into app.occasions(id,name_en,name_ar,icon,categories,sort) values
('wedding','Wedding','فرح','💍','["wedding", "beauty", "photo", "art"]'::jsonb,0),
('baby','New baby','مولود جديد','👶','["parties", "gifts", "photo", "home"]'::jsonb,1),
('birthday','Birthday','عيد ميلاد','🎂','["parties", "gifts", "photo", "beauty"]'::jsonb,2),
('graduation','Graduation','تخرج','🎓','["photo", "gifts", "parties", "art"]'::jsonb,3);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo01','Loop & Thread by Mariam',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Loop & Thread by Mariam','handmade','[{"en": "Crochet", "ar": "كروشيه"}, {"en": "Knitting", "ar": "تريكو"}, {"en": "Amigurumi toys", "ar": "عرايس أميجورومي"}]'::jsonb,'["delivery"]'::jsonb,'Cairo','Maadi','Handmade crochet bags, tops and baby sets. Every piece is made to order in the colours you choose.',4,'production',5,3,'verified',now() - interval '8 days',true,47,10,10,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '24 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Crochet tote bag',450,'7 to 10 days','Lined tote bag
Your choice of 2 colours
Gift wrapping',0),('Baby set (3 pieces)',650,'10 to 14 days','Hat, booties and blanket
Soft cotton yarn
Name tag',1),('Amigurumi toy',300,'5 to 7 days','20 cm toy
Safety eyes
Custom colours',2)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo02','Nour Gift Studio',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Nour Gift Studio','gifts','[{"en": "Gift boxes", "ar": "بوكسات هدايا"}, {"en": "Engraved items", "ar": "حفر على الهدايا"}, {"en": "Corporate gifts", "ar": "هدايا شركات"}]'::jsonb,'["delivery"]'::jsonb,'Giza','Dokki','Personalised gift boxes for birthdays, graduations and corporate events.',3,'production',5,3,'verified',now() - interval '11 days',true,28,6,6,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '28 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Classic gift box',550,'3 to 5 days','Box with 5 curated items
Handwritten card
Ribbon & wrap',0),('Luxury engraved box',1200,'5 to 7 days','Engraved wooden box
8 items
Name engraving',1)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo03','Atelier Salma',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Atelier Salma','sewing','[{"en": "Custom tailoring", "ar": "تفصيل"}, {"en": "Dressmaking", "ar": "فساتين"}, {"en": "Abaya design", "ar": "عبايات"}]'::jsonb,'["studio", "delivery"]'::jsonb,'Cairo','Heliopolis','Custom dresses and abayas with two fittings included.',9,'production',5,3,'verified',now() - interval '14 days',true,19,4,4,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '32 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Soirée dress',3500,'3 weeks','Design consultation
2 fittings
Fabric sourcing help',0),('Abaya — custom',1800,'10 days','Measurements at studio
1 fitting',1)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo04','Dream Day Weddings',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Dream Day Weddings','wedding','[{"en": "Wedding planning", "ar": "تنظيم أفراح"}, {"en": "Engagement planning", "ar": "تنظيم خطوبة"}, {"en": "Kosha & stage decor", "ar": "كوشة وديكور"}, {"en": "Zaffa band", "ar": "زفة"}]'::jsonb,'["buyer"]'::jsonb,'Cairo','New Cairo','Full wedding and engagement planning: kosha, flowers, zaffa and coordination on the day.',7,'appointment',5,3,'verified',now() - interval '17 days',true,58,12,12,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '36 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Engagement — essentials',12000,'On the day','Kosha & stage decor
Flower arrangements
On-day coordinator',0),('Wedding — full planning',45000,'On the day','Venue styling
Zaffa band
DJ & sound
Bridal car decoration
Coordinator team',1)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo05','Balloona Parties',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Balloona Parties','parties','[{"en": "Birthday planning", "ar": "أعياد ميلاد"}, {"en": "Balloon decor", "ar": "ديكور بالونات"}, {"en": "Baby shower & sebou", "ar": "بيبي شاور وسبوع"}]'::jsonb,'["buyer"]'::jsonb,'Giza','Sheikh Zayed','Balloon decor, dessert tables and kids entertainers for birthdays and sebou.',2,'appointment',5,3,'verified',now() - interval '20 days',true,0,0,0,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '40 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Birthday decor — small',1800,'On the day','Balloon arch
Backdrop
Setup & teardown',0),('Sebou package',3200,'On the day','Decor
Giveaways for 30
Setup & teardown',1)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo06','Glam by Hana',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Glam by Hana','beauty','[{"en": "Bridal makeup", "ar": "ميكب عرايس"}, {"en": "Party makeup", "ar": "ميكب سواريه"}, {"en": "Hairstyling", "ar": "تصفيف شعر"}]'::jsonb,'["buyer", "studio"]'::jsonb,'Cairo','Nasr City','Bridal and soirée makeup with a trial session for brides.',6,'appointment',5,3,'verified',now() - interval '23 days',true,39,8,8,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '44 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Soirée makeup',900,'On the day','Full face makeup
Lashes',0),('Bridal package',5500,'On the day','Trial session
Wedding-day makeup
Hair styling
Touch-up kit',1)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo07','Lens Stories',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Lens Stories','photo','[{"en": "Event photography", "ar": "تصوير مناسبات"}, {"en": "Newborn shoots", "ar": "تصوير مواليد"}, {"en": "Engagement shoots", "ar": "سيشن خطوبة"}]'::jsonb,'["buyer"]'::jsonb,'Alexandria','Smouha','Wedding, engagement and newborn photography across Alexandria and the North Coast.',5,'appointment',5,3,'verified',now() - interval '26 days',true,24,5,5,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '48 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Engagement session',2500,'On the day','2 hours
60 edited photos
Online gallery',0),('Wedding day',9000,'On the day','Full day coverage
300 edited photos
Highlight reel',1)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo08','Khatt by Youssef',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Khatt by Youssef','art','[{"en": "Arabic calligraphy", "ar": "خط عربي"}, {"en": "Invitation design", "ar": "تصميم دعوات"}]'::jsonb,'["delivery", "online"]'::jsonb,'Cairo','Zamalek','Arabic calligraphy pieces and wedding invitation design.',8,'production',5,3,'verified',now() - interval '29 days',true,15,3,3,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '52 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Invitation design',700,'4 to 6 days','2 concepts
3 revisions
Print-ready files',0),('Calligraphy canvas 50×70',1600,'10 days','Hand-painted
Your phrase
Framed',1)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo09','Casa Styling',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','Casa Styling','home','[{"en": "Interior design", "ar": "تصميم داخلي"}, {"en": "3D visualization", "ar": "تصميم 3D"}]'::jsonb,'["buyer", "online"]'::jsonb,'Cairo','New Cairo','Interior design and 3D visualisation for apartments and villas.',6,'production',5,3,'pending',null,true,0,0,0,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '56 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Room design — 3D',3000,'2 weeks','Layout plan
3D renders
Shopping list',0)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo10','ShopBridge',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'specialist','ShopBridge','buyforme','[{"en": "Shein orders", "ar": "طلبات شي إن"}, {"en": "Temu orders", "ar": "طلبات تيمو"}, {"en": "Amazon orders", "ar": "طلبات أمازون"}]'::jsonb,'["delivery"]'::jsonb,'Cairo','Nasr City','Shein, Temu and Amazon orders delivered to your door. Send the links and get a full quote.',3,'production',5,3,'verified',now() - interval '35 days',true,33,7,7,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '60 days' from u returning id)
insert into app.packages(provider_id,name,price,timeline,includes,sort) select pr.id,v.n,v.p,v.t,v.i,v.s from pr,(values ('Order handling — up to 5 items',150,'14 to 21 days','Ordering & tracking
Customs handling
Delivery in Cairo & Giza',0)) v(n,p,t,i,s);

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo20','Usta Mahmoud — Plumbing',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'homepro','Usta Mahmoud — Plumbing','plumber','[]'::jsonb,'["buyer"]'::jsonb,'Cairo','Shubra','Leaks, heaters, mixers and full bathroom plumbing.',15,'production',5,3,'verified',now() - interval '65 days',true,44,9,9,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '100 days' from u returning id)
insert into app.audit(action) select null from pr where false;

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo21','Karim Electric',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'homepro','Karim Electric','electrician','[]'::jsonb,'["buyer"]'::jsonb,'Giza','Haram','Wiring faults, panels, lighting and fans.',10,'production',5,3,'verified',now() - interval '68 days',true,18,4,4,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '104 days' from u returning id)
insert into app.audit(action) select null from pr where false;

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo22','CoolFix AC',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'homepro','CoolFix AC','ac','[]'::jsonb,'["buyer"]'::jsonb,'Cairo','Nasr City','AC installation, gas refill and deep cleaning.',8,'production',5,3,'verified',now() - interval '71 days',true,0,0,0,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '108 days' from u returning id)
insert into app.audit(action) select null from pr where false;

with u as (insert into app.users(phone,name,pass_hash,is_demo,referral_code) values ('demo23','Fix-It Samir',crypt(encode(gen_random_bytes(18),'hex'),gen_salt('bf',6)),true,upper(encode(gen_random_bytes(4),'hex'))) returning id),
pr as (insert into app.providers(user_id,kind,name,category_id,services,modes,city,area,bio,years,mode,capacity_limit,min_notice_days,status,verified_at,verification_fee_paid,rating_sum,rating_count,completed_orders,is_demo,phone,payout,created_at)
  select id,'homepro','Fix-It Samir','handyman','[]'::jsonb,'["buyer"]'::jsonb,'Alexandria','Sidi Gaber','Furniture assembly, hanging, small repairs.',12,'production',5,3,'verified',now() - interval '74 days',true,9,2,2,true,'01000000000','{"method":"wallet","number":"01000000000"}'::jsonb, now() - interval '112 days' from u returning id)
insert into app.audit(action) select null from pr where false;
