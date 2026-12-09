-- Customer pages and door-knocking leads for the Tri-Cities map.
--
-- Run once in Supabase: SQL Editor -> New query -> paste -> Run.
-- Needs setup.sql to have been run first. Safe to run again.
--
-- 1. Leads: lets the shared list store houses you've knocked or quoted
--    (a new record kind, 'lead'). Same members-only rules as customers.
-- 2. Customer page: each customer can get a private link with a long random code.
--    Someone opening that link sees ONLY that one customer's first name, address,
--    plan, next visit, visit dates/treatments/amounts and your business name, phone,
--    pay link and review link. Never notes, team notes, photos, other customers,
--    groups or anything else. Turning the link off on the card stops it at once.

-- 1. Allow 'lead' records ---------------------------------------------------
do $$
declare c text;
begin
  for c in select conname from pg_constraint
           where conrelid = 'public.records'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) ilike '%kind%'
  loop
    execute format('alter table public.records drop constraint %I', c);
  end loop;
end $$;
alter table public.records add constraint records_kind_check
  check (kind in ('customer','lot','group','lead'));

-- 2. Customer page ------------------------------------------------------------
create index if not exists records_portal_code
  on public.records ((data ->> 'portal')) where kind = 'customer';

create or replace function public.portal_view(t text) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'name',    split_part(trim(coalesce(r.data ->> 'name', '')), ' ', 1),
    'address', r.data -> 'info' ->> 'address',
    'city',    r.data -> 'info' ->> 'cityLine',
    'plan',    r.data ->> 'plan',
    'last',    r.data ->> 'last',
    'appt',    r.data ->> 'appt',
    'pay',     r.data ->> 'pay',
    'visits',  coalesce((
      select jsonb_agg(jsonb_build_object(
               'date',     v ->> 'date',
               'products', v ->> 'products',
               'price',    v ->> 'price',
               'paid',     coalesce((v ->> 'paid')::boolean, false))
             order by v ->> 'date' desc)
      from jsonb_array_elements(case when jsonb_typeof(r.data -> 'visits') = 'array'
                                     then r.data -> 'visits' else '[]'::jsonb end) v), '[]'::jsonb),
    'business', (
      select jsonb_build_object(
               'name',       b.data ->> 'name',
               'phone',      b.data ->> 'phone',
               'payLink',    b.data ->> 'payLink',
               'reviewLink', b.data ->> 'reviewLink')
      from public.records b where b.kind = 'group' and b.id = '__biz')
  )
  from public.records r
  where length(t) >= 20 and r.kind = 'customer' and r.data ->> 'portal' = t
  limit 1;
$$;

revoke all on function public.portal_view(text) from public;
grant execute on function public.portal_view(text) to anon, authenticated;
