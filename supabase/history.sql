-- Safety net for the shared customer list: keeps the earlier version of every
-- customer, drawn lot and group each time it is changed or deleted, for 180 days.
-- Lets you bring back a deleted customer from Settings -> Recently deleted,
-- and lets Claude roll a customer back to an earlier version if something goes wrong.
--
-- Run once in Supabase: SQL Editor -> New query -> paste -> Run.
-- Needs setup.sql to have been run first (it creates public.records and public.is_member()).
-- Safe to run again.

create table if not exists public.records_history (
  hid bigint generated always as identity primary key,
  kind text not null,
  id text not null,
  data jsonb not null,
  action text not null check (action in ('update','delete')),
  changed_at timestamptz not null default now(),
  changed_by text default (auth.jwt() ->> 'email')
);
create index if not exists records_history_rec on public.records_history (kind, id, changed_at desc);
create index if not exists records_history_when on public.records_history (changed_at);

-- Copies the old row into the history before it is overwritten or deleted
create or replace function public.keep_history() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.records_history (kind, id, data, action, changed_by)
  values (old.kind, old.id, old.data, lower(tg_op), auth.jwt() ->> 'email');
  delete from public.records_history where changed_at < now() - interval '180 days';
  return null;
end $$;

drop trigger if exists records_keep_history on public.records;
drop trigger if exists records_history_update on public.records;
drop trigger if exists records_history_delete on public.records;
create trigger records_history_update after update on public.records
  for each row when (old.data is distinct from new.data)
  execute function public.keep_history();
create trigger records_history_delete after delete on public.records
  for each row execute function public.keep_history();

-- Team members can read the history. Nobody can edit or delete it from the app.
alter table public.records_history enable row level security;
drop policy if exists "members read history" on public.records_history;
create policy "members read history" on public.records_history for select to authenticated using (public.is_member());
revoke all on public.records_history from anon, authenticated;
grant select on public.records_history to authenticated;
