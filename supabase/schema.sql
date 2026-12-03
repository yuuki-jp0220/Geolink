create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique check (char_length(username) between 3 and 24),
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 40),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now()
);

create table if not exists public.memberships (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('admin','member')),
  status text not null default 'pending' check (status in ('pending','approved','removed')),
  created_at timestamptz not null default now(),
  primary key (group_id,user_id)
);

create table if not exists public.invites (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  token_hash text not null unique,
  created_by uuid not null references auth.users(id) on delete cascade,
  expires_at timestamptz not null default (now() + interval '7 days'),
  used_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.latest_locations (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  updated_at timestamptz not null default now(),
  primary key (group_id,user_id)
);

create or replace function public.is_active_member(target_group uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select exists (
  select 1 from memberships m join profiles p on p.id=m.user_id
  where m.group_id=target_group and m.user_id=auth.uid()
    and m.status='approved' and p.last_seen_at > now()-interval '15 days'
 );
$$;

create or replace function public.is_group_admin(target_group uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from memberships m where m.group_id=target_group
  and m.user_id=auth.uid() and m.status='approved' and m.role='admin');
$$;

create or replace function public.add_group_creator()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.memberships(group_id,user_id,role,status)
 values(new.id,new.created_by,'admin','approved');
 return new;
end;
$$;
drop trigger if exists groups_add_creator on public.groups;
create trigger groups_add_creator after insert on public.groups
for each row execute function public.add_group_creator();

create or replace function public.create_invite(target_group uuid)
returns text language plpgsql security definer set search_path=public as $$
declare raw_token text;
begin
 if not public.is_group_admin(target_group) then raise exception '管理者のみ招待を作成できます'; end if;
 raw_token := encode(gen_random_bytes(24),'hex');
 insert into public.invites(group_id,token_hash,created_by)
 values(target_group,encode(digest(raw_token,'sha256'),'hex'),auth.uid());
 return raw_token;
end;
$$;

create or replace function public.redeem_invite(invite_token text)
returns boolean language plpgsql security definer set search_path=public as $$
declare invite_row public.invites%rowtype;
begin
 if auth.uid() is null then raise exception 'ログインしてください'; end if;
 select * into invite_row from public.invites
 where token_hash=encode(digest(invite_token,'sha256'),'hex')
 and expires_at>now() and used_at is null;
 if not found then raise exception '招待コードが無効か期限切れです'; end if;
 insert into public.memberships(group_id,user_id,role,status)
 values(invite_row.group_id,auth.uid(),'member','pending')
 on conflict(group_id,user_id) do update set status='pending';
 update public.invites set used_at=now() where id=invite_row.id;
 return true;
end;
$$;

alter table public.profiles enable row level security;
alter table public.groups enable row level security;
alter table public.memberships enable row level security;
alter table public.invites enable row level security;
alter table public.latest_locations enable row level security;

drop policy if exists profile_read_self_or_group on public.profiles;
create policy profile_read_self_or_group on public.profiles for select to authenticated
using (id=auth.uid() or exists(
 select 1 from memberships mine join memberships theirs on theirs.group_id=mine.group_id
 where mine.user_id=auth.uid() and mine.status='approved'
 and theirs.user_id=profiles.id and theirs.status='approved'
));
drop policy if exists group_read_members on public.groups;
create policy group_read_members on public.groups for select to authenticated using(public.is_active_member(id));
drop policy if exists group_create_self on public.groups;
create policy group_create_self on public.groups for insert to authenticated with check(created_by=auth.uid());
drop policy if exists membership_read_group on public.memberships;
create policy membership_read_group on public.memberships for select to authenticated
using(user_id=auth.uid() or public.is_active_member(group_id));
drop policy if exists membership_admin_update on public.memberships;
create policy membership_admin_update on public.memberships for update to authenticated
using(public.is_group_admin(group_id)) with check(public.is_group_admin(group_id));
drop policy if exists invite_admin_read on public.invites;
create policy invite_admin_read on public.invites for select to authenticated using(public.is_group_admin(group_id));
drop policy if exists locations_read_active_members on public.latest_locations;
create policy locations_read_active_members on public.latest_locations for select to authenticated
using(public.is_active_member(group_id) and updated_at > now()-interval '2 minutes');
drop policy if exists locations_insert_self on public.latest_locations;
create policy locations_insert_self on public.latest_locations for insert to authenticated
with check(user_id=auth.uid() and public.is_active_member(group_id));
drop policy if exists locations_update_self on public.latest_locations;
create policy locations_update_self on public.latest_locations for update to authenticated
using(user_id=auth.uid() and public.is_active_member(group_id))
with check(user_id=auth.uid() and public.is_active_member(group_id));
drop policy if exists locations_delete_self on public.latest_locations;
create policy locations_delete_self on public.latest_locations for delete to authenticated using(user_id=auth.uid());

grant execute on function public.create_invite(uuid) to authenticated;
grant execute on function public.redeem_invite(text) to authenticated;
grant execute on function public.is_active_member(uuid) to authenticated;
grant execute on function public.is_group_admin(uuid) to authenticated;

alter publication supabase_realtime add table public.latest_locations;
