-- EleStock: Supabase schema.
--
-- Run once in the Supabase dashboard (SQL Editor → New query → paste → Run).
-- It is safe to run again: every statement checks whether its object exists.
--
-- Column names match the models' toJson (lib/domain/models/). The app's local
-- drift database is the source of truth; these tables are what it syncs to.
--
-- Ids are text, not uuid: new records get a UUID on the device, but the seed
-- data uses readable ids such as 'dt-crimp-16'.
--
-- updated_at is set by the app, not by the server, because the sync compares
-- it to decide which change wins a conflict (last write wins). synced_at (at
-- the end of this file) is set by the server and is what the sync pulls by.

-- ------------------------------------------------------------------ tables

create table if not exists public.items (
  id                  text primary key,
  name                text        not null,
  category            text        not null check (category in
                        ('connectors', 'electronics', 'fasteners',
                         'sensors', 'tools', 'consumables')),
  location            text        not null,
  quantity            integer     not null,
  unit                text        not null,
  low_stock_threshold integer     not null check (low_stock_threshold >= 0),
  part_number         text,
  notes               text,
  updated_at          timestamptz not null default now()
);

-- Stock follows from the history (lib/domain/stock.dart):
--   stock = opening_stock + sum of the item's transactions
-- opening_stock is the same on every phone, so a phone that first sees an
-- item computes its stock from opening_stock and the transactions it pulls.
-- quantity is the stock the last phone to save the item saw; it can be out
-- of date and the app does not read it back.
alter table public.items
  add column if not exists opening_stock integer not null default 0;

create table if not exists public.transactions (
  id          text primary key,
  item_id     text        not null references public.items (id) on delete cascade,
  member_name text        not null,
  type        text        not null check (type in
                ('take', 'putBack', 'restock', 'adjust')),
  quantity    integer     not null,
  created_at  timestamptz not null,
  note        text,
  updated_at  timestamptz not null default now()
);

create table if not exists public.orders (
  id          text primary key,
  item_id     text        not null references public.items (id) on delete cascade,
  quantity    integer     not null check (quantity > 0),
  member_name text        not null,
  ordered_at  timestamptz not null,
  status      text        not null default 'ordered'
                check (status in ('ordered', 'received')),
  updated_at  timestamptz not null default now()
);

-- One row per signed-in user, for the name shown in the history.
create table if not exists public.members (
  id           uuid primary key references auth.users (id) on delete cascade,
  email        text not null,
  display_name text not null
);

create index if not exists transactions_item_id_idx    on public.transactions (item_id);
create index if not exists orders_item_id_idx          on public.orders (item_id);

-- ------------------------------------------------------ row level security
--
-- The publishable (anon) key is in every copy of the app, so RLS is what
-- protects the data. The whole team shares one inventory: any signed-in
-- member may read and change it. Signed-out requests see nothing.

alter table public.items        enable row level security;
alter table public.transactions enable row level security;
alter table public.orders       enable row level security;
alter table public.members      enable row level security;

drop policy if exists "signed-in members manage items" on public.items;
create policy "signed-in members manage items" on public.items
  for all to authenticated using (true) with check (true);

drop policy if exists "signed-in members manage transactions" on public.transactions;
create policy "signed-in members manage transactions" on public.transactions
  for all to authenticated using (true) with check (true);

drop policy if exists "signed-in members manage orders" on public.orders;
create policy "signed-in members manage orders" on public.orders
  for all to authenticated using (true) with check (true);

drop policy if exists "signed-in members read members" on public.members;
create policy "signed-in members read members" on public.members
  for select to authenticated using (true);

-- Writing is limited to your own row. Reading is covered by the policy
-- above, so these cover insert, update and delete only: one policy per
-- action keeps each query to a single check.
drop policy if exists "members edit their own row" on public.members;
drop policy if exists "members add their own row" on public.members;
create policy "members add their own row" on public.members
  for insert to authenticated with check ((select auth.uid()) = id);

drop policy if exists "members update their own row" on public.members;
create policy "members update their own row" on public.members
  for update to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

drop policy if exists "members delete their own row" on public.members;
create policy "members delete their own row" on public.members
  for delete to authenticated using ((select auth.uid()) = id);

-- ------------------------------------------------------------- pull cursor
--
-- synced_at is set by the server whenever a row is written. The sync pulls
-- "rows with synced_at after the last one I saw", so it uses the server's
-- clock only. updated_at cannot be used for that: a phone that was offline
-- for a day pushes rows with an old updated_at, and every other phone would
-- skip them.

-- search_path is fixed so the function cannot be tricked into calling a
-- look-alike now() from another schema (Supabase security advisor 0011).
create or replace function public.set_synced_at() returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.synced_at := now();
  return new;
end;
$$;

do $$
declare
  t text;
begin
  foreach t in array array['items', 'transactions', 'orders'] loop
    execute format(
      'alter table public.%I add column if not exists synced_at timestamptz not null default now()', t);
    execute format(
      'create index if not exists %I on public.%I (synced_at)', t || '_synced_at_idx', t);
    execute format(
      'drop trigger if exists set_synced_at on public.%I', t);
    execute format(
      'create trigger set_synced_at before insert or update on public.%I '
      'for each row execute function public.set_synced_at()', t);
  end loop;
end;
$$;
