-- MBWAY.PRO operational expansion: promotions, manual reservation review,
-- omnichannel conversations/tasks, and digital business services.
-- Review and test in a non-production Supabase project before applying.

create table if not exists public.pricing_campaigns (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  status text not null default 'DRAFT'
    check (status in ('DRAFT','SCHEDULED','ACTIVE','PAUSED','ENDED','ARCHIVED')),
  starts_at timestamptz,
  ends_at timestamptz,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at is null or starts_at is null or ends_at > starts_at)
);

create table if not exists public.pricing_campaign_items (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.pricing_campaigns(id) on delete cascade,
  tier_code text not null references public.tiers(code),
  base_price_eur numeric(14,2) not null check (base_price_eur >= 0),
  promotional_price_eur numeric(14,2) not null check (promotional_price_eur >= 0),
  discount_percent numeric(7,4) not null check (discount_percent >= 0 and discount_percent <= 100),
  created_at timestamptz not null default now(),
  unique(campaign_id,tier_code),
  check (promotional_price_eur <= base_price_eur)
);

alter table public.reservations
  add column if not exists base_price_eur numeric(14,2),
  add column if not exists discount_amount_eur numeric(14,2) not null default 0,
  add column if not exists promotional_price_eur numeric(14,2),
  add column if not exists pricing_campaign_id uuid references public.pricing_campaigns(id),
  add column if not exists payment_method text,
  add column if not exists manual_review_status text
    check (manual_review_status is null or manual_review_status in ('NOT_REQUIRED','AWAITING_PROOF','PROOF_RECEIVED','UNDER_REVIEW','CONFIRMED','REJECTED')),
  add column if not exists funds_confirmed_at timestamptz,
  add column if not exists funds_confirmed_by uuid references auth.users(id),
  add column if not exists funds_confirmation_note text;

update public.reservations
set base_price_eur = price_eur,
    promotional_price_eur = price_eur
where base_price_eur is null;

create table if not exists public.manual_payment_reviews (
  id uuid primary key default gen_random_uuid(),
  reservation_id uuid not null references public.reservations(id) on delete cascade,
  method text not null check (method in ('CRYPTO','IBAN')),
  expected_amount numeric(18,6),
  expected_currency char(3),
  received_amount numeric(18,6),
  received_currency char(3),
  payer_reference text,
  proof_storage_path text,
  status text not null default 'AWAITING_PROOF'
    check (status in ('AWAITING_PROOF','PROOF_RECEIVED','UNDER_REVIEW','CONFIRMED','REJECTED','CANCELLED')),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  funds_confirmed boolean not null default false,
  funds_confirmed_at timestamptz,
  funds_confirmed_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists manual_payment_reviews_queue_idx
  on public.manual_payment_reviews(status,created_at);

create table if not exists public.customer_conversations (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid references public.merchants(id) on delete set null,
  customer_email text,
  channel text not null check (channel in ('WEBCHAT','TELEGRAM','WHATSAPP')),
  external_conversation_id text,
  identity_verified boolean not null default false,
  status text not null default 'OPEN'
    check (status in ('OPEN','WAITING_CUSTOMER','WAITING_TEAM','RESOLVED','CLOSED')),
  assigned_agent text,
  assigned_human uuid references auth.users(id),
  consent_metadata jsonb not null default '{}'::jsonb,
  last_message_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists customer_conversations_merchant_idx
  on public.customer_conversations(merchant_id,last_message_at desc);

create table if not exists public.customer_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.customer_conversations(id) on delete cascade,
  direction text not null check (direction in ('INBOUND','OUTBOUND','INTERNAL')),
  sender_type text not null check (sender_type in ('CUSTOMER','AGENT','HUMAN','SYSTEM')),
  sender_id text,
  body text,
  attachment_storage_path text,
  external_message_id text,
  delivery_status text not null default 'RECORDED',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique(conversation_id,external_message_id)
);

create table if not exists public.operations_tasks (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid references public.merchants(id) on delete set null,
  conversation_id uuid references public.customer_conversations(id) on delete set null,
  task_type text not null,
  title text not null,
  description text,
  assigned_agent text,
  assigned_human uuid references auth.users(id),
  priority text not null default 'NORMAL' check (priority in ('LOW','NORMAL','HIGH','URGENT')),
  status text not null default 'OPEN'
    check (status in ('OPEN','IN_PROGRESS','WAITING_APPROVAL','WAITING_CUSTOMER','COMPLETED','CANCELLED')),
  requires_human_approval boolean not null default false,
  approval_status text not null default 'NOT_REQUIRED'
    check (approval_status in ('NOT_REQUIRED','PENDING','APPROVED','REJECTED')),
  due_at timestamptz,
  completed_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists operations_tasks_queue_idx
  on public.operations_tasks(status,priority,due_at);

create table if not exists public.digital_services (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  description text not null,
  category text not null,
  price_model text not null check (price_model in ('FIXED','STARTING_AT','QUOTE_ONLY','RECURRING')),
  price_amount numeric(14,2),
  currency char(3) not null default 'EUR',
  is_available boolean not null default false,
  requires_human_approval boolean not null default true,
  fulfilment_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.digital_service_orders (
  id uuid primary key default gen_random_uuid(),
  merchant_id uuid not null references public.merchants(id),
  service_id uuid not null references public.digital_services(id),
  status text not null default 'REQUESTED'
    check (status in ('DRAFT','REQUESTED','NEEDS_INFORMATION','QUOTED','AWAITING_PAYMENT','APPROVED','IN_PROGRESS','CUSTOMER_REVIEW','COMPLETED','CANCELLED','REJECTED','REFUNDED','DISPUTED')),
  scope_brief jsonb not null default '{}'::jsonb,
  quote_amount numeric(14,2),
  quote_currency char(3) not null default 'EUR',
  quote_version integer not null default 1,
  assigned_agent text,
  assigned_human uuid references auth.users(id),
  approved_by uuid references auth.users(id),
  approved_at timestamptz,
  payment_reference text,
  deliverables jsonb not null default '[]'::jsonb,
  due_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists digital_service_orders_merchant_idx
  on public.digital_service_orders(merchant_id,created_at desc);

-- All new tables are private by default; all access goes through trusted server APIs
-- until explicit, narrowly scoped merchant RLS policies are added and tested.
alter table public.pricing_campaigns enable row level security;
alter table public.pricing_campaign_items enable row level security;
alter table public.manual_payment_reviews enable row level security;
alter table public.customer_conversations enable row level security;
alter table public.customer_messages enable row level security;
alter table public.operations_tasks enable row level security;
alter table public.digital_services enable row level security;
alter table public.digital_service_orders enable row level security;


-- Initial launch promotion. Campaign dates are open-ended until an admin schedules an end date.
insert into public.pricing_campaigns (code,name,status,starts_at)
values ('LAUNCH-PROMO-001','MBWAY.PRO Launch Promotion','ACTIVE',now())
on conflict (code) do nothing;

insert into public.pricing_campaign_items
  (campaign_id,tier_code,base_price_eur,promotional_price_eur,discount_percent)
select c.id, v.tier_code, v.base_price, v.promo_price, v.discount_percent
from public.pricing_campaigns c
cross join (values
  ('D0_UNLIMITED',500.00,400.00,20.0000),
  ('D0_LIMITED',200.00,180.00,10.0000),
  ('D3_UNLIMITED',60.00,60.00,0.0000)
) as v(tier_code,base_price,promo_price,discount_percent)
where c.code='LAUNCH-PROMO-001'
on conflict (campaign_id,tier_code) do nothing;
