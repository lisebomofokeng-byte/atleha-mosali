-- Atleha Mosali: paste this whole file into Supabase → SQL Editor → New query, then Run.
-- Run it once on a new project.

-- ===== 20261128000000_init.sql =====
-- Atleha Mosali: initial schema
-- Procurement-ready tender and RFQ management for South African women-owned businesses.
-- Every private table is protected by row-level security: a user can only see and change her own rows.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- profiles
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  phone text not null default '',
  business_name text not null default '',
  industry text not null default '',
  province text not null default 'Gauteng',
  town text not null default '',
  women_owned_pct int not null default 100 check (women_owned_pct between 0 and 100),
  years_trading int not null default 0 check (years_trading >= 0),
  staff int not null default 0 check (staff >= 0),
  sites int not null default 1 check (sites >= 0),
  vat_registered boolean not null default false,
  bbbee_status text not null default '',
  csd_number text not null default '',
  vat_number text not null default '',
  alerts jsonb not null default '{"tenders":true,"deadlines":true,"funding":true,"expiry":true,"frequency":"Daily at 07:00"}'::jsonb,
  followed_sources text[] not null default array['etenders','gpw','gauteng','eskom'],
  directory_listed boolean not null default false,
  onboarded boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- create a profile row automatically when someone signs up
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, phone)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'full_name', ''),
          coalesce(new.raw_user_meta_data->>'phone', ''));
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------- compliance documents
create table public.documents (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind text not null,               -- csd, tcs, cipc, bbbee, uif, coida, bank, rates, ins, refs, other
  name text not null,
  status text not null default 'missing' check (status in ('valid','missing')),
  issued_on date,
  expires_on date,
  file_path text,                   -- path in the private "documents" storage bucket
  notes text not null default '',
  created_at timestamptz not null default now(),
  unique (owner, kind)
);

-- ---------------------------------------------------------------- opportunities (tenders and RFQs)
create table public.opportunities (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind text not null check (kind in ('tender','rfq')),
  ref text not null default '',
  title text not null,
  buyer text not null default '',
  province text not null default '',
  industry text not null default '',
  source text not null default 'manual',
  source_url text,
  listing_id uuid,
  closes_at timestamptz,
  closing_confirmed boolean not null default false,
  briefing_at timestamptz,
  briefing_compulsory boolean not null default false,
  briefing_place text not null default '',
  clarification_by timestamptz,
  channel text not null default '',
  sites_needed int not null default 1,
  required_docs text[] not null default array['csd','tcs','bbbee'],
  stage text not null default 'analysing'
    check (stage in ('analysing','preparing','submitted','won','lost','withdrawn')),
  -- RFQ quote terms
  validity_days int not null default 30,
  delivery_terms text not null default '',
  markup_pct numeric not null default 25,
  forms_signed jsonb not null default '{"sbd1":false,"sbd4":false,"sbd61":false}'::jsonb,
  -- submission, always recorded by the user herself
  submitted_at timestamptz,
  submitted_total numeric,
  submission_ref text not null default '',
  receipt_path text,
  ai_analysis jsonb,
  source_text text,                 -- the RFQ or tender text the user pasted, used for AI analysis
  notes text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index opportunities_owner_idx on public.opportunities(owner, stage, closes_at);
create trigger opportunities_touch before update on public.opportunities
  for each row execute function public.touch_updated_at();

-- quotation lines for RFQs
create table public.rfq_items (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  opportunity_id uuid not null references public.opportunities(id) on delete cascade,
  position int not null default 0,
  description text not null,
  unit text not null default 'each',
  qty numeric not null default 1 check (qty >= 0),
  unit_cost numeric not null default 0 check (unit_cost >= 0),
  unit_price numeric not null default 0 check (unit_price >= 0)
);
create index rfq_items_opp_idx on public.rfq_items(opportunity_id, position);

-- requirements extracted from a tender, with citations
create table public.requirements (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  opportunity_id uuid not null references public.opportunities(id) on delete cascade,
  title text not null,
  citation text not null default '',
  meaning text not null default '',
  status text not null default 'action' check (status in ('confirmed','action','verify')),
  mandatory boolean not null default true,
  doc_kind text,                    -- links to documents.kind when a vault document satisfies it
  user_note text not null default '',
  created_at timestamptz not null default now()
);

-- checklist
create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  opportunity_id uuid not null references public.opportunities(id) on delete cascade,
  title text not null,
  assignee text not null default '',
  due_on date,
  done boolean not null default false,
  mandatory boolean not null default false,
  created_by text not null default 'user' check (created_by in ('user','assistant','system')),
  created_at timestamptz not null default now()
);

-- tender pricing worksheet
create table public.pricing (
  opportunity_id uuid primary key references public.opportunities(id) on delete cascade,
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  months int not null default 12 check (months between 1 and 120),
  overhead_pct numeric not null default 8,
  contingency_pct numeric not null default 5,
  profit_pct numeric not null default 12,
  vat boolean not null default true,
  own_cash numeric not null default 0,
  pay_days int not null default 30,
  lines jsonb not null default '[]'::jsonb,   -- [{category,label,qty,unit,per:"month"|"once"}]
  approved boolean not null default false,
  updated_at timestamptz not null default now()
);

-- in-app reminders
create table public.reminders (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  opportunity_id uuid references public.opportunities(id) on delete cascade,
  remind_at timestamptz not null,
  message text not null,
  created_by text not null default 'user',
  dismissed boolean not null default false
);

-- activity history
create table public.activity (
  id bigint generated always as identity primary key,
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  opportunity_id uuid references public.opportunities(id) on delete cascade,
  message text not null,
  created_at timestamptz not null default now()
);
create index activity_owner_idx on public.activity(owner, created_at desc);

-- AI assistant conversations
create table public.chat_messages (
  id bigint generated always as identity primary key,
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  opportunity_id uuid references public.opportunities(id) on delete cascade,
  role text not null check (role in ('user','assistant')),
  content text not null,
  meta jsonb not null default '{}'::jsonb,   -- actions proposed, changes made
  created_at timestamptz not null default now()
);
create index chat_owner_idx on public.chat_messages(owner, opportunity_id, created_at);

-- ---------------------------------------------------------------- shared, read-only data
-- tenders imported from official sources (written only by the server)
create table public.tender_listings (
  id uuid primary key default gen_random_uuid(),
  ocid text unique,
  ref text not null default '',
  title text not null,
  buyer text not null default '',
  province text not null default '',
  category text not null default '',
  closes_at timestamptz,
  briefing_at timestamptz,
  briefing_compulsory boolean not null default false,
  source text not null default 'etenders',
  url text,
  published_at timestamptz not null default now(),
  is_sample boolean not null default false
);
create index tender_listings_close_idx on public.tender_listings(closes_at);

create table public.saved_listings (
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  listing_id uuid not null references public.tender_listings(id) on delete cascade,
  primary key (owner, listing_id)
);

create table public.funding_options (
  id uuid primary key default gen_random_uuid(),
  name text not null, provider text not null, kind text not null check (kind in ('grant','working_capital','contract_finance')),
  amount text not null default '', eligibility text[] not null default '{}', documents text[] not null default '{}',
  why_fit text not null default '', to_confirm text[] not null default '{}', stages text[] not null default '{}',
  deadline date, last_checked date, url text, is_sample boolean not null default true
);
create table public.funding_tracking (
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  funding_id uuid not null references public.funding_options(id) on delete cascade,
  status text not null default 'saved' check (status in ('saved','preparing','applied','outcome')),
  outcome text not null default '',
  checklist jsonb not null default '{}'::jsonb,
  primary key (owner, funding_id)
);

-- ---------------------------------------------------------------- community, network, mentors
create table public.posts (
  id uuid primary key default gen_random_uuid(),
  author uuid references auth.users(id) on delete set null default auth.uid(),
  author_name text not null default '',
  topic text not null check (topic in ('First Bid','Pricing','Funding','Compliance','Workshops','Resources')),
  title text not null check (char_length(title) between 3 and 140),
  body text not null check (char_length(body) between 1 and 4000),
  is_sample boolean not null default false,
  created_at timestamptz not null default now()
);
create table public.replies (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  author uuid references auth.users(id) on delete set null default auth.uid(),
  author_name text not null default '',
  body text not null check (char_length(body) between 1 and 4000),
  created_at timestamptz not null default now()
);
create table public.bookmarks (
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  post_id uuid not null references public.posts(id) on delete cascade,
  primary key (owner, post_id)
);
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter uuid not null default auth.uid() references auth.users(id) on delete cascade,
  post_id uuid not null references public.posts(id) on delete cascade,
  reason text not null,
  created_at timestamptz not null default now(),
  unique (reporter, post_id)
);

create table public.directory (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid references public.profiles(id) on delete cascade,
  name text not null, sector text not null check (sector in ('Supplier','Subcontractor','Joint venture partner')),
  province text not null, services text[] not null default '{}', offers text not null default '', seeking text not null default '',
  women_owned_pct int not null default 100, is_sample boolean not null default false
);
create table public.connection_requests (
  id uuid primary key default gen_random_uuid(),
  sender uuid not null default auth.uid() references auth.users(id) on delete cascade,
  directory_id uuid not null references public.directory(id) on delete cascade,
  shared_fields text[] not null default '{}',
  message text not null default '',
  status text not null default 'sent',
  created_at timestamptz not null default now(),
  unique (sender, directory_id)
);

create table public.mentors (
  id uuid primary key default gen_random_uuid(),
  name text not null, specialties text[] not null default '{}', availability text not null default '',
  languages text not null default '', years int not null default 0, bio text not null default '', is_sample boolean not null default true
);
create table public.mentor_requests (
  id uuid primary key default gen_random_uuid(),
  requester uuid not null default auth.uid() references auth.users(id) on delete cascade,
  mentor_id uuid not null references public.mentors(id) on delete cascade,
  questions text[] not null default '{}',
  shared_details text[] not null default '{}',
  preferred_time text not null default '',
  status text not null default 'requested',
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- row-level security
alter table public.profiles enable row level security;
alter table public.documents enable row level security;
alter table public.opportunities enable row level security;
alter table public.rfq_items enable row level security;
alter table public.requirements enable row level security;
alter table public.tasks enable row level security;
alter table public.pricing enable row level security;
alter table public.reminders enable row level security;
alter table public.activity enable row level security;
alter table public.chat_messages enable row level security;
alter table public.tender_listings enable row level security;
alter table public.saved_listings enable row level security;
alter table public.funding_options enable row level security;
alter table public.funding_tracking enable row level security;
alter table public.posts enable row level security;
alter table public.replies enable row level security;
alter table public.bookmarks enable row level security;
alter table public.reports enable row level security;
alter table public.directory enable row level security;
alter table public.connection_requests enable row level security;
alter table public.mentors enable row level security;
alter table public.mentor_requests enable row level security;

create policy "own profile" on public.profiles for all to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- owner-only tables
do $$
declare t text;
begin
  foreach t in array array['documents','opportunities','rfq_items','requirements','tasks','pricing',
                           'reminders','activity','chat_messages','saved_listings','funding_tracking','bookmarks']
  loop
    execute format('create policy "owner only" on public.%I for all to authenticated using (owner = auth.uid()) with check (owner = auth.uid())', t);
  end loop;
end $$;

-- child rows must belong to an opportunity the user owns
create policy "item belongs to own opportunity" on public.rfq_items as restrictive for all to authenticated
  using (exists (select 1 from public.opportunities o where o.id = opportunity_id and o.owner = auth.uid()))
  with check (exists (select 1 from public.opportunities o where o.id = opportunity_id and o.owner = auth.uid()));
create policy "requirement belongs to own opportunity" on public.requirements as restrictive for all to authenticated
  using (exists (select 1 from public.opportunities o where o.id = opportunity_id and o.owner = auth.uid()))
  with check (exists (select 1 from public.opportunities o where o.id = opportunity_id and o.owner = auth.uid()));
create policy "task belongs to own opportunity" on public.tasks as restrictive for all to authenticated
  using (exists (select 1 from public.opportunities o where o.id = opportunity_id and o.owner = auth.uid()))
  with check (exists (select 1 from public.opportunities o where o.id = opportunity_id and o.owner = auth.uid()));

-- shared reference data: signed-in users can read; only the server (service role) writes
create policy "read listings" on public.tender_listings for select to authenticated using (true);
create policy "read funding" on public.funding_options for select to authenticated using (true);
create policy "read mentors" on public.mentors for select to authenticated using (true);
create policy "read directory" on public.directory for select to authenticated using (true);
create policy "list own business" on public.directory for insert to authenticated with check (profile_id = auth.uid() and is_sample = false);
create policy "update own listing" on public.directory for update to authenticated using (profile_id = auth.uid()) with check (profile_id = auth.uid());
create policy "remove own listing" on public.directory for delete to authenticated using (profile_id = auth.uid());

-- community: everyone signed in reads; you write and delete your own
create policy "read posts" on public.posts for select to authenticated using (true);
create policy "write own posts" on public.posts for insert to authenticated with check (author = auth.uid() and is_sample = false);
create policy "delete own posts" on public.posts for delete to authenticated using (author = auth.uid());
create policy "read replies" on public.replies for select to authenticated using (true);
create policy "write own replies" on public.replies for insert to authenticated with check (author = auth.uid());
create policy "delete own replies" on public.replies for delete to authenticated using (author = auth.uid());
create policy "file reports" on public.reports for insert to authenticated with check (reporter = auth.uid());
create policy "see own reports" on public.reports for select to authenticated using (reporter = auth.uid());

create policy "own connection requests" on public.connection_requests for all to authenticated
  using (sender = auth.uid()) with check (sender = auth.uid());
create policy "own mentor requests" on public.mentor_requests for all to authenticated
  using (requester = auth.uid()) with check (requester = auth.uid());

-- ---------------------------------------------------------------- private file storage
insert into storage.buckets (id, name, public) values ('documents', 'documents', false)
  on conflict (id) do nothing;

-- files live under <user id>/... and only that user can touch them
create policy "own files read" on storage.objects for select to authenticated
  using (bucket_id = 'documents' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own files write" on storage.objects for insert to authenticated
  with check (bucket_id = 'documents' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own files update" on storage.objects for update to authenticated
  using (bucket_id = 'documents' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "own files delete" on storage.objects for delete to authenticated
  using (bucket_id = 'documents' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------------------------------------------------------------- helper: start a user's compliance checklist
create or replace function public.ensure_document_rows()
returns void language sql security invoker set search_path = public as $$
  insert into public.documents (owner, kind, name)
  select auth.uid(), k.kind, k.name from (values
    ('csd','Central Supplier Database (CSD) report'),
    ('tcs','Tax compliance status PIN'),
    ('cipc','CIPC registration certificate'),
    ('bbbee','B-BBEE certificate or sworn affidavit'),
    ('uif','UIF registration'),
    ('coida','COIDA letter of good standing'),
    ('bank','Bank confirmation letter'),
    ('rates','Municipal rates statement or lease'),
    ('ins','Public liability insurance'),
    ('refs','Reference letters')
  ) as k(kind, name)
  on conflict (owner, kind) do nothing;
$$;
grant execute on function public.ensure_document_rows() to authenticated;

-- ---------------------------------------------------------------- drafts written by the user or the assistant
create table public.drafts (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
  opportunity_id uuid not null references public.opportunities(id) on delete cascade,
  kind text not null check (kind in ('cover','clarification','profile','method','quotation')),
  content text not null default '',
  updated_by text not null default 'user',
  updated_at timestamptz not null default now(),
  unique (opportunity_id, kind)
);
alter table public.drafts enable row level security;
create policy "owner only" on public.drafts for all to authenticated using (owner = auth.uid()) with check (owner = auth.uid());
create policy "draft belongs to own opportunity" on public.drafts as restrictive for all to authenticated
  using (exists (select 1 from public.opportunities o where o.id = opportunity_id and o.owner = auth.uid()))
  with check (exists (select 1 from public.opportunities o where o.id = opportunity_id and o.owner = auth.uid()));


-- ===== 20261128000200_html_app.sql =====
-- Atleha Mosali (HTML app): one encrypted-in-transit, RLS-protected workspace row per user,
-- plus an AI usage log the mosadi function uses for fair-use limits.

create table public.workspaces (
  user_id     uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  state       jsonb not null,
  app_version int  not null default 1,
  updated_at  timestamptz not null default now()
);
alter table public.workspaces enable row level security;
create policy "own workspace read"   on public.workspaces for select to authenticated using (user_id = auth.uid());
create policy "own workspace insert" on public.workspaces for insert to authenticated with check (user_id = auth.uid());
create policy "own workspace update" on public.workspaces for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own workspace delete" on public.workspaces for delete to authenticated using (user_id = auth.uid());
grant select, insert, update, delete on public.workspaces to authenticated;

create or replace function public.touch_updated_at() returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;
create trigger workspaces_touch before update on public.workspaces for each row execute function public.touch_updated_at();

-- Size guard: a workspace is app state, not a file store (files go to the private "documents" bucket).
alter table public.workspaces add constraint workspace_size check (pg_column_size(state) < 2000000);

create table public.ai_usage (
  id         bigserial primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  kind       text not null check (kind in ('mosadi','translate')),
  created_at timestamptz not null default now()
);
create index ai_usage_user_time on public.ai_usage(user_id, created_at desc);
alter table public.ai_usage enable row level security;
create policy "own usage read" on public.ai_usage for select to authenticated using (user_id = auth.uid());
-- inserts happen only through Edge Functions with the service role


-- ===== seed.sql (fictional sample tenders) =====
-- Shared sample data. Every row is fictional and flagged is_sample = true.
-- Real tender listings arrive through the tender-feed Edge Function.

insert into public.tender_listings (ref, title, buyer, province, category, closes_at, briefing_at, briefing_compulsory, source, url, is_sample) values
 ('TEM/118/2026','Cleaning services for four primary schools, Tembisa','Sample District Education Office (fictional)','Gauteng','Cleaning & hygiene', now()+interval '20 days', null, false,'gauteng','https://etenders.gauteng.gov.za/', true),
 ('PPE/31/2026','Supply and delivery of PPE and staff uniforms','Sample Provincial Health Depot (fictional)','Limpopo','Supply & delivery', now()+interval '6 days', null, false,'etenders','https://www.etenders.gov.za', true),
 ('CAT/07/2026','Catering for youth skills workshops, 6 months','Sample Skills Agency (fictional)','Gauteng','Catering', now()+interval '10 days', null, false,'gpw','https://www.gpwonline.co.za', true),
 ('GAR/15/2026','Garden and grounds maintenance, regional office, Pretoria','Sample Public Works Office (fictional)','Gauteng','Landscaping', now()+interval '24 days', now()+interval '11 days', true,'etenders','https://www.etenders.gov.za', true),
 ('KZN/22/2026','Office cleaning, regional office, Durban','Sample Coastal Water Board (fictional)','KwaZulu-Natal','Cleaning & hygiene', now()+interval '48 days', now()+interval '12 days', true,'etenders','https://www.etenders.gov.za', true);

insert into public.funding_options (name, provider, kind, amount, eligibility, documents, why_fit, to_confirm, stages, deadline, last_checked) values
 ('Contract finance for public tenders','Thrive Contract Finance (sample provider)','contract_finance','R50 000 to R2 million',
  array['Signed contract or purchase order from a public body','Trading for 12 months or more','Valid tax compliance status'],
  array['csd','tcs','cipc','bank','Award letter or signed contract'],
  'Pays wages and materials against a signed contract, which matches a gap caused by waiting for the first payment.',
  array['You can only apply once the contract is awarded','Fees, and whether repayment is taken from the buyer''s payments'],
  array['awarded','delivering'], null, current_date - 8),
 ('Working capital facility','Bokamoso Business Finance (sample provider)','working_capital','R100 000 to R1 million',
  array['Trading for 24 months or more','Annual turnover above R500 000'], array['cipc','tcs','bank','Annual financial statements'],
  'A revolving facility can cover several months of costs and can be arranged before the award.',
  array['Your turnover and trading history meet the minimum','Interest rate and security'], array['bidding','awarded','delivering'], null, current_date - 16),
 ('Women enterprise equipment grant','WomenRise Fund (sample provider)','grant','Up to R150 000',
  array['At least 51% women-owned','Annual turnover under R5 million'], array['cipc','bbbee','Business plan','Equipment quotes'],
  'Could pay for once-off equipment and PPE, which lowers your first-month cash need. Grants like this usually don''t pay wages.',
  array['Whether your equipment is an eligible cost','Turnaround time'], array['bidding','awarded','delivering'], current_date + 48, current_date - 10);

insert into public.mentors (name, specialties, availability, languages, years, bio) values
 ('Ayanda Mokoena', array['Procurement','Compliance'], 'This week', 'English, isiZulu', 14, 'Former municipal supply chain practitioner. Helps first-time bidders read tender documents and avoid disqualification.'),
 ('Priya Naidoo', array['Pricing','Finance'], 'Next week', 'English', 11, 'Accountant who works with service businesses on pricing, cash flow and funding applications.'),
 ('Lindiwe Sithole', array['Business growth','Procurement'], 'Evenings', 'English, isiXhosa', 9, 'Runs a facilities company that grew through public contracts and joint ventures.'),
 ('Karabo Molefe', array['Compliance'], 'This week', 'English, Sesotho, Setswana', 7, 'Labour and compliance adviser: COIDA, UIF and site health and safety plans.'),
 ('Elsa van Wyk', array['Finance','Business growth'], 'Next week', 'English, Afrikaans', 18, 'Former small-business banker. Helps owners prepare for working capital and contract finance.');

insert into public.directory (name, sector, province, services, offers, seeking, women_owned_pct, is_sample) values
 ('Lerato Hygiene Supplies','Supplier','Gauteng', array['Cleaning chemicals','Paper and soap','Bulk delivery'], 'Bulk cleaning chemicals and hygiene consumables with 30-day accounts.', 'Cleaning companies with public contracts that need monthly supply.', 100, true),
 ('Ndlovu Pest Solutions','Subcontractor','Gauteng', array['Pest control','Deep cleaning'], 'Registered pest control operators with quarterly site visits.', 'Subcontract work on clinic and school cleaning contracts.', 60, true),
 ('Zanele Uniforms & PPE','Supplier','Gauteng', array['Uniforms','PPE'], 'Branded uniforms and PPE packs with a 10-day turnaround.', 'Small contractors who need staff kits.', 100, true),
 ('Amahle Facilities','Joint venture partner','KwaZulu-Natal', array['Facilities management','Cleaning'], 'Facilities company with public sector experience.', 'Gauteng JV partners for multi-site cleaning tenders.', 51, true);

insert into public.posts (author, author_name, topic, title, body, is_sample) values
 (null,'Nomsa K. (sample)','First Bid','What does “compulsory briefing” mean if I can’t make it?','The briefing is on a weekday morning and I have a site to run. Can someone else go for my company?', true),
 (null,'Refilwe D. (sample)','Pricing','Do you put contingency in your price or keep it separate?','First municipal bid. I keep seeing 5 to 10% contingency. Is that normal for cleaning?', true),
 (null,'Busi N. (sample)','Funding','Waiting 60+ days for my first payment','Wages are due every month but my first payment took 70 days last time. How did you bridge it?', true),
 (null,'Atleha Mosali team (sample)','Workshops','Online workshop: filling in SBD 6.1','One hour, plain English, with time for questions.', true);
