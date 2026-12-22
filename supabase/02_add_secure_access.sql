-- =====================================================================
-- STEP 2 — ADD SECURE ACCESS (safe to run while people are entering data)
--
-- What this does:
--   • Creates the approved-users list (allowed_users) and fills it with
--     every email that has already saved a record.
--   • Makes YOU the administrator (put your email on the line marked ►).
--   • Turns on Row Level Security, with two rules on each table:
--       1. Signed-in approved users → full access   (the new, secure rule)
--       2. "legacy" open access     → TEMPORARY, so the current live app
--          keeps working until everyone has moved to the new version.
--   Nothing is locked yet. Locking happens in step 3.
--
-- Safe to run more than once.
-- =====================================================================

-- 1. Approved-users table
create table if not exists public.allowed_users (
    email      text primary key check (email = lower(trim(email))),
    full_name  text,
    is_admin   boolean not null default false,
    added_by   text,
    added_at   timestamptz not null default now()
);

-- 2. Fill it with everyone who has already saved data
insert into public.allowed_users (email, added_by)
select distinct email, 'initial import' from (
    select lower(trim(created_by)) as email from public.patients   where created_by  is not null and trim(created_by)  <> ''
    union
    select lower(trim(created_by))          from public.encounters where created_by  is not null and trim(created_by)  <> ''
    union
    select lower(trim(uploaded_by))         from public.documents  where uploaded_by is not null and trim(uploaded_by) <> ''
) t
on conflict (email) do nothing;

-- 3. Make you the administrator
-- ► PUT YOUR OWN GOOGLE SIGN-IN EMAIL BELOW, keep the quotes:
insert into public.allowed_users (email, is_admin, added_by)
values (lower(trim('YOUR.EMAIL@gmail.com')), true, 'initial import')
on conflict (email) do update set is_admin = true;

-- 4. Helper checks used by the access rules
create or replace function public.is_allowed_user()
returns boolean language sql stable security definer set search_path = public as $$
    select exists (select 1 from public.allowed_users
                   where email = lower(coalesce(auth.jwt() ->> 'email', '')));
$$;

create or replace function public.is_admin_user()
returns boolean language sql stable security definer set search_path = public as $$
    select exists (select 1 from public.allowed_users
                   where email = lower(coalesce(auth.jwt() ->> 'email', '')) and is_admin);
$$;

-- 5. Access rules on the patient tables
do $$
declare t text;
begin
    foreach t in array array['patients','encounters','diagnoses','medications','documents'] loop
        execute format('alter table public.%I enable row level security', t);

        execute format('drop policy if exists "approved users full access" on public.%I', t);
        execute format($p$create policy "approved users full access" on public.%I
                         for all to authenticated
                         using (public.is_allowed_user()) with check (public.is_allowed_user())$p$, t);

        -- TEMPORARY: keeps the current live app working. Removed in step 3.
        execute format('drop policy if exists "legacy open access (temporary)" on public.%I', t);
        execute format($p$create policy "legacy open access (temporary)" on public.%I
                         for all to anon using (true) with check (true)$p$, t);
    end loop;
end $$;

-- 6. Access rules on the approved-users list itself
alter table public.allowed_users enable row level security;
drop policy if exists "approved users can see the list"  on public.allowed_users;
drop policy if exists "admin can add users"              on public.allowed_users;
drop policy if exists "admin can change users"           on public.allowed_users;
drop policy if exists "admin can remove users"           on public.allowed_users;
create policy "approved users can see the list" on public.allowed_users for select to authenticated using (public.is_allowed_user());
create policy "admin can add users"             on public.allowed_users for insert to authenticated with check (public.is_admin_user());
create policy "admin can change users"          on public.allowed_users for update to authenticated using (public.is_admin_user()) with check (public.is_admin_user());
create policy "admin can remove users"          on public.allowed_users for delete to authenticated using (public.is_admin_user());
revoke all on public.allowed_users from anon;

-- 7. Show the result
select email, is_admin, added_by from public.allowed_users order by is_admin desc, email;
