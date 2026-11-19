-- v0.9.6: instant family notices (requests and apologies), like a chat app.
-- Run AFTER the "notify" Edge Function is deployed. Safe to run again.

create extension if not exists pg_net with schema extensions;

-- Where to reach each phone (a phone signed in to another account moves over).
create table if not exists public.push_tokens (
  token text primary key,
  user_id uuid not null references auth.users on delete cascade,
  updated_at timestamptz not null default now()
);
alter table public.push_tokens enable row level security;

-- Notices already sent, so nothing goes out twice.
create table if not exists public.push_sent (
  key text primary key,
  space_id text not null default '',
  who text not null default '',
  kind text not null default '',
  name text not null default '',
  at timestamptz not null default now()
);
alter table public.push_sent enable row level security;
-- No policies: only the functions below and the server reach these two tables.

create or replace function public.save_push_token(p_token text) returns void
language sql security definer set search_path = public as $$
  insert into push_tokens (token, user_id, updated_at) values (p_token, auth.uid(), now())
  on conflict (token) do update set user_id = auth.uid(), updated_at = now();
$$;

create or replace function public.drop_push_token(p_token text) returns void
language sql security definer set search_path = public as $$
  delete from push_tokens where token = p_token and user_id = auth.uid();
$$;

revoke all on function public.save_push_token(text), public.drop_push_token(text) from public, anon;
grant execute on function public.save_push_token(text), public.drop_push_token(text) to authenticated;

-- A product put on a family list by someone, or taken off with an apology:
-- ask the "notify" function to tell the right people.
create or replace function public.push_shop_change() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if position('~' in new.id) > 0 or new.deleted <> 0 or new.requested_by = '' then return new; end if;
  if tg_op = 'UPDATE' and old.needed = new.needed and old.requested_by = new.requested_by then return new; end if;
  if (new.needed = 1 and new.requested_by not like '!cancel|%')
     or (new.needed = 0 and new.requested_by like '!cancel|%') then
    perform net.http_post(
      url := 'https://zoabfatbxxvvsgexhxvi.supabase.co/functions/v1/notify',
      body := jsonb_build_object('id', new.id),
      headers := '{"Content-Type": "application/json"}'::jsonb
    );
  end if;
  return new;
end $$;

drop trigger if exists push_shop_change on public.shop_items;
create trigger push_shop_change after insert or update on public.shop_items
  for each row execute function public.push_shop_change();
