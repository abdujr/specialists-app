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
