-- Plans now include meal recipes and exercise guides, so one server run can
-- take up to ~6 minutes. A plan counts as stuck only after 7 minutes without
-- an update, matching STALE_SECONDS in the starter-plan Edge Function and
-- StarterPlanRepository.staleGeneration in the app.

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
           or (s.status = 'generating' and s.updated_at < now() - interval '420 seconds')
         )
    );
  $$
);
