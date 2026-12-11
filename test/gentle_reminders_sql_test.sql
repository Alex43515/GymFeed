-- Run with psql -v ON_ERROR_STOP=1 -f test/gentle_reminders_sql_test.sql
-- against a disposable, empty database. No network or production users.
begin;
create schema if not exists auth;
create function auth.uid() returns uuid language sql stable as
$$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create schema cron;
create function cron.schedule(text,text,text) returns bigint language sql as $$select 1::bigint$$;
create table profiles(id uuid primary key);
create table fcm_tokens(user_id uuid references profiles, token text);
create table starter_plans(user_id uuid primary key references profiles, status text, generated_at timestamptz);
create table user_trainings(id uuid primary key, user_id uuid references profiles,
  starts_at timestamptz, location_lat double precision, location_lng double precision);
create table training_participants(training_id uuid references user_trainings on delete cascade,
  user_id uuid references profiles);
create table meal_scans(user_id uuid references profiles, scanned_on timestamptz);
create table push_queue(id uuid primary key default gen_random_uuid(), recipient_ids uuid[], title text, body text,
  initial_page text, parameter_data jsonb, source_kind text, source_id uuid, status text default 'queued',
  created_at timestamptz default now(), processed_at timestamptz, error text);
\ir ../supabase/migrations/20261211193839_gentle_push_reminders.sql

do $$
declare
  u constant uuid := '10000000-0000-0000-0000-000000000001';
  v constant uuid := '10000000-0000-0000-0000-000000000002';
  event_id constant uuid := '10000000-0000-0000-0000-000000000003';
  day0 date := (now() at time zone 'Europe/Belgrade')::date;
  evening timestamptz := (day0+time '19:00') at time zone 'Europe/Belgrade';
  event_time timestamptz := (day0+time '20:00') at time zone 'Europe/Belgrade';
  token_zone text;
begin
  insert into profiles values (u),(v);
  insert into fcm_tokens values (u,'token-u'),(v,'token-v');
  perform set_config('request.jwt.claim.sub',u::text,true);
  if public.sync_gymfeed_reminders(repeat('a',32),'token-v','Europe/Belgrade','sr','{}','{}')
    then raise exception 'Accepted another user’s device'; end if;
  perform public.sync_gymfeed_reminders(repeat('a',32),'token-u','Europe/Belgrade','sr',
    jsonb_build_object(day0,jsonb_build_object('state','pending','routine','test')),
    '{"workout":true,"meal":true,"coach":true,"events":true,"starter_plan":true,"coach_days":[1,2,3,4,5,6,7]}');
  insert into user_trainings values (event_id,v,event_time,1,2);
  insert into training_participants values (event_id,u);
  insert into starter_plans values (u,'ready',evening-interval '2 hours');
  perform public.set_gymfeed_plan_view(true,true);
  perform public.queue_gymfeed_reminders(evening);
  perform public.queue_gymfeed_reminders(evening+interval '1 minute');
  perform public.queue_gymfeed_reminders(evening+interval '30 minutes');
  if (select count(*) from push_queue where source_kind='habit_workout') <> 1
    then raise exception 'Expected exactly one workout reminder'; end if;
  if (select count(*) from push_queue where source_kind='event_reminder') <> 1
    then raise exception 'Expected exactly one joined event reminder'; end if;
  if exists (select from push_queue where source_kind in ('plan_ready','habit_meal'))
    then raise exception 'Seen plan or second habit was queued'; end if;
  if exists (select from push_queue where not u=any(recipient_ids))
    then raise exception 'Queued a reminder for a user who never opted in'; end if;

  truncate push_queue, gymfeed_reminder_log;
  update gymfeed_reminder_settings set calendar_at=evening,
    calendar=jsonb_build_object(day0,jsonb_build_object('state','done'));
  insert into meal_scans values (u,evening-interval '7 hours');
  perform public.queue_gymfeed_reminders(evening+interval '30 minutes');
  if exists (select from push_queue) then raise exception 'Reminded after Finish or a logged meal'; end if;
  delete from meal_scans;
  insert into gymfeed_reminder_log(user_id,kind,dedupe_key,habit_date)
    select u,'habit_meal',(day0-n)::text,day0-n from generate_series(1,3) n;
  perform public.queue_gymfeed_reminders(evening+interval '30 minutes');
  if exists (select from push_queue) then raise exception 'Exceeded three habits per seven days'; end if;

  truncate gymfeed_reminder_log;
  update gymfeed_reminder_settings set calendar_at=evening,
    calendar=jsonb_build_object(day0,jsonb_build_object('state','rest'));
  perform public.queue_gymfeed_reminders(evening-interval '3 hours');
  if exists (select from push_queue) then raise exception 'Suggested a workout on a rest day'; end if;
  update gymfeed_reminder_settings set calendar=jsonb_build_object(day0,jsonb_build_object('state','free'));
  perform public.queue_gymfeed_reminders(evening-interval '3 hours');
  if (select count(*) from push_queue where source_kind='habit_coach') <> 1
    then raise exception 'Expected opt-in Coach suggestion on a selected workout day'; end if;

  truncate push_queue, gymfeed_reminder_log;
  delete from training_participants;
  perform public.queue_gymfeed_reminders(evening);
  if exists (select from push_queue) then raise exception 'Reminded after leaving an event'; end if;

  update gymfeed_reminder_settings set plan_seen=false, plan_view_until=null;
  update starter_plans set reminder_seen_at=null;
  perform public.queue_gymfeed_reminders(evening);
  perform public.queue_gymfeed_reminders(evening+interval '1 minute');
  if (select count(*) from push_queue where source_kind='plan_ready') <> 1
    then raise exception 'Expected one push for an unseen ready plan'; end if;
  truncate push_queue, gymfeed_reminder_log;
  perform public.queue_gymfeed_reminders(evening+interval '2 hours 30 minutes');
  if exists (select from push_queue) then raise exception 'Queued during quiet hours'; end if;

  select name into token_zone from pg_timezone_names
    where name like 'Etc/%' and (now() at time zone name)::time between time '10:00' and time '16:00' limit 1;
  update gymfeed_reminder_settings set tz=coalesce(token_zone,'UTC');
  update user_trainings set starts_at=now()+interval '1 day' where id=event_id;
  insert into training_participants values(event_id,u);
  update user_trainings set starts_at=now()+interval '2 days' where id=event_id;
  delete from user_trainings where id=event_id;
  if (select count(*) from push_queue where source_kind in ('event_changed','event_cancelled')) <> 2
    then raise exception 'Expected a change and a cancellation for joined participants'; end if;
  truncate push_queue, gymfeed_reminder_log;
  insert into push_queue(recipient_ids,source_kind,parameter_data,status,
    reminder_send_after,reminder_expires_at)
    values (array[u],'habit_workout',jsonb_build_object('date',day0),'processing',now(),now()+interval '10 minutes');
  update gymfeed_reminder_settings set calendar=jsonb_build_object(day0,jsonb_build_object('state','done'));
  if exists (select from push_queue q where public.gymfeed_reminder_delivery_token(q.id) is not null)
    then raise exception 'Delivered an already finished workout'; end if;
  update gymfeed_reminder_settings set calendar=jsonb_build_object(day0,jsonb_build_object('state','pending'));
  if not exists (select from push_queue q where public.gymfeed_reminder_delivery_token(q.id)='token-u')
    then raise exception 'Did not resolve the opted-in device'; end if;
  perform public.disable_gymfeed_reminders();
  if exists (select from push_queue q where public.gymfeed_reminder_delivery_token(q.id) is not null)
    then raise exception 'Delivered after opt-out'; end if;
  if has_function_privilege('authenticated','public.queue_gymfeed_reminders(timestamptz)','EXECUTE')
     or has_function_privilege('anon','public.sync_gymfeed_reminders(text,text,text,text,jsonb,jsonb)','EXECUTE')
    then raise exception 'Excess reminder privileges'; end if;
end;
$$;
rollback;
