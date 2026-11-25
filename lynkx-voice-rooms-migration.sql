-- LYNKX Voice Rooms Migration
-- Adds voice_rooms and voice_room_participants tables for real-time audio rooms
-- Safe to run alongside existing schema. Does not modify existing tables.

-- Voice Rooms
create table if not exists public.voice_rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text default '',
  host_id uuid not null references auth.users(id) on delete cascade,
  is_private boolean not null default false,
  max_participants integer not null default 50,
  created_at timestamptz not null default now(),
  ended_at timestamptz
);

-- Voice Room Participants
create table if not exists public.voice_room_participants (
  room_id uuid not null references public.voice_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'listener' check (role in ('speaker','listener','host')),
  joined_at timestamptz not null default now(),
  left_at timestamptz,
  is_muted boolean not null default true,
  is_deafened boolean not null default false,
  hand_raised boolean not null default false,
  primary key (room_id, user_id)
);

-- Indexes
create index if not exists voice_rooms_host_created_idx on public.voice_rooms(host_id, created_at desc);
create index if not exists voice_rooms_active_idx on public.voice_rooms(ended_at) where ended_at is null;
create index if not exists voice_room_participants_user_idx on public.voice_room_participants(user_id);
create index if not exists voice_room_participants_active_idx on public.voice_room_participants(room_id, left_at) where left_at is null;

-- Enable RLS
alter table public.voice_rooms enable row level security;
alter table public.voice_room_participants enable row level security;

-- Security helper functions
create or replace function public.lynkx_is_voice_room_host(rid uuid, uid uuid default auth.uid())
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select 1 from public.voice_rooms r where r.id=rid and r.host_id=uid);
$$;

create or replace function public.lynkx_is_voice_room_participant(rid uuid, uid uuid default auth.uid())
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select 1 from public.voice_room_participants p where p.room_id=rid and p.user_id=uid and p.left_at is null);
$$;

create or replace function public.lynkx_is_voice_room_speaker(rid uuid, uid uuid default auth.uid())
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select 1 from public.voice_room_participants p where p.room_id=rid and p.user_id=uid and p.role='speaker' and p.left_at is null);
$$;

revoke all on function public.lynkx_is_voice_room_host(uuid,uuid) from public;
revoke all on function public.lynkx_is_voice_room_participant(uuid,uuid) from public;
revoke all on function public.lynkx_is_voice_room_speaker(uuid,uuid) from public;
grant execute on function public.lynkx_is_voice_room_host(uuid,uuid) to authenticated;
grant execute on function public.lynkx_is_voice_room_participant(uuid,uuid) to authenticated;
grant execute on function public.lynkx_is_voice_room_speaker(uuid,uuid) to authenticated;

-- VOICE ROOMS policies
drop policy if exists voice_rooms_read_public_or_member on public.voice_rooms;
create policy voice_rooms_read_public_or_member on public.voice_rooms
for select to authenticated using (
  not is_private
  or host_id = auth.uid()
  or exists (
    select 1 from public.voice_room_participants p
    where p.room_id = id and p.user_id = auth.uid() and p.left_at is null
  )
);

drop policy if exists voice_rooms_create_self on public.voice_rooms;
create policy voice_rooms_create_self on public.voice_rooms
for insert to authenticated with check (host_id = auth.uid());

drop policy if exists voice_rooms_update_host on public.voice_rooms;
create policy voice_rooms_update_host on public.voice_rooms
for update to authenticated using (public.lynkx_is_voice_room_host(id))
with check (public.lynkx_is_voice_room_host(id));

drop policy if exists voice_rooms_end_host on public.voice_rooms;
create policy voice_rooms_end_host on public.voice_rooms
for update to authenticated using (public.lynkx_is_voice_room_host(id) and ended_at is null)
with check (public.lynkx_is_voice_room_host(id) and ended_at is not null);

-- VOICE ROOM PARTICIPANTS policies
drop policy if exists voice_participants_read_members on public.voice_room_participants;
create policy voice_participants_read_members on public.voice_room_participants
for select to authenticated using (
  public.lynkx_is_voice_room_participant(room_id)
  or public.lynkx_is_voice_room_host(room_id)
  or exists (
    select 1 from public.voice_rooms r
    where r.id = room_id and not r.is_private
  )
);

drop policy if exists voice_participants_join_public on public.voice_room_participants;
create policy voice_participants_join_public on public.voice_room_participants
for insert to authenticated with check (
  user_id = auth.uid()
  and role = 'listener'
  and left_at is null
  and exists (
    select 1 from public.voice_rooms r
    where r.id = room_id
    and (not r.is_private or r.host_id = auth.uid())
  )
);

drop policy if exists voice_participants_host_add_speaker on public.voice_room_participants;
create policy voice_participants_host_add_speaker on public.voice_room_participants
for insert to authenticated with check (
  public.lynkx_is_voice_room_host(room_id)
  and role in ('speaker','listener')
  and user_id <> auth.uid()
  and left_at is null
);

drop policy if exists voice_participants_update_self on public.voice_room_participants;
create policy voice_participants_update_self on public.voice_room_participants
for update to authenticated using (
  user_id = auth.uid()
  and public.lynkx_is_voice_room_participant(room_id)
)
with check (
  user_id = auth.uid()
  and public.lynkx_is_voice_room_participant(room_id)
);

drop policy if exists voice_participants_host_manage on public.voice_room_participants;
create policy voice_participants_host_manage on public.voice_room_participants
for update to authenticated using (
  public.lynkx_is_voice_room_host(room_id)
  and user_id <> auth.uid()
)
with check (
  public.lynkx_is_voice_room_host(room_id)
  and user_id <> auth.uid()
);

drop policy if exists voice_participants_leave on public.voice_room_participants;
create policy voice_participants_leave on public.voice_room_participants
for update to authenticated using (
  user_id = auth.uid()
  and public.lynkx_is_voice_room_participant(room_id)
)
with check (
  user_id = auth.uid()
  and left_at is not null
);

-- Grants
grant select, insert, update on public.voice_rooms to authenticated;
grant select, insert, update on public.voice_room_participants to authenticated;

-- Realtime publication
do $$
begin
  alter publication supabase_realtime add table public.voice_rooms;
exception when duplicate_object then null;
end $$;

do $$
begin
  alter publication supabase_realtime add table public.voice_room_participants;
exception when duplicate_object then null;
end $$;

-- Auto-cleanup function for ended rooms (run via pg_cron or manual)
-- Removes participants of ended rooms older than 24h
create or replace function public.lynkx_cleanup_ended_voice_rooms()
returns void language plpgsql security definer set search_path=public
as $$
begin
  -- End rooms that have no participants for 1 hour
  update public.voice_rooms
  set ended_at = now()
  where ended_at is null
  and not exists (
    select 1 from public.voice_room_participants p
    where p.room_id = voice_rooms.id and p.left_at is null
  )
  and created_at < now() - interval '1 hour';

  -- Hard delete rooms ended > 24h (and their participants via cascade)
  delete from public.voice_rooms
  where ended_at < now() - interval '24 hours';
end;
$$;