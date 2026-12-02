-- Friend battle invitations and in-app notification inbox.
-- This migration is additive. It does not change existing local-only reminders.

create table if not exists public.battle_invitations (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.battle_rooms(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  receiver_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','accepted','declined','expired','cancelled')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '10 minutes'),
  responded_at timestamptz,
  constraint battle_invitation_not_self check (sender_id <> receiver_id)
);

create unique index if not exists battle_invitations_pending_pair
  on public.battle_invitations (room_id, receiver_id)
  where status = 'pending';
create index if not exists battle_invitations_receiver_idx
  on public.battle_invitations (receiver_id, status, created_at desc);
create index if not exists battle_invitations_sender_idx
  on public.battle_invitations (sender_id, created_at desc);

create table if not exists public.app_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('battle_invitation','battle_accepted','system')),
  title text not null check (char_length(title) between 1 and 100),
  body text not null default '' check (char_length(body) <= 500),
  data jsonb not null default '{}'::jsonb check (jsonb_typeof(data) = 'object'),
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists app_notifications_user_created_idx
  on public.app_notifications (user_id, created_at desc);

alter table public.battle_invitations enable row level security;
alter table public.app_notifications enable row level security;

create policy "battle_invitations_select_participant"
on public.battle_invitations for select to authenticated
using (sender_id = (select auth.uid()) or receiver_id = (select auth.uid()));

create policy "app_notifications_select_own"
on public.app_notifications for select to authenticated
using (user_id = (select auth.uid()));

create policy "app_notifications_update_own"
on public.app_notifications for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

create policy "app_notifications_delete_own"
on public.app_notifications for delete to authenticated
using (user_id = (select auth.uid()));

create or replace function public.create_battle_invitation(
  target_user_id uuid,
  requested_question_count smallint default 10
)
returns table(invitation_id uuid, room_id uuid, room_code text, expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller_id uuid := auth.uid();
  new_room_id uuid;
  new_invitation_id uuid;
  new_room_code text;
  expiry timestamptz := now() + interval '10 minutes';
  attempts integer := 0;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if target_user_id is null or target_user_id = caller_id then
    raise exception 'Invalid invitation target' using errcode = '22023';
  end if;
  if requested_question_count < 1 or requested_question_count > 50 then
    raise exception 'Question count must be between 1 and 50' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.friendships f
    where (f.user_a = least(caller_id,target_user_id) and f.user_b = greatest(caller_id,target_user_id))
  ) then
    raise exception 'You can invite friends only' using errcode = '42501';
  end if;
  if exists (
    select 1 from public.battle_invitations bi
    where bi.sender_id = caller_id and bi.receiver_id = target_user_id
      and bi.status = 'pending' and bi.expires_at > now()
  ) then
    raise exception 'A pending invitation already exists' using errcode = '23505';
  end if;

  loop
    attempts := attempts + 1;
    new_room_code := upper(substr(encode(gen_random_bytes(8),'hex'),1,6));
    exit when not exists (select 1 from public.battle_rooms r where r.room_code = new_room_code);
    if attempts > 10 then
      raise exception 'Could not allocate a room code';
    end if;
  end loop;

  insert into public.battle_rooms(room_code,host_user_id,status,max_players,question_count,expires_at)
  values(new_room_code,caller_id,'waiting',10,requested_question_count,now()+interval '2 hours')
  returning id into new_room_id;

  insert into public.battle_members(room_id,user_id)
  values(new_room_id,caller_id);

  insert into public.battle_invitations(room_id,sender_id,receiver_id,expires_at)
  values(new_room_id,caller_id,target_user_id,expiry)
  returning id into new_invitation_id;

  insert into public.app_notifications(user_id,kind,title,body,data)
  values(target_user_id,'battle_invitation','対戦のお誘い',
    (select p.display_name from public.profiles p where p.id=caller_id)||'さんから対戦のお誘いが届きました。',
    jsonb_build_object('invitation_id',new_invitation_id,'room_id',new_room_id));

  return query select new_invitation_id,new_room_id,new_room_code,expiry;
end;
$function$;

revoke all on function public.create_battle_invitation(uuid,smallint) from public;
grant execute on function public.create_battle_invitation(uuid,smallint) to authenticated;

create or replace function public.respond_battle_invitation(
  target_invitation_id uuid,
  accept_invitation boolean
)
returns table(room_id uuid, room_code text, invitation_status text)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  caller_id uuid := auth.uid();
  inv public.battle_invitations%rowtype;
  room public.battle_rooms%rowtype;
  member_count integer;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select * into inv
  from public.battle_invitations
  where id=target_invitation_id and receiver_id=caller_id
  for update;
  if not found then
    raise exception 'Invitation not found' using errcode = 'P0002';
  end if;
  if inv.status <> 'pending' then
    raise exception 'Invitation is no longer pending' using errcode = '22023';
  end if;
  if inv.expires_at <= now() then
    update public.battle_invitations set status='expired',responded_at=now() where id=inv.id;
    return query select inv.room_id,null::text,'expired'::text;
    return;
  end if;

  if not accept_invitation then
    update public.battle_invitations set status='declined',responded_at=now() where id=inv.id;
    return query select inv.room_id,null::text,'declined'::text;
    return;
  end if;

  select * into room from public.battle_rooms where id=inv.room_id for update;
  if not found or room.status <> 'waiting' or room.expires_at <= now() then
    update public.battle_invitations set status='expired',responded_at=now() where id=inv.id;
    return query select inv.room_id,null::text,'expired'::text;
    return;
  end if;

  select count(*) into member_count from public.battle_members where battle_members.room_id=inv.room_id;
  if member_count >= room.max_players then
    raise exception 'Room is full' using errcode = '54000';
  end if;

  insert into public.battle_members(room_id,user_id)
  values(inv.room_id,caller_id)
  on conflict do nothing;

  update public.battle_invitations set status='accepted',responded_at=now() where id=inv.id;
  insert into public.app_notifications(user_id,kind,title,body,data)
  values(inv.sender_id,'battle_accepted','対戦招待が承認されました',
    (select p.display_name from public.profiles p where p.id=caller_id)||'さんが対戦に参加します。',
    jsonb_build_object('invitation_id',inv.id,'room_id',inv.room_id));

  return query select room.id,room.room_code,'accepted'::text;
end;
$function$;

revoke all on function public.respond_battle_invitation(uuid,boolean) from public;
grant execute on function public.respond_battle_invitation(uuid,boolean) to authenticated;
