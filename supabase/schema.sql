-- My Finance: cloud schema for sync + personal/family spaces.
-- Paste this whole file into Supabase > SQL Editor > New query, then press Run.
-- It is safe to run again (idempotent).

create sequence if not exists public.sync_rev;

-- ---------- people and spaces ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  username text unique not null,
  created_at timestamptz not null default now()
);

create table if not exists public.spaces (
  id text primary key,
  name text not null,
  kind text not null check (kind in ('personal', 'family')),
  owner uuid not null references auth.users on delete cascade,
  invite_code text unique,
  created_at timestamptz not null default now()
);

create table if not exists public.space_members (
  space_id text not null references public.spaces on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (space_id, user_id)
);

create or replace function public.is_member(s text) returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from space_members where space_id = s and user_id = auth.uid());
$$;

-- ---------- synced data (mirrors the phone's tables) ----------
create table if not exists public.accounts (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  name text not null, type text not null, opening_balance bigint not null default 0,
  color bigint not null, archived int not null default 0,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.categories (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  name text not null, kind text not null, icon text not null, color bigint not null,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.transactions (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  kind text not null, amount bigint not null, account_id text not null, to_account_id text,
  category_id text, date text not null, note text not null default '', debt_id text,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.debts (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  direction text not null, person text not null, amount bigint not null, mode text not null,
  start_date text not null, due_date text, note text not null default '',
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.installments (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  debt_id text not null, seq int not null, due_date text not null, amount bigint not null,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);

-- Every write gets a new server revision; phones pull "everything after rev N".
create or replace function public.bump_rev() returns trigger language plpgsql as $$
begin
  new.rev := nextval('public.sync_rev');
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['accounts', 'categories', 'transactions', 'debts', 'installments'] loop
    execute format('drop trigger if exists bump_rev on public.%I', t);
    execute format('create trigger bump_rev before insert or update on public.%I for each row execute function public.bump_rev()', t);
    execute format('create index if not exists %I on public.%I (rev)', t || '_rev_idx', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists members_only on public.%I', t);
    -- Only members of a space can read or write its rows. A personal space has one member.
    execute format('create policy members_only on public.%I for all to authenticated using (public.is_member(space_id)) with check (public.is_member(space_id))', t);
  end loop;
end $$;

alter table public.profiles enable row level security;
alter table public.spaces enable row level security;
alter table public.space_members enable row level security;

drop policy if exists see_own_spaces on public.spaces;
create policy see_own_spaces on public.spaces for select to authenticated using (public.is_member(id));

drop policy if exists see_space_members on public.space_members;
create policy see_space_members on public.space_members for select to authenticated using (public.is_member(space_id));

drop policy if exists see_people_i_share_with on public.profiles;
create policy see_people_i_share_with on public.profiles for select to authenticated using (
  id = auth.uid() or exists (
    select 1 from public.space_members a join public.space_members b on a.space_id = b.space_id
    where a.user_id = auth.uid() and b.user_id = profiles.id));

-- ---------- actions the app calls ----------

-- Creates the profile and the private personal space once; returns the personal space id.
create or replace function public.setup_account(p_username text) returns text
language plpgsql security definer set search_path = public as $$
declare sid text := 'p-' || auth.uid()::text;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into profiles (id, username) values (auth.uid(), lower(p_username)) on conflict (id) do nothing;
  insert into spaces (id, name, kind, owner) values (sid, 'شخصي', 'personal', auth.uid()) on conflict (id) do nothing;
  insert into space_members (space_id, user_id) values (sid, auth.uid()) on conflict do nothing;
  return sid;
end $$;

create or replace function public.create_family_space(p_id text, p_name text) returns text
language plpgsql security definer set search_path = public as $$
declare code text;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if p_id not like 'f-%' then raise exception 'bad space id'; end if;
  loop
    code := upper(substr(md5(random()::text), 1, 6));
    exit when not exists (select 1 from spaces where invite_code = code);
  end loop;
  insert into spaces (id, name, kind, owner, invite_code) values (p_id, p_name, 'family', auth.uid(), code);
  insert into space_members (space_id, user_id) values (p_id, auth.uid());
  return code;
end $$;

create or replace function public.join_space(p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare sid text;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select id into sid from spaces where invite_code = upper(trim(p_code)) and kind = 'family';
  if sid is null then raise exception 'invalid code'; end if;
  insert into space_members (space_id, user_id) values (sid, auth.uid()) on conflict do nothing;
  return sid;
end $$;

create or replace function public.leave_space(p_id text) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from space_members where space_id = p_id and user_id = auth.uid()
    and exists (select 1 from spaces where id = p_id and kind = 'family');
end $$;

-- Spaces I belong to, with their members' usernames.
create or replace function public.my_spaces() returns table (id text, name text, kind text, invite_code text, members text[])
language sql security definer stable set search_path = public as $$
  select s.id, s.name, s.kind, s.invite_code,
         array(select p.username from space_members m join profiles p on p.id = m.user_id
               where m.space_id = s.id order by m.joined_at)
  from spaces s join space_members me on me.space_id = s.id and me.user_id = auth.uid()
  order by s.kind desc, s.created_at;
$$;

-- Used by the keep-alive job so the free project is never paused for inactivity.
create or replace function public.ping() returns text language sql stable as $$ select 'ok'::text $$;

revoke all on function public.setup_account(text), public.create_family_space(text, text),
  public.join_space(text), public.leave_space(text), public.my_spaces() from public, anon;
grant execute on function public.setup_account(text), public.create_family_space(text, text),
  public.join_space(text), public.leave_space(text), public.my_spaces() to authenticated;
grant execute on function public.ping() to anon, authenticated;

-- Explicit table access for signed-in users (row-level security above still
-- limits every row to members of its space). Needed when the project was
-- created with "Automatically expose new tables" turned off.
grant usage on schema public to anon, authenticated;
grant select, insert, update on public.accounts, public.categories, public.transactions,
  public.debts, public.installments to authenticated;
grant select on public.profiles, public.spaces, public.space_members to authenticated;
grant usage on sequence public.sync_rev to authenticated;

-- ---------- password reset by the project owner ----------
-- Run from Supabase > SQL Editor only (not callable from the app):
--   select admin_reset_password('username', 'new-password');
create or replace function public.admin_reset_password(p_username text, p_password text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare uid uuid;
begin
  if length(p_password) < 6 then raise exception 'password must be at least 6 characters'; end if;
  select id into uid from profiles where username = lower(trim(p_username));
  if uid is null then raise exception 'no such user: %', p_username; end if;
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')), updated_at = now() where id = uid;
  return 'password changed for ' || lower(trim(p_username));
end $$;
revoke all on function public.admin_reset_password(text, text) from public, anon, authenticated;

-- ================= update 2 (also shipped as update-2-extras.sql) =================
-- Update 2: budgets, recurring transactions, savings goals, receipt photos,
-- and sign-in / password recovery by email. Safe to run more than once.

-- ---------- new synced tables ----------
create table if not exists public.budgets (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  category_id text not null, amount bigint not null,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.recurring (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  kind text not null, amount bigint not null, account_id text not null, to_account_id text,
  category_id text, note text not null default '', frequency text not null,
  start_date text not null, next_date text not null, active int not null default 1,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
create table if not exists public.goals (
  id text primary key, space_id text not null references public.spaces on delete cascade,
  name text not null, target bigint not null, saved bigint not null default 0, target_date text,
  account_id text, icon text not null, color bigint not null,
  created_at text not null, updated_at text not null, deleted int not null default 0,
  created_by uuid default auth.uid(), rev bigint not null default 0
);
alter table public.transactions add column if not exists receipt text;
alter table public.recurring add column if not exists confirm int not null default 0;
alter table public.recurring add column if not exists snooze_date text;
alter table public.recurring add column if not exists partial bigint not null default 0;
alter table public.recurring add column if not exists arrears bigint not null default 0;

do $$
declare t text;
begin
  foreach t in array array['budgets', 'recurring', 'goals'] loop
    execute format('drop trigger if exists bump_rev on public.%I', t);
    execute format('create trigger bump_rev before insert or update on public.%I for each row execute function public.bump_rev()', t);
    execute format('create index if not exists %I on public.%I (rev)', t || '_rev_idx', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists members_only on public.%I', t);
    execute format('create policy members_only on public.%I for all to authenticated using (public.is_member(space_id)) with check (public.is_member(space_id))', t);
  end loop;
end $$;

grant select, insert, update on public.budgets, public.recurring, public.goals to authenticated;

-- ---------- sign in with a username, recover by email ----------
-- The email behind a username (so people can log in with either).
create or replace function public.login_email(p_username text) returns text
language sql security definer stable set search_path = public, auth as $$
  select u.email::text from public.profiles p join auth.users u on u.id = p.id
  where p.username = lower(trim(p_username));
$$;

create or replace function public.username_taken(p_username text) returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from public.profiles where username = lower(trim(p_username)));
$$;

revoke all on function public.login_email(text), public.username_taken(text) from public;
grant execute on function public.login_email(text), public.username_taken(text) to anon, authenticated;

-- ---------- receipt photos (private storage, members of the space only) ----------
-- Files are stored as receipts/<space_id>/<file name>.
insert into storage.buckets (id, name, public) values ('receipts', 'receipts', false)
on conflict (id) do nothing;

drop policy if exists receipts_select on storage.objects;
drop policy if exists receipts_insert on storage.objects;
drop policy if exists receipts_update on storage.objects;
drop policy if exists receipts_delete on storage.objects;
create policy receipts_select on storage.objects for select to authenticated
  using (bucket_id = 'receipts' and public.is_member((storage.foldername(name))[1]));
create policy receipts_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'receipts' and public.is_member((storage.foldername(name))[1]));
create policy receipts_update on storage.objects for update to authenticated
  using (bucket_id = 'receipts' and public.is_member((storage.foldername(name))[1]));
create policy receipts_delete on storage.objects for delete to authenticated
  using (bucket_id = 'receipts' and public.is_member((storage.foldername(name))[1]));

-- ---------- purchases (update 4) ----------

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
-- Money kept for someone (أمانة): 'trust'.
alter table public.debts add column if not exists kind text;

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
