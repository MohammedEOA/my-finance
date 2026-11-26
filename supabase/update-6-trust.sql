-- أمانة: نوع الدين (trust). شغّله مرة واحدة في Supabase → SQL Editor.
alter table public.debts add column if not exists kind text;
