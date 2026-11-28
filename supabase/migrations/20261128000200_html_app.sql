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
