-- =====================================================================
-- STEP 1 — CHECK ONLY (changes nothing)
-- Run in Supabase: SQL Editor → New query → paste → Run.
-- Shows (a) whether Row Level Security is on, (b) existing access rules,
-- (c) every email that has ever saved a record (these become the
-- approved-user list in step 2).
-- =====================================================================

-- (a) Is Row Level Security switched on for each table?
select c.relname as table_name, c.relrowsecurity as rls_enabled
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in ('patients','encounters','diagnoses','medications','documents')
order by 1;

-- (b) Existing access rules (policies) on those tables
select tablename, policyname, roles, cmd
from pg_policies
where schemaname = 'public'
  and tablename in ('patients','encounters','diagnoses','medications','documents')
order by 1, 2;

-- (c) Everyone who has saved data, with how many records each
select email, count(*) as records
from (
    select lower(trim(created_by)) as email from public.patients   where created_by is not null
    union all
    select lower(trim(created_by))          from public.encounters where created_by is not null
    union all
    select lower(trim(uploaded_by))         from public.documents  where uploaded_by is not null
) t
group by email
order by records desc;
