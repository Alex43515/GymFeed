-- Keep store attribution separate from content claims, rewards and self-reports.
create schema if not exists acquisition;
revoke all on schema acquisition from public, anon, authenticated;

create table acquisition.play_signup_sources (
  user_id uuid primary key references auth.users(id) on delete cascade,
  source text not null check (source in ('tiktok_ad','tiktok','meta','referral')),
  claimed_at timestamptz not null default now()
);
alter table acquisition.play_signup_sources enable row level security;
revoke all on acquisition.play_signup_sources from public, anon, authenticated;

-- Client-reported evidence, never used for authorization or rewards.
-- A true result also covers an idempotent retry after a lost response.
create function public.claim_play_signup_source(
  p_user_id uuid, p_source text, p_install_seconds bigint
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_signup bigint;
begin
  if v_uid is null or v_uid is distinct from p_user_id then
    raise exception 'Invalid account' using errcode = '42501';
  end if;
  if p_source is null or p_source not in ('tiktok_ad','tiktok','meta','referral')
      or p_install_seconds is null or p_install_seconds <= 0 then
    raise exception 'Invalid source' using errcode = '22023';
  end if;
  select floor(extract(epoch from u.created_at))::bigint into v_signup
  from auth.users u
  where u.id = v_uid and u.deleted_at is null and not u.is_anonymous
    and u.confirmed_at is not null and u.created_at <= now()
    and u.created_at >= now() - interval '30 days';
  if v_signup is null or p_install_seconds > v_signup
      or p_install_seconds < v_signup - 604800 then
    return false;
  end if;
  insert into acquisition.play_signup_sources(user_id,source)
  values (v_uid,p_source) on conflict (user_id) do nothing;
  return true;
end;
$$;
revoke all on function public.claim_play_signup_source(uuid,text,bigint) from public, anon, authenticated;
grant execute on function public.claim_play_signup_source(uuid,text,bigint) to authenticated;

-- Administrator-only. Group by account creation day, never the claim day.
-- One row per day and source combination, so summing confirmed is safe even
-- when the same account has both a Play label and a survey answer.
create view acquisition.signup_sources_daily with (security_invoker=true) as
with accounts as (
  select (u.created_at at time zone 'Europe/Belgrade')::date as signup_day,
    u.confirmed_at is not null as verified,
    coalesce(p.source,'unknown') as play_source,
    case
      when u.raw_user_meta_data->>'gymfeed_discovery_source' in
        ('tiktok_ad','tiktok_post','instagram_ad','instagram_post','friend','store','search','other')
        then u.raw_user_meta_data->>'gymfeed_discovery_source'
      when lower(trim(u.raw_user_meta_data->>'invited_by')) in ('tiktok','tik tok','tik-tok')
        then 'tiktok_mentioned'
      else 'unknown'
    end as reported_source
  from auth.users u
  left join acquisition.play_signup_sources p on p.user_id = u.id
  where u.deleted_at is null and not u.is_anonymous
)
select signup_day, play_source, reported_source,
       count(*) as accounts, count(*) filter (where verified) as confirmed
from accounts
group by signup_day, play_source, reported_source;
revoke all on acquisition.signup_sources_daily from public, anon, authenticated;

create view acquisition.tiktok_daily with (security_invoker=true) as
select signup_day,
  sum(accounts)::bigint as signups,
  sum(confirmed)::bigint as confirmed,
  sum(case when play_source = 'tiktok_ad' then confirmed else 0 end)::bigint as play_ad_tag,
  sum(case when play_source = 'tiktok' then confirmed else 0 end)::bigint as play_tiktok_unspecified,
  sum(case when reported_source = 'tiktok_ad' then confirmed else 0 end)::bigint as reported_ad,
  sum(case when reported_source = 'tiktok_post' then confirmed else 0 end)::bigint as reported_post,
  sum(case when reported_source = 'tiktok_mentioned' then confirmed else 0 end)::bigint as mentioned_tiktok,
  sum(case when play_source = 'tiktok_ad' or reported_source = 'tiktok_ad'
      then confirmed else 0 end)::bigint as unique_with_ad_signal,
  sum(case when play_source = 'unknown' and reported_source = 'unknown'
      then confirmed else 0 end)::bigint as no_source
from acquisition.signup_sources_daily
group by signup_day
order by signup_day desc;
revoke all on acquisition.tiktok_daily from public, anon, authenticated;
