-- Update 4: purchases (shopping list, brands, wishlist, car maintenance).
-- Safe to run more than once.

create table if not exists public.shop_items (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  name text not null, section text not null default '', subsection text not null default '',
  needed int not null default 0, in_cart int not null default 0,
  qty text not null default '', note text not null default '',
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.shop_brands (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  item_id text not null, brand text not null default '', size text not null default '',
  store text not null default '', price bigint, prev_price bigint, price_date text,
  rating int not null default 0, comment text not null default '', barcode text not null default '',
  preferred int not null default 0,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.wishlist (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  category text not null default '', name text not null, detail text not null default '',
  price bigint, bought int not null default 0, bought_date text,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.car_parts (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  name text not null, interval_km int, interval_months int, price bigint, note text not null default '',
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.car_logs (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  kind text not null, part_id text, title text not null default '', km int, date text not null,
  cost bigint, note text not null default '', txn_id text,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);

do $$
declare t text;
begin
  foreach t in array array['shop_items', 'shop_brands', 'wishlist', 'car_parts', 'car_logs'] loop
    execute format('drop trigger if exists bump_rev on public.%I', t);
    execute format('create trigger bump_rev before insert or update on public.%I for each row execute function public.bump_rev()', t);
    execute format('create index if not exists %I on public.%I (rev)', t || '_rev_idx', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists members_only on public.%I', t);
    execute format('create policy members_only on public.%I for all to authenticated using (public.is_member(space_id)) with check (public.is_member(space_id))', t);
  end loop;
end $$;

grant select, insert, update on public.shop_items, public.shop_brands, public.wishlist,
  public.car_parts, public.car_logs to authenticated;

-- Custom order of shopping sections and products (v0.6.1).
alter table public.shop_items add column if not exists pos int not null default 0;
alter table public.shop_items add column if not exists section_pos int not null default 0;

-- Who asked for an item (shared family lists, v0.7.0).
alter table public.shop_items add column if not exists requested_by text not null default '';
alter table public.wishlist add column if not exists requested_by text not null default '';

-- Recurring with a set number of times (date of the last one, v0.7.0).
alter table public.recurring add column if not exists end_date text;

-- Weekly pay day for a running debt (v0.7.1).
alter table public.debts add column if not exists pay_weekday int;

-- Custom order of wishlist categories and items (v0.7.1).
alter table public.wishlist add column if not exists pos int not null default 0;
alter table public.wishlist add column if not exists cat_pos int not null default 0;
alter table public.car_parts add column if not exists pos int not null default 0;

-- Subsection order, usual/this-time quantity and the brand picked (v0.7.2); category order.
alter table public.shop_items add column if not exists sub_pos int not null default 0;
alter table public.shop_items add column if not exists std_qty int not null default 1;
alter table public.shop_items add column if not exists need_qty int not null default 0;
alter table public.shop_items add column if not exists brand_id text;
alter table public.categories add column if not exists pos int not null default 0;
