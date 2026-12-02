begin;

select plan(28);

select has_table('public', 'profiles', 'profiles table exists');
select has_table('public', 'friend_requests', 'friend_requests table exists');
select has_table('public', 'friendships', 'friendships table exists');
select has_table('public', 'study_sessions', 'study_sessions table exists');
select has_table('public', 'user_word_progress', 'user_word_progress table exists');
select has_table('public', 'ranking_scores', 'ranking_scores table exists');
select has_table('public', 'battle_rooms', 'battle_rooms table exists');
select has_table('public', 'battle_members', 'battle_members table exists');
select has_table('public', 'battle_answers', 'battle_answers table exists');
select has_table('public', 'battle_results', 'battle_results table exists');
select has_table('public', 'push_subscriptions', 'push_subscriptions table exists');

select ok((select relrowsecurity from pg_class where oid = 'public.profiles'::regclass), 'profiles RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.friend_requests'::regclass), 'friend_requests RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.friendships'::regclass), 'friendships RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.study_sessions'::regclass), 'study_sessions RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.user_word_progress'::regclass), 'user_word_progress RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.ranking_scores'::regclass), 'ranking_scores RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.battle_rooms'::regclass), 'battle_rooms RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.battle_members'::regclass), 'battle_members RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.battle_answers'::regclass), 'battle_answers RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.battle_results'::regclass), 'battle_results RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.push_subscriptions'::regclass), 'push_subscriptions RLS enabled');

select ok(
  exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'accept_friend_request'
  ),
  'friend request acceptance function exists'
);
select ok(
  exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'is_battle_member'
  ),
  'battle membership RLS helper exists'
);


select has_table('public', 'battle_invitations', 'battle invitations table exists');
select has_table('public', 'app_notifications', 'app notifications table exists');
select ok((select relrowsecurity from pg_class where oid = 'public.battle_invitations'::regclass), 'battle invitations RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.app_notifications'::regclass), 'app notifications RLS enabled');

select * from finish();
rollback;
