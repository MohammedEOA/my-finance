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

-- v0.7.3: purchase history, monthly debt plans, display names.
create table if not exists public.shop_history (
  id text primary key,
  space_id text not null references public.spaces on delete cascade,
  item_id text not null default '',
  name text not null default '',
  brand text not null default '',
  qty int not null default 1,
  unit text not null default '',
  price bigint,
  date text not null,
  bought_by text not null default '',
  created_at text not null,
  updated_at text not null,
  deleted int not null default 0,
  created_by uuid default auth.uid(),
  rev bigint not null default 0
);
drop trigger if exists bump_rev on public.shop_history;
create trigger bump_rev before insert or update on public.shop_history for each row execute function public.bump_rev();
create index if not exists shop_history_rev_idx on public.shop_history (rev);
alter table public.shop_history enable row level security;
drop policy if exists members_only on public.shop_history;
create policy members_only on public.shop_history for all to authenticated
  using (public.is_member(space_id)) with check (public.is_member(space_id));
grant select, insert, update on public.shop_history to authenticated;

alter table public.debts add column if not exists plan text;

-- The name family members see; the username used to sign in does not change.
alter table public.profiles add column if not exists display_name text not null default '';

create or replace function public.set_display_name(p_name text) returns void
language sql security definer set search_path = public as $$
  update profiles set display_name = left(trim(p_name), 40) where id = auth.uid();
$$;

-- Me and everyone who shares a space with me, with their display names.
create or replace function public.my_people() returns table (username text, display_name text)
language sql security definer stable set search_path = public as $$
  select distinct p.username, p.display_name from profiles p
  where p.id = auth.uid() or exists (
    select 1 from space_members a join space_members b on a.space_id = b.space_id
    where a.user_id = auth.uid() and b.user_id = p.id);
$$;
revoke all on function public.set_display_name(text), public.my_people() from public, anon;
grant execute on function public.set_display_name(text), public.my_people() to authenticated;

-- v0.7.4: any member can rename a family space.
create or replace function public.rename_space(p_id text, p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_member(p_id) then raise exception 'not a member'; end if;
  if length(trim(p_name)) = 0 then raise exception 'empty name'; end if;
  update spaces set name = left(trim(p_name), 40) where id = p_id and kind = 'family';
end $$;
revoke all on function public.rename_space(text, text) from public, anon;
grant execute on function public.rename_space(text, text) to authenticated;

-- v0.7.7: a bill paid by the expenses recorded in its category.
alter table public.recurring add column if not exists from_category int not null default 0;

-- v0.9.12: the month a transaction counts for in reports and the budget, when not its date's.
alter table public.transactions add column if not exists for_month text;
