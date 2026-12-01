-- v0.9.39: the phone's own data (settings, trips) kept in the cloud too.
-- One row per setting and one for the trips, in the owner's personal space
-- only: no family member can read them. Bank statements never come here.
create table if not exists public.device_kv (
  id text primary key,
  space_id text not null references public.spaces on delete cascade,
  value text,
  created_at text not null,
  updated_at text not null,
  deleted int not null default 0,
  created_by uuid default auth.uid(),
  rev bigint not null default 0
);
drop trigger if exists bump_rev on public.device_kv;
create trigger bump_rev before insert or update on public.device_kv for each row execute function public.bump_rev();
create index if not exists device_kv_rev_idx on public.device_kv (rev);
alter table public.device_kv enable row level security;
drop policy if exists owner_only on public.device_kv;
create policy owner_only on public.device_kv for all to authenticated
  using (space_id = 'p-' || auth.uid()::text and public.is_member(space_id))
  with check (space_id = 'p-' || auth.uid()::text and public.is_member(space_id));
grant select, insert, update on public.device_kv to authenticated;
