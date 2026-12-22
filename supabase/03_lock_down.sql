-- =====================================================================
-- STEP 3 — LOCK DOWN (run ONLY after the new version is live as
-- index.html and everyone has refreshed / signed in again)
--
-- Removes every open / old access rule, so ONLY signed-in approved users
-- can read or write patient data. The old app version stops working
-- after this — that is the point.
-- If anything goes wrong, run 99_rollback.sql.
-- =====================================================================

do $$
declare r record;
begin
    for r in
        select tablename, policyname from pg_policies
        where schemaname = 'public'
          and tablename in ('patients','encounters','diagnoses','medications','documents')
          and policyname <> 'approved users full access'
    loop
        execute format('drop policy %I on public.%I', r.policyname, r.tablename);
    end loop;
end $$;

-- Belt and braces: the public (anonymous) key gets no table access at all
revoke all on public.patients, public.encounters, public.diagnoses,
              public.medications, public.documents, public.allowed_users from anon;

-- Check: only "approved users full access" should be listed for each table
select tablename, policyname, roles, cmd from pg_policies
where schemaname = 'public'
  and tablename in ('patients','encounters','diagnoses','medications','documents','allowed_users')
order by 1, 2;
