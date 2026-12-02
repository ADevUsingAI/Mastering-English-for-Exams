-- ことばの森: Supabase backend foundation
-- This migration is intentionally not applied to the hosted project by GitHub.
-- Apply only after reviewing the target project and confirming its schema state.

create extension if not exists pgcrypto;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '学習者'
    check (char_length(display_name) between 1 and 24),
  avatar_url text,
  is_public boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists profiles_public_name_idx
  on public.profiles (is_public, display_name);

create trigger profiles_set_updated_at
before update on public.profiles
for each row execute function public.set_updated_at();

create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  safe_name text;
begin
  safe_name := nullif(trim(coalesce(new.raw_user_meta_data ->> 'display_name', '')), '');
  if safe_name is null then
    safe_name := '学習者';
  end if;

  insert into public.profiles (id, display_name)
  values (new.id, left(safe_name, 24))
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
after insert on auth.users
for each row execute function public.handle_new_auth_user();

create table if not exists public.friend_requests (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id) on delete cascade,
  receiver_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint friend_requests_not_self check (sender_id <> receiver_id)
);

create unique index if not exists friend_requests_pair_unique
  on public.friend_requests (
    least(sender_id, receiver_id),
    greatest(sender_id, receiver_id)
  );

create index if not exists friend_requests_receiver_idx
  on public.friend_requests (receiver_id, created_at desc);

create table if not exists public.friendships (
  user_a uuid not null references public.profiles(id) on delete cascade,
  user_b uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_a, user_b),
  constraint friendships_ordered_pair check (user_a < user_b)
);

create index if not exists friendships_user_b_idx on public.friendships (user_b);

create or replace function public.accept_friend_request(request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  request_row public.friend_requests%rowtype;
  first_user uuid;
  second_user uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;

  select * into request_row
  from public.friend_requests
  where id = request_id
    and receiver_id = auth.uid()
  for update;

  if not found then
    raise exception 'Friend request not found' using errcode = 'P0002';
  end if;

  first_user := least(request_row.sender_id, request_row.receiver_id);
  second_user := greatest(request_row.sender_id, request_row.receiver_id);

  insert into public.friendships (user_a, user_b)
  values (first_user, second_user)
  on conflict do nothing;

  delete from public.friend_requests where id = request_row.id;
end;
$$;

revoke all on function public.accept_friend_request(uuid) from public;
grant execute on function public.accept_friend_request(uuid) to authenticated;

create table if not exists public.study_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  question_count integer not null default 0 check (question_count between 0 and 10000),
  correct_count integer not null default 0 check (correct_count between 0 and question_count),
  duration_seconds integer not null default 0 check (duration_seconds between 0 and 86400),
  mode text not null default 'standard'
    check (mode in ('standard', 'flashcard', 'review', 'challenge')),
  created_at timestamptz not null default now()
);

create index if not exists study_sessions_user_created_idx
  on public.study_sessions (user_id, created_at desc);

create table if not exists public.user_word_progress (
  user_id uuid not null references public.profiles(id) on delete cascade,
  word_key text not null check (char_length(word_key) between 1 and 160),
  seen_count integer not null default 0 check (seen_count >= 0),
  correct_count integer not null default 0 check (correct_count >= 0 and correct_count <= seen_count),
  mastery smallint not null default 0 check (mastery between 0 and 5),
  last_seen_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key (user_id, word_key)
);

create trigger user_word_progress_set_updated_at
before update on public.user_word_progress
for each row execute function public.set_updated_at();

create table if not exists public.ranking_scores (
  user_id uuid not null references public.profiles(id) on delete cascade,
  period text not null check (period in ('weekly', 'monthly', 'all_time')),
  score bigint not null default 0 check (score >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, period)
);

create index if not exists ranking_scores_order_idx
  on public.ranking_scores (period, score desc, updated_at asc);

create table if not exists public.battle_rooms (
  id uuid primary key default gen_random_uuid(),
  room_code text not null unique check (room_code ~ '^[A-Z0-9]{6,10}$'),
  host_user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'waiting'
    check (status in ('waiting', 'in_progress', 'finished', 'cancelled')),
  max_players smallint not null default 10 check (max_players between 2 and 10),
  question_count smallint not null default 10 check (question_count between 1 and 100),
  starts_at timestamptz,
  expires_at timestamptz not null default (now() + interval '2 hours'),
  created_at timestamptz not null default now()
);

create index if not exists battle_rooms_status_expiry_idx
  on public.battle_rooms (status, expires_at);

create table if not exists public.battle_members (
  room_id uuid not null references public.battle_rooms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  connection_state text not null default 'connected'
    check (connection_state in ('connected', 'disconnected')),
  primary key (room_id, user_id)
);

create index if not exists battle_members_user_idx on public.battle_members (user_id, joined_at desc);

create table if not exists public.battle_answers (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null,
  user_id uuid not null,
  question_number smallint not null check (question_number between 1 and 100),
  submitted_at timestamptz not null default now(),
  is_correct boolean not null,
  response_ms integer check (response_ms between 0 and 600000),
  constraint battle_answers_member_fk
    foreign key (room_id, user_id)
    references public.battle_members(room_id, user_id) on delete cascade,
  constraint battle_answers_once unique (room_id, user_id, question_number)
);

create index if not exists battle_answers_room_idx
  on public.battle_answers (room_id, question_number);

create table if not exists public.battle_results (
  room_id uuid not null references public.battle_rooms(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  score bigint not null default 0 check (score >= 0),
  correct_count integer not null default 0 check (correct_count >= 0),
  rank smallint check (rank between 1 and 10),
  finalized_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  endpoint text not null,
  subscription jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint push_subscriptions_endpoint_unique unique (endpoint),
  constraint push_subscriptions_subscription_object
    check (jsonb_typeof(subscription) = 'object')
);

create index if not exists push_subscriptions_user_idx
  on public.push_subscriptions (user_id);

create trigger push_subscriptions_set_updated_at
before update on public.push_subscriptions
for each row execute function public.set_updated_at();

-- Enable RLS on every table. Client write access is deliberately narrow.
alter table public.profiles enable row level security;
alter table public.friend_requests enable row level security;
alter table public.friendships enable row level security;
alter table public.study_sessions enable row level security;
alter table public.user_word_progress enable row level security;
alter table public.ranking_scores enable row level security;
alter table public.battle_rooms enable row level security;
alter table public.battle_members enable row level security;
alter table public.battle_answers enable row level security;
alter table public.battle_results enable row level security;
alter table public.push_subscriptions enable row level security;

create policy "profiles_select_authenticated"
on public.profiles for select to authenticated
using (is_public or id = (select auth.uid()));

create policy "profiles_update_own"
on public.profiles for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

create policy "friend_requests_select_participant"
on public.friend_requests for select to authenticated
using (sender_id = (select auth.uid()) or receiver_id = (select auth.uid()));

create policy "friend_requests_insert_sender"
on public.friend_requests for insert to authenticated
with check (sender_id = (select auth.uid()) and receiver_id <> (select auth.uid()));

create policy "friend_requests_delete_participant"
on public.friend_requests for delete to authenticated
using (sender_id = (select auth.uid()) or receiver_id = (select auth.uid()));

create policy "friendships_select_participant"
on public.friendships for select to authenticated
using (user_a = (select auth.uid()) or user_b = (select auth.uid()));

create policy "study_sessions_select_own"
on public.study_sessions for select to authenticated
using (user_id = (select auth.uid()));

create policy "study_sessions_insert_own"
on public.study_sessions for insert to authenticated
with check (user_id = (select auth.uid()));

create policy "study_sessions_update_own"
on public.study_sessions for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

create policy "study_sessions_delete_own"
on public.study_sessions for delete to authenticated
using (user_id = (select auth.uid()));

create policy "user_word_progress_select_own"
on public.user_word_progress for select to authenticated
using (user_id = (select auth.uid()));

create policy "user_word_progress_insert_own"
on public.user_word_progress for insert to authenticated
with check (user_id = (select auth.uid()));

create policy "user_word_progress_update_own"
on public.user_word_progress for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

create policy "user_word_progress_delete_own"
on public.user_word_progress for delete to authenticated
using (user_id = (select auth.uid()));

create policy "ranking_scores_select_authenticated"
on public.ranking_scores for select to authenticated
using (true);

-- SECURITY DEFINER helper avoids recursive RLS evaluation when a policy
-- checks membership in battle_members itself.
create or replace function public.is_battle_member(target_room_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from public.battle_members bm
    where bm.room_id = target_room_id
      and bm.user_id = (select auth.uid())
  );
$function$;

revoke all on function public.is_battle_member(uuid) from public;
grant execute on function public.is_battle_member(uuid) to authenticated;

-- Room membership and all authoritative battle writes are server-owned.
create policy "battle_rooms_select_members"
on public.battle_rooms for select to authenticated
using (public.is_battle_member(id));

create policy "battle_members_select_room_peers"
on public.battle_members for select to authenticated
using (public.is_battle_member(room_id));

create policy "battle_answers_select_own"
on public.battle_answers for select to authenticated
using (user_id = (select auth.uid()));

create policy "battle_results_select_room_peers"
on public.battle_results for select to authenticated
using (public.is_battle_member(room_id));

create policy "push_subscriptions_select_own"
on public.push_subscriptions for select to authenticated
using (user_id = (select auth.uid()));

create policy "push_subscriptions_insert_own"
on public.push_subscriptions for insert to authenticated
with check (user_id = (select auth.uid()));

create policy "push_subscriptions_update_own"
on public.push_subscriptions for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

create policy "push_subscriptions_delete_own"
on public.push_subscriptions for delete to authenticated
using (user_id = (select auth.uid()));

-- No anonymous policies are created. Authoritative tables (rankings, rooms,
-- members, answers, results) have no client write policies and must be written
-- only by trusted server-side functions using server credentials.
