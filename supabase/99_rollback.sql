-- =====================================================================
-- ROLLBACK — emergency only. Re-opens access so the OLD app version
-- (Google sign-in screen only, no database check) works again.
-- This puts the database back to being unprotected.
-- =====================================================================

grant select, insert, update, delete on public.patients, public.encounters,
      public.diagnoses, public.medications, public.documents to anon;

do $$
declare t text;
begin
    foreach t in array array['patients','encounters','diagnoses','medications','documents'] loop
        execute format('drop policy if exists "legacy open access (temporary)" on public.%I', t);
        execute format($p$create policy "legacy open access (temporary)" on public.%I
                         for all to anon using (true) with check (true)$p$, t);
    end loop;
end $$;
