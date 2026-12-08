-- Run this in the Supabase SQL editor before deploying the analytics website.
-- The app stores only one activity timestamp row per signed-in user. The
-- public dashboard receives aggregate counts only, never user emails.

create table if not exists public.user_activity (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_seen_at timestamptz not null default now(),
  last_active_at timestamptz not null default now()
);

create index if not exists user_activity_last_seen_idx
  on public.user_activity (last_seen_at desc);

create index if not exists user_activity_last_active_idx
  on public.user_activity (last_active_at desc);

alter table public.user_activity enable row level security;
revoke all on public.user_activity from anon, authenticated;

create or replace function public.record_user_activity()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := auth.uid();
begin
  if current_user_id is null then
    raise exception 'Sign-in is required to record activity'
      using errcode = '42501';
  end if;

  insert into public.user_activity (user_id, last_seen_at, last_active_at)
  values (current_user_id, now(), now())
  on conflict (user_id) do update
    set last_seen_at = excluded.last_seen_at,
        last_active_at = excluded.last_active_at;
end;
$$;

revoke all on function public.record_user_activity() from public, anon;
grant execute on function public.record_user_activity() to authenticated;

create or replace function public.get_user_metrics()
returns table (
  total_users bigint,
  active_users bigint,
  online_users bigint,
  offline_users bigint
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  return query
  with totals as (
    select
      (select count(*)::bigint from auth.users) as registered,
      (select count(*)::bigint
         from public.user_activity
        where last_active_at >= now() - interval '30 days') as active,
      (select count(*)::bigint
         from public.user_activity
        where last_seen_at >= now() - interval '2 minutes') as online
  )
  select registered, active, online, greatest(registered - online, 0::bigint)
    from totals;
end;
$$;

revoke all on function public.get_user_metrics() from public;
grant execute on function public.get_user_metrics() to anon, authenticated;

-- Detailed names and email addresses are returned only to approved admins.
create table if not exists public.analytics_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

alter table public.analytics_admins enable row level security;
revoke all on public.analytics_admins from public, anon, authenticated;

create or replace function public.get_user_activity_lists()
returns table (
  display_name text,
  email text,
  last_seen_at timestamptz,
  is_online boolean
)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.analytics_admins admins
    where admins.user_id = auth.uid()
  ) then
    raise exception 'Approved dashboard admin access is required'
      using errcode = '42501';
  end if;

  return query
  select
    coalesce(nullif(btrim(users.raw_user_meta_data ->> 'full_name'), ''), 'Unnamed user'),
    coalesce(users.email, ''),
    activity.last_seen_at,
    coalesce(activity.last_seen_at >= now() - interval '2 minutes', false)
  from auth.users users
  left join public.user_activity activity on activity.user_id = users.id
  order by coalesce(activity.last_seen_at, users.created_at) desc;
end;
$$;

revoke all on function public.get_user_activity_lists() from public, anon;
grant execute on function public.get_user_activity_lists() to authenticated;

-- Allow the requested account if it already exists in Supabase Auth.
insert into public.analytics_admins (user_id)
select id
from auth.users
where lower(email) = lower('ss3007864@gmail.com')
on conflict do nothing;

