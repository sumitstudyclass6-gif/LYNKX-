-- LYNKX Friends Map Migration
-- Adds user_locations table for real-time friend location sharing
-- Safe to run alongside existing schema. Does not modify existing tables.

-- User Locations (for Friends Map)
create table if not exists public.user_locations (
  user_id uuid primary key references auth.users(id) on delete cascade,
  lat double precision not null,
  lng double precision not null,
  accuracy double precision,
  updated_at timestamptz not null default now(),
  share_until timestamptz,
  is_active boolean not null default false,
  -- Approximate address for display (reverse geocoded)
  address text,
  city text,
  country text
);

-- Indexes
create index if not exists user_locations_active_idx on public.user_locations(is_active) where is_active = true;
create index if not exists user_locations_share_until_idx on public.user_locations(share_until) where share_until is not null;

-- Enable RLS
alter table public.user_locations enable row level security;

-- Security helper: check if two users are friends
create or replace function public.lynkx_are_friends(uid1 uuid, uid2 uuid)
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(
    select 1 from public.friend_requests
    where status = 'accepted'
    and (
      (sender_id = uid1 and receiver_id = uid2)
      or (sender_id = uid2 and receiver_id = uid1)
    )
  );
$$;

revoke all on function public.lynkx_are_friends(uuid,uuid) from public;
grant execute on function public.lynkx_are_friends(uuid,uuid) to authenticated;

-- USER LOCATIONS policies
drop policy if exists user_locations_read_friends on public.user_locations;
create policy user_locations_read_friends on public.user_locations
for select to authenticated using (
  user_id = auth.uid()
  or (
    is_active = true
    and (share_until is null or share_until > now())
    and public.lynkx_are_friends(user_id, auth.uid())
  )
);

drop policy if exists user_locations_upsert_self on public.user_locations;
create policy user_locations_upsert_self on public.user_locations
for insert to authenticated with check (user_id = auth.uid());

drop policy if exists user_locations_update_self on public.user_locations;
create policy user_locations_update_self on public.user_locations
for update to authenticated using (user_id = auth.uid())
with check (user_id = auth.uid());

-- Grants
grant select, insert, update on public.user_locations to authenticated;

-- Realtime publication
do $$
begin
  alter publication supabase_realtime add table public.user_locations;
exception when duplicate_object then null;
end $$;

-- Auto-cleanup expired location shares
create or replace function public.lynkx_cleanup_expired_locations()
returns void language plpgsql security definer set search_path=public
as $$
begin
  update public.user_locations
  set is_active = false, share_until = null
  where is_active = true
  and share_until is not null
  and share_until <= now();
end;
$$;