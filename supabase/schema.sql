-- Supabase PostgreSQL schema for Your Family.
-- Run this once in the Supabase SQL Editor before deploying the website.

create table if not exists public.families (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 120),
  invite_code text not null unique default upper(replace(gen_random_uuid()::text, '-', '')),
  owner_id uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null check (char_length(full_name) between 1 and 120),
  phone text,
  birth_date date,
  role_label text not null default 'Anggota' check (char_length(role_label) <= 40),
  photo_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.family_memberships (
  family_id uuid not null references public.families(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  access_role text not null default 'member' check (access_role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (family_id, user_id)
);

create index if not exists family_memberships_user_idx
  on public.family_memberships(user_id, joined_at);

create table if not exists public.family_documents (
  family_id uuid not null references public.families(id) on delete cascade,
  collection text not null check (collection in ('categories', 'gallery', 'family', 'schedule')),
  payload jsonb not null default '[]'::jsonb check (jsonb_typeof(payload) = 'array'),
  updated_by uuid not null default auth.uid() references auth.users(id),
  updated_at timestamptz not null default now(),
  primary key (family_id, collection)
);

create or replace function public.is_family_member(target_family_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.family_memberships m
    where m.family_id = target_family_id
      and m.user_id = (select auth.uid())
  );
$$;

create or replace function public.can_view_family_profile(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.family_memberships viewer
    join public.family_memberships target
      on target.family_id = viewer.family_id
    where viewer.user_id = (select auth.uid())
      and target.user_id = target_user_id
  );
$$;

create or replace function public.create_family(p_name text)
returns table (family_id uuid, family_code text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_family public.families%rowtype;
  actor_id uuid := (select auth.uid());
begin
  if actor_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if p_name is null or char_length(trim(p_name)) not between 1 and 120 then
    raise exception 'Family name must be between 1 and 120 characters' using errcode = '22023';
  end if;

  if (
    select count(*)
    from public.family_memberships m
    where m.user_id = actor_id and m.access_role = 'owner'
  ) >= 5 then
    raise exception 'Family creation limit reached' using errcode = '22023';
  end if;

  insert into public.families(name, owner_id)
  values (trim(p_name), actor_id)
  returning * into new_family;

  insert into public.family_memberships(family_id, user_id, access_role)
  values (new_family.id, actor_id, 'owner');

  return query select new_family.id, new_family.invite_code;
end;
$$;

create or replace function public.join_family(p_invite_code text)
returns table (family_id uuid, family_code text, family_name text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_id uuid := (select auth.uid());
  matched_family public.families%rowtype;
begin
  if actor_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  if p_invite_code is null or char_length(trim(p_invite_code)) not between 12 and 32 then
    raise exception 'Invalid family invitation code' using errcode = '22023';
  end if;

  select f.* into matched_family
  from public.families f
  where f.invite_code = upper(trim(p_invite_code));

  if not found then
    raise exception 'Invalid family invitation code' using errcode = '22023';
  end if;

  if not exists (
    select 1
    from public.family_memberships m
    where m.family_id = matched_family.id and m.user_id = actor_id
  ) and (
    select count(*)
    from public.family_memberships m
    where m.user_id = actor_id
  ) >= 20 then
    raise exception 'Family membership limit reached' using errcode = '22023';
  end if;

  insert into public.family_memberships(family_id, user_id, access_role)
  values (matched_family.id, actor_id, 'member')
  on conflict (family_id, user_id) do nothing;

  return query
    select matched_family.id, matched_family.invite_code, matched_family.name;
end;
$$;

create or replace function public.remove_family_member(p_family_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_id uuid := (select auth.uid());
begin
  if actor_id is null or not exists (
    select 1
    from public.family_memberships m
    where m.family_id = p_family_id
      and m.user_id = actor_id
      and m.access_role = 'owner'
  ) then
    raise exception 'Family owner access required' using errcode = '42501';
  end if;

  if p_user_id = actor_id then
    raise exception 'The owner cannot remove their own membership' using errcode = '22023';
  end if;

  delete from public.family_memberships m
  where m.family_id = p_family_id
    and m.user_id = p_user_id
    and m.access_role = 'member';

  if not found then
    raise exception 'Family member not found' using errcode = '22023';
  end if;
end;
$$;

create or replace function public.handle_new_family_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  metadata jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  member_name text := left(trim(coalesce(metadata ->> 'full_name', '')), 120);
  invited_code text := upper(trim(coalesce(metadata ->> 'family_code', '')));
  family_row public.families%rowtype;
  requested_role text := left(trim(coalesce(metadata ->> 'role_label', 'Anggota')), 40);
  requested_dob text := metadata ->> 'birth_date';
begin
  if member_name = '' then
    raise exception 'A name is required' using errcode = '22023';
  end if;

  insert into public.profiles(id, full_name, phone, birth_date, role_label)
  values (
    new.id,
    member_name,
    left(nullif(trim(metadata ->> 'phone'), ''), 30),
    case
      when requested_dob ~ '^\d{4}-\d{2}-\d{2}$' then requested_dob::date
      else null
    end,
    coalesce(nullif(requested_role, ''), 'Anggota')
  );

  if invited_code <> '' then
    select f.* into family_row
    from public.families f
    where f.invite_code = invited_code;

    if not found then
      raise exception 'Invalid family invitation code' using errcode = '22023';
    end if;

    insert into public.family_memberships(family_id, user_id, access_role)
    values (family_row.id, new.id, 'member');
  else
    insert into public.families(name, owner_id)
    values (
      left(coalesce(nullif(trim(metadata ->> 'family_name'), ''), 'Keluarga ' || member_name), 120),
      new.id
    )
    returning * into family_row;

    insert into public.family_memberships(family_id, user_id, access_role)
    values (family_row.id, new.id, 'owner');
  end if;

  insert into public.family_documents(family_id, collection, payload, updated_by)
  values
    (family_row.id, 'categories', '[]'::jsonb, new.id),
    (family_row.id, 'gallery', '[]'::jsonb, new.id),
    (family_row.id, 'family', '[]'::jsonb, new.id),
    (family_row.id, 'schedule', '[]'::jsonb, new.id)
  on conflict (family_id, collection) do nothing;

  return new;
end;
$$;

create or replace view public.family_member_profiles as
select
  m.family_id,
  p.id,
  p.full_name,
  p.phone,
  p.birth_date,
  p.role_label,
  p.photo_url
from public.family_memberships m
join public.profiles p on p.id = m.user_id
where public.is_family_member(m.family_id);

drop trigger if exists on_auth_user_created_family on auth.users;
create trigger on_auth_user_created_family
  after insert on auth.users
  for each row execute function public.handle_new_family_user();

alter table public.families enable row level security;
alter table public.profiles enable row level security;
alter table public.family_memberships enable row level security;
alter table public.family_documents enable row level security;

drop policy if exists "Family members can read their families" on public.families;
create policy "Family members can read their families"
  on public.families for select to authenticated
  using ((select public.is_family_member(id)));

drop policy if exists "Members can read related profiles" on public.profiles;
create policy "Members can read related profiles"
  on public.profiles for select to authenticated
  using ((select public.can_view_family_profile(id)));

drop policy if exists "Users can update their own profile" on public.profiles;
create policy "Users can update their own profile"
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

drop policy if exists "Users can read their memberships" on public.family_memberships;
create policy "Users can read their memberships"
  on public.family_memberships for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Members can read family documents" on public.family_documents;
create policy "Members can read family documents"
  on public.family_documents for select to authenticated
  using ((select public.is_family_member(family_id)));

drop policy if exists "Members can add family documents" on public.family_documents;
create policy "Members can add family documents"
  on public.family_documents for insert to authenticated
  with check (
    (select public.is_family_member(family_id))
    and updated_by = (select auth.uid())
  );

drop policy if exists "Members can update family documents" on public.family_documents;
create policy "Members can update family documents"
  on public.family_documents for update to authenticated
  using ((select public.is_family_member(family_id)))
  with check (
    (select public.is_family_member(family_id))
    and updated_by = (select auth.uid())
  );

drop policy if exists "Members can delete family documents" on public.family_documents;
create policy "Members can delete family documents"
  on public.family_documents for delete to authenticated
  using ((select public.is_family_member(family_id)));

revoke all on public.families, public.profiles, public.family_memberships, public.family_documents from anon;
revoke all on public.family_member_profiles from public, anon;
grant select on public.families, public.family_memberships to authenticated;
grant select, update on public.profiles to authenticated;
grant select, insert, update, delete on public.family_documents to authenticated;
grant select on public.family_member_profiles to authenticated;

revoke all on function public.is_family_member(uuid) from public, anon;
revoke all on function public.can_view_family_profile(uuid) from public, anon;
revoke all on function public.create_family(text) from public, anon;
revoke all on function public.join_family(text) from public, anon;
revoke all on function public.remove_family_member(uuid, uuid) from public, anon;
grant execute on function public.is_family_member(uuid) to authenticated;
grant execute on function public.can_view_family_profile(uuid) to authenticated;
grant execute on function public.create_family(text) to authenticated;
grant execute on function public.join_family(text) to authenticated;
grant execute on function public.remove_family_member(uuid, uuid) to authenticated;
revoke all on function public.handle_new_family_user() from public, anon, authenticated;

notify pgrst, 'reload schema';
