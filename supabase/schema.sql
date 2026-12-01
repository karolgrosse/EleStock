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
-- it to decide which change wins a conflict (last write wins).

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

-- The sync pulls rows changed since its last run.
create index if not exists items_updated_at_idx        on public.items (updated_at);
create index if not exists transactions_updated_at_idx on public.transactions (updated_at);
create index if not exists orders_updated_at_idx       on public.orders (updated_at);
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

drop policy if exists "members edit their own row" on public.members;
create policy "members edit their own row" on public.members
  for all to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
