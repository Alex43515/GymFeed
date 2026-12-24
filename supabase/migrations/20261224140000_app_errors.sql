-- Errors of the app, one row per kind of error and version. It holds no
-- account: nobody can see whose phone it was.
create table if not exists public.app_errors (
  fingerprint text not null check (length(fingerprint) between 8 and 64),
  app_version text not null check (length(app_version) <= 40),
  platform text not null check (length(platform) <= 20),
  message text not null check (length(message) <= 600),
  stack text not null default '' check (length(stack) <= 4000),
  screen text not null default '' check (length(screen) <= 120),
  times bigint not null default 1,
  first_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  primary key (fingerprint, app_version, platform)
);
create index if not exists ix_app_errors_last_at on public.app_errors (last_at desc);

-- Only counts how many reports an account sent today, to stop a flood.
create table if not exists public.app_error_limits (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null default current_date,
  sent integer not null default 1,
  primary key (user_id, day)
);

alter table public.app_errors enable row level security;
alter table public.app_error_limits enable row level security;
revoke all on public.app_errors, public.app_error_limits from anon, authenticated;

create or replace function public.report_app_error(
  p_fingerprint text, p_version text, p_platform text,
  p_message text, p_stack text default '', p_screen text default '')
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_sent integer;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  insert into public.app_error_limits as l (user_id) values (v_uid)
  on conflict (user_id, day) do update set sent = l.sent + 1
  returning l.sent into v_sent;
  if v_sent > 40 or length(coalesce(p_fingerprint, '')) not between 8 and 64 then
    return;
  end if;
  -- A flood of invented kinds cannot fill the table.
  if (select count(*) from public.app_errors) >= 5000 and not exists (
       select 1 from public.app_errors e
        where e.fingerprint = p_fingerprint and e.app_version = left(p_version, 40)
          and e.platform = left(p_platform, 20)) then
    return;
  end if;
  insert into public.app_errors as e
    (fingerprint, app_version, platform, message, stack, screen)
  values (p_fingerprint, left(coalesce(p_version, ''), 40), left(coalesce(p_platform, ''), 20),
          left(coalesce(p_message, ''), 600), left(coalesce(p_stack, ''), 4000),
          left(coalesce(p_screen, ''), 120))
  on conflict (fingerprint, app_version, platform) do update
    set times = e.times + 1, last_at = now();
end;
$$;

revoke execute on function public.report_app_error(text, text, text, text, text, text) from public, anon;
grant execute on function public.report_app_error(text, text, text, text, text, text) to authenticated;

do $$
begin
  if exists (select 1 from cron.job where jobname = 'gymfeed-app-errors-cleanup') then
    perform cron.unschedule('gymfeed-app-errors-cleanup');
  end if;
  perform cron.schedule('gymfeed-app-errors-cleanup', '20 3 * * *',
    'delete from public.app_errors where last_at < now() - interval ''90 days''; delete from public.app_error_limits where day < current_date - 7;');
end $$;

notify pgrst, 'reload schema';
