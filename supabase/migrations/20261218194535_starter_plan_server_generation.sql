-- Starter plans are generated on the server by the starter-plan Edge Function,
-- so a plan is finished even when the app is minimized or closed mid-way.
-- pg_cron also rescues plans an older app left stuck in 'generating'.

alter table public.starter_plans
  add column if not exists attempts int not null default 0,
  add column if not exists generation_started_at timestamptz,
  add column if not exists generated_by text not null default '';

comment on column public.starter_plans.attempts is
  'Server generation attempts since the last request; capped by claim_starter_plans.';
comment on column public.starter_plans.generated_by is
  '''server'' when the starter-plan Edge Function produced the plan, else empty.';

-- Claims due plans with SKIP LOCKED: queued requests, and generations that
-- have not been touched for p_stale_seconds (a closed app or a dead run).
create or replace function public.claim_starter_plans(
  p_user_id uuid default null,
  p_batch_size int default 3,
  p_stale_seconds int default 180,
  p_max_attempts int default 3
)
returns setof public.starter_plans
language plpgsql
security definer
set search_path = public
as $$
begin
  return query
  with candidates as (
    select s.user_id
      from public.starter_plans s
     where (p_user_id is null or s.user_id = p_user_id)
       and s.attempts < greatest(1, coalesce(p_max_attempts, 3))
       and (
         s.status = 'requested'
         or (
           s.status = 'generating'
           and s.updated_at < now()
             - make_interval(secs => greatest(60, coalesce(p_stale_seconds, 180)))
         )
       )
     order by s.requested_at
     for update skip locked
     limit greatest(1, least(coalesce(p_batch_size, 3), 10))
  )
  update public.starter_plans s
     set status = 'generating',
         attempts = s.attempts + 1,
         generation_started_at = now(),
         last_error = ''
    from candidates c
   where s.user_id = c.user_id
  returning s.*;
end;
$$;

revoke all on function public.claim_starter_plans(uuid, int, int, int)
  from public, anon, authenticated;
grant execute on function public.claim_starter_plans(uuid, int, int, int)
  to service_role;

-- Apps released before server generation still write the row themselves.
-- A new request from the app restarts the server's attempt budget, and a late
-- failure from a stalled app run must not replace a plan the server finished.
create or replace function public.guard_client_starter_plan_write()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if coalesce(auth.role(), '') <> 'authenticated' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status = 'ready' and new.status = 'failed' then
    return old;
  end if;
  if new.status in ('requested', 'generating') then
    new.attempts := 0;
    new.generated_by := '';
  end if;
  return new;
end;
$$;

drop trigger if exists starter_plans_guard_client_write on public.starter_plans;
create trigger starter_plans_guard_client_write
before insert or update on public.starter_plans
for each row execute function public.guard_client_starter_plan_write();

-- Tells the athlete their plan is ready when the server finished it, which is
-- usually while the app is in the background.
create or replace function public.enqueue_starter_plan_ready_push()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'ready'
     and old.status is distinct from 'ready'
     and new.generated_by = 'server' then
    insert into public.push_queue (
      sender_id,
      recipient_ids,
      title,
      body,
      image_url,
      initial_page,
      parameter_data
    ) values (
      null,
      array[new.user_id],
      'Your GymFeed plan is ready',
      'Your 4-week workout and meal plan is waiting for you.',
      '',
      'trainingHome',
      '{}'::jsonb
    );
  end if;
  return new;
end;
$$;

drop trigger if exists starter_plans_ready_push on public.starter_plans;
create trigger starter_plans_ready_push
after update on public.starter_plans
for each row execute function public.enqueue_starter_plan_ready_push();

-- Wakes the worker only when a plan is due, instead of on every minute.
select cron.unschedule(jobid)
  from cron.job
 where jobname = 'gymfeed-starter-plan-worker';

select cron.schedule(
  'gymfeed-starter-plan-worker',
  '* * * * *',
  $$
    select net.http_post(
      url := 'https://bzinwojowkxavfzilvat.supabase.co/functions/v1/starter-plan',
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := '{"source":"cron"}'::jsonb,
      timeout_milliseconds := 10000
    )
    where exists (
      select 1
        from public.starter_plans s
       where s.attempts < 3
         and (
           s.status = 'requested'
           or (s.status = 'generating' and s.updated_at < now() - interval '180 seconds')
         )
    );
  $$
);

comment on function public.claim_starter_plans(uuid, int, int, int) is
  'Claims due starter plans with SKIP LOCKED for the service-role starter-plan worker.';
