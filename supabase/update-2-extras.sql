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
