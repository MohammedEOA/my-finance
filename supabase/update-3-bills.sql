-- Update 3: partial payments and arrears for recurring bills. Safe to run more than once.
alter table public.recurring add column if not exists partial bigint not null default 0;
alter table public.recurring add column if not exists arrears bigint not null default 0;
