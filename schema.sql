-- Plumb database setup.
-- Paste this whole file into Supabase: SQL Editor > New query > Run.
-- Safe to run once on a new project.

-- ============ books: one row per user, the whole ledger as JSON ============
create table if not exists public.books (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  data       jsonb  not null,
  updated_at bigint not null default 0,          -- app's own "last edited" timestamp (ms)
  saved_at   timestamptz not null default now()
);
alter table public.books enable row level security;

drop policy if exists "books: owner reads"   on public.books;
drop policy if exists "books: owner inserts" on public.books;
drop policy if exists "books: owner updates" on public.books;
drop policy if exists "books: owner deletes" on public.books;
create policy "books: owner reads"   on public.books for select using (auth.uid() = user_id);
create policy "books: owner inserts" on public.books for insert with check (auth.uid() = user_id);
create policy "books: owner updates" on public.books for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "books: owner deletes" on public.books for delete using (auth.uid() = user_id);

-- ============ shares: a read-only copy the owner can send to their accountant ============
create table if not exists public.shares (
  id         uuid primary key default gen_random_uuid(),
  owner_id   uuid not null unique references auth.users (id) on delete cascade,
  token      text not null unique default replace(gen_random_uuid()::text, '-', ''),
  data       jsonb  not null,
  updated_at bigint not null default 0,
  created_at timestamptz not null default now()
);
alter table public.shares enable row level security;

drop policy if exists "shares: owner all" on public.shares;
create policy "shares: owner all" on public.shares for all
  using (auth.uid() = owner_id) with check (auth.uid() = owner_id);
-- Reviewers never read this table directly; they go through get_shared() below,
-- which requires the secret token from the share link.

-- ============ notes: reviewer comments on shared books ============
create table if not exists public.notes (
  id          uuid primary key default gen_random_uuid(),
  owner_id    uuid not null references auth.users (id) on delete cascade,
  author_id   uuid references auth.users (id) on delete set null,
  author_name text not null default '',
  text        text not null check (char_length(text) between 1 and 1000),
  area        text not null default '',
  resolved    boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists notes_owner_idx on public.notes (owner_id, created_at desc);
alter table public.notes enable row level security;

drop policy if exists "notes: owner reads"   on public.notes;
drop policy if exists "notes: owner updates" on public.notes;
drop policy if exists "notes: owner deletes" on public.notes;
drop policy if exists "notes: owner inserts" on public.notes;
create policy "notes: owner reads"   on public.notes for select using (auth.uid() = owner_id);
create policy "notes: owner updates" on public.notes for update using (auth.uid() = owner_id) with check (auth.uid() = owner_id);
create policy "notes: owner deletes" on public.notes for delete using (auth.uid() = owner_id);
create policy "notes: owner inserts" on public.notes for insert
  with check (auth.uid() = owner_id and author_id = auth.uid());

-- Reviewer: open shared books by token (must be signed in).
create or replace function public.get_shared(p_token text)
returns json
language plpgsql
security definer
set search_path = public
as $$
declare s public.shares;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select * into s from public.shares where token = p_token;
  if not found then return null; end if;
  return json_build_object(
    'data', s.data,
    'updated_at', s.updated_at,
    'is_owner', s.owner_id = auth.uid(),
    'notes', coalesce((
      select json_agg(json_build_object(
        'id', n.id, 'text', n.text, 'area', n.area, 'resolved', n.resolved,
        'author_name', n.author_name, 'mine', n.author_id = auth.uid(),
        'ts', (extract(epoch from n.created_at) * 1000)::bigint
      ) order by n.created_at desc)
      from public.notes n where n.owner_id = s.owner_id
    ), '[]'::json)
  );
end $$;

-- Reviewer: leave a note on shared books.
create or replace function public.add_note(p_token text, p_text text, p_area text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare s public.shares; who text;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select * into s from public.shares where token = p_token;
  if not found then raise exception 'share not found'; end if;
  select coalesce(email, '') into who from auth.users where id = auth.uid();
  insert into public.notes (owner_id, author_id, author_name, text, area)
  values (s.owner_id, auth.uid(), who, left(trim(p_text), 1000), left(coalesce(p_area, ''), 40));
end $$;

revoke all on function public.get_shared(text) from public, anon;
revoke all on function public.add_note(text, text, text) from public, anon;
grant execute on function public.get_shared(text) to authenticated;
grant execute on function public.add_note(text, text, text) to authenticated;

-- ============ AI usage: daily per-user limit, only the server can touch it ============
create table if not exists public.ai_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  day     date not null,
  calls   int  not null default 0,
  primary key (user_id, day)
);
alter table public.ai_usage enable row level security;
-- No policies on purpose: browsers cannot read or write this table.

create or replace function public.take_ai_credit(p_user uuid, p_limit int)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare n int;
begin
  insert into public.ai_usage (user_id, day, calls) values (p_user, current_date, 1)
  on conflict (user_id, day) do update set calls = public.ai_usage.calls + 1
  returning calls into n;
  return n <= p_limit;
end $$;

revoke all on function public.take_ai_credit(uuid, int) from public, anon, authenticated;
grant execute on function public.take_ai_credit(uuid, int) to service_role;
