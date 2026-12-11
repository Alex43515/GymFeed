-- Only opted-in accounts participate. The calendar snapshot contains dates and
-- coarse Train status, without the workout, sets or meal data.
create table public.gymfeed_reminder_settings (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  device_key text not null,
  device_token text not null,
  tz text not null,
  locale text not null check (locale in ('en', 'sr')),
  workout boolean not null default false,
  meal boolean not null default false,
  coach boolean not null default false,
  events boolean not null default false,
  starter_plan boolean not null default false,
  workout_minute integer not null default 1140 check (workout_minute between 480 and 1259),
  coach_days integer[] not null default '{}' check (coach_days <@ array[1,2,3,4,5,6,7]),
  calendar jsonb not null default '{}',
  calendar_at timestamptz,
  plan_view_until timestamptz,
  plan_seen boolean not null default false
);

create table public.gymfeed_reminder_log (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null,
  dedupe_key text not null,
  habit_date date,
  created_at timestamptz not null default now(),
  unique (user_id, kind, dedupe_key)
);
create unique index gymfeed_one_habit_per_day
  on public.gymfeed_reminder_log (user_id, habit_date) where habit_date is not null;

alter table public.gymfeed_reminder_settings enable row level security;
alter table public.gymfeed_reminder_log enable row level security;
revoke all on public.gymfeed_reminder_settings, public.gymfeed_reminder_log from public, anon, authenticated;
grant select (user_id, workout, meal, coach, events, starter_plan, workout_minute, coach_days)
  on public.gymfeed_reminder_settings to authenticated;
create policy own_reminder_settings on public.gymfeed_reminder_settings
  for select to authenticated using (user_id = (select auth.uid()));

alter table public.push_queue add column reminder_expires_at timestamptz,
  add column reminder_send_after timestamptz,
  add column reminder_claimed_at timestamptz;
alter table public.starter_plans add column reminder_seen_at timestamptz;

create function public.sync_gymfeed_reminders(
  p_device text, p_token text, p_zone text, p_locale text, p_calendar jsonb,
  p_preferences jsonb default null
) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  days integer[];
begin
  if uid is null then raise exception 'Authentication required'; end if;
  if p_device is null or p_device !~ '^[a-f0-9]{32}$'
    or p_locale is null or p_locale not in ('en','sr')
    or p_calendar is null or jsonb_typeof(p_calendar) <> 'object'
    or octet_length(p_calendar::text) > 4096
    or not exists (select from pg_catalog.pg_timezone_names where name = p_zone)
  then raise exception 'Invalid reminder data'; end if;
  if not exists (select from public.fcm_tokens where user_id = uid and token = p_token)
  then return false; end if;

  if p_preferences is null then
    update public.gymfeed_reminder_settings
       set tz=p_zone, locale=p_locale, device_token=p_token,
           calendar=p_calendar, calendar_at=now()
     where user_id=uid and device_key=p_device;
    return found;
  end if;
  select array(select distinct value::integer
    from jsonb_array_elements_text(coalesce(p_preferences->'coach_days','[]'))) into days;
  if cardinality(days) > 7 or not (days <@ array[1,2,3,4,5,6,7])
  then raise exception 'Invalid reminder days'; end if;
  insert into public.gymfeed_reminder_settings (
    user_id, device_key, device_token, tz, locale, calendar, calendar_at,
    workout, meal, coach, events, starter_plan, workout_minute, coach_days
  ) values (
    uid, p_device, p_token, p_zone, p_locale, p_calendar, now(),
    coalesce((p_preferences->>'workout')::boolean,false),
    coalesce((p_preferences->>'meal')::boolean,false),
    coalesce((p_preferences->>'coach')::boolean,false),
    coalesce((p_preferences->>'events')::boolean,false),
    coalesce((p_preferences->>'starter_plan')::boolean,false),
    coalesce((p_preferences->>'workout_minute')::integer,1140), days
  ) on conflict (user_id) do update set
    device_key=excluded.device_key, device_token=excluded.device_token,
    tz=excluded.tz, locale=excluded.locale, calendar=excluded.calendar,
    calendar_at=excluded.calendar_at, workout=excluded.workout, meal=excluded.meal,
    coach=excluded.coach, events=excluded.events, starter_plan=excluded.starter_plan,
    workout_minute=excluded.workout_minute, coach_days=excluded.coach_days;
  return true;
end;
$$;

-- A foregrounded plan screen renews a short lease. A successfully rendered
-- plan permanently suppresses the matching one-time ready message.
create function public.set_gymfeed_plan_view(p_visible boolean, p_seen boolean)
returns void language sql security definer set search_path = ''
as $$
  update public.gymfeed_reminder_settings
     set plan_view_until = case when p_visible then now() + interval '2 minutes' end,
         plan_seen = plan_seen or coalesce(p_seen,false)
   where user_id = (select auth.uid());
  update public.starter_plans set reminder_seen_at = now()
   where user_id = (select auth.uid()) and status='ready'
     and reminder_seen_at is null and p_seen;
$$;

create function public.detach_gymfeed_reminder_device(p_device text)
returns void language sql security definer set search_path = ''
as $$
  update public.gymfeed_reminder_settings set device_token='', calendar_at=null
   where user_id=(select auth.uid()) and device_key=p_device;
$$;

create function public.disable_gymfeed_reminders()
returns void language sql security definer set search_path = ''
as $$
  update public.gymfeed_reminder_settings set workout=false, meal=false, coach=false,
    events=false, starter_plan=false, calendar='{}', calendar_at=null
  where user_id=(select auth.uid());
$$;

create function public.gymfeed_meal_logged(p_user uuid, p_day date, p_tz text)
returns boolean language sql stable set search_path = ''
as $$
  select exists (select from public.meal_scans where user_id=p_user
     and scanned_on >= p_day::timestamp at time zone p_tz
     and scanned_on < (p_day+1)::timestamp at time zone p_tz);
$$;

create function public.enqueue_gymfeed_reminder(
  p_user uuid, p_kind text, p_key text, p_habit_date date, p_after timestamptz,
  p_expiry timestamptz, p_body text, p_page text, p_data jsonb
) returns void language plpgsql set search_path = ''
as $$
declare log_id uuid;
begin
  if p_after >= p_expiry then return; end if;
  insert into public.gymfeed_reminder_log(user_id,kind,dedupe_key,habit_date)
  values (p_user,p_kind,p_key,p_habit_date) on conflict do nothing returning id into log_id;
  if log_id is null then return; end if;
  insert into public.push_queue (
    recipient_ids,title,body,initial_page,parameter_data,source_kind,source_id,
    reminder_send_after,reminder_expires_at
  ) values (
    array[p_user],'GymFeed',p_body,p_page,p_data,p_kind,log_id,p_after,p_expiry
  );
end;
$$;

create function public.queue_gymfeed_reminders(p_now timestamptz default now())
returns void language plpgsql set search_path = ''
as $$
declare
  r record;
  local_day date;
  minute_of_day integer;
  calendar_day jsonb;
  state text;
  kind text;
  start_minute integer;
  expires timestamptz;
  sr boolean;
begin
  if not pg_try_advisory_xact_lock(751602491) then return; end if;

  for r in
    select s.*, p_now at time zone s.tz as local_time
      from public.gymfeed_reminder_settings s
     where (s.workout or s.meal or s.coach)
       and exists (select from public.fcm_tokens f where f.user_id=s.user_id and f.token=s.device_token)
  loop
    local_day := r.local_time::date;
    minute_of_day := extract(hour from r.local_time)*60+extract(minute from r.local_time);
    if minute_of_day < 480 or minute_of_day >= 1260 then continue; end if;
    if exists (select from public.gymfeed_reminder_log l where l.user_id=r.user_id
               and l.habit_date=local_day) or
       (select count(*) from public.gymfeed_reminder_log l where l.user_id=r.user_id
         and l.habit_date between local_day-6 and local_day) >= 3 then continue; end if;

    calendar_day := case when r.calendar_at > p_now - interval '36 hours' then r.calendar->local_day::text end;
    state := calendar_day->>'state';
    if state='active' and calendar_day->>'routine' is not null
      and r.calendar_at < p_now-interval '2 hours' then
      state := 'pending';
    end if;
    sr := r.locale='sr';
    kind := null;
    start_minute := null;
    if r.workout and state='pending' and minute_of_day between r.workout_minute and r.workout_minute+14 then
      kind := 'habit_workout'; start_minute := r.workout_minute;
    elsif r.coach and state='free' and minute_of_day between 960 and 974
       and extract(isodow from local_day)::integer=any(r.coach_days) then
      kind := 'habit_coach'; start_minute := 960;
    elsif r.meal and minute_of_day between 1170 and 1184
      and coalesce(state,'') <> 'active'
      and not (r.workout and coalesce(state,'')='pending' and r.workout_minute>=1170)
      and not public.gymfeed_meal_logged(r.user_id,local_day,r.tz) then
      kind := 'habit_meal'; start_minute := 1170;
    end if;
    if kind is null then continue; end if;
    expires := (local_day::timestamp + make_interval(mins => least(1260,start_minute+45))) at time zone r.tz;
    perform public.enqueue_gymfeed_reminder(
      r.user_id,kind,local_day::text,local_day,p_now,expires,
      case kind
        when 'habit_workout' then case when sr then 'Današnji trening je još otvoren u Train-u.' else 'Today’s workout is still open in Train.' end
        when 'habit_coach' then case when sr then 'Želiš ideju za današnji trening? AI Coach može da pomogne.' else 'Want an idea for today’s workout? AI Coach can help.' end
        else case when sr then 'Ako želiš, zabeleži obrok u dnevniku.' else 'If you’d like, add a meal to today’s diary.' end
      end,
      case kind when 'habit_workout' then 'trainingHome' when 'habit_coach' then 'coachTrainer' else 'nutritionDiary' end,
      jsonb_strip_nulls(jsonb_build_object('date',local_day,'routineId',calendar_day->>'routine','suggestWorkout',kind='habit_coach'))
    );
  end loop;

  for r in
    select s.user_id,s.locale,s.tz,t.id,t.starts_at
      from public.user_trainings t
      join public.training_participants p on p.training_id=t.id
      join public.gymfeed_reminder_settings s on s.user_id=p.user_id and s.events
     where t.starts_at > p_now + interval '45 minutes'
       and t.starts_at <= p_now + interval '60 minutes'
       and (p_now at time zone s.tz)::time >= time '08:00'
       and (p_now at time zone s.tz)::time < time '21:00'
       and exists (select from public.fcm_tokens f where f.user_id=s.user_id and f.token=s.device_token)
  loop
    perform public.enqueue_gymfeed_reminder(
      r.user_id,'event_reminder',r.id::text||':'||extract(epoch from r.starts_at)::text,null,
      p_now,least(r.starts_at-interval '10 minutes',
        (((p_now at time zone r.tz)::date + time '21:00') at time zone r.tz)),
      case when r.locale='sr' then 'Događaj na koji si se prijavio uskoro počinje.' else 'An event you joined is starting soon.' end,
      'coachEvents',jsonb_build_object('eventId',r.id,'startsAt',r.starts_at)
    );
  end loop;

  for r in
    select s.user_id,s.locale,s.tz,p.generated_at from public.starter_plans p
      join public.gymfeed_reminder_settings s on s.user_id=p.user_id and s.starter_plan
     where p.status='ready' and p.generated_at >= p_now-interval '1 day'
       and p.reminder_seen_at is null
       and not s.plan_seen and coalesce(s.plan_view_until,'-infinity') < p_now
       and (p_now at time zone s.tz)::time >= time '08:00'
       and (p_now at time zone s.tz)::time < time '21:00'
       and exists (select from public.fcm_tokens f where f.user_id=s.user_id and f.token=s.device_token)
  loop
    perform public.enqueue_gymfeed_reminder(
      r.user_id,'plan_ready','starter',null,p_now,least(r.generated_at+interval '1 day',
        (((p_now at time zone r.tz)::date + time '21:00') at time zone r.tz)),
      case when r.locale='sr' then 'Tvoj početni plan je spreman.' else 'Your starter plan is ready.' end,
      'starterPlanReady','{}'
    );
  end loop;
end;
$$;

-- BEFORE DELETE still sees the participants who will be removed by cascade.
create function public.queue_gymfeed_event_change() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  r record;
  kind text;
  local_now timestamp;
  deliver_at timestamptz;
  event_data jsonb;
  expires timestamptz;
begin
  if old.starts_at is null or old.starts_at <= now() then
    if tg_op='DELETE' then return old; end if;
    return new;
  end if;
  if tg_op='DELETE' then
    kind := 'event_cancelled';
    expires := old.starts_at;
    event_data := '{}'::jsonb;
  else
    if (new.starts_at,new.location_lat,new.location_lng)
      is not distinct from (old.starts_at,old.location_lat,old.location_lng) then return new; end if;
    kind := 'event_changed';
    expires := coalesce(least(old.starts_at,new.starts_at),old.starts_at);
    event_data := jsonb_build_object('startsAt',new.starts_at,'lat',new.location_lat,'lng',new.location_lng);
  end if;
  for r in
    select s.user_id,s.locale,s.tz from public.training_participants p
    join public.gymfeed_reminder_settings s on s.user_id=p.user_id and s.events
    where p.training_id=old.id and p.user_id<>old.user_id
      and exists (select from public.fcm_tokens f where f.user_id=s.user_id and f.token=s.device_token)
  loop
    local_now := now() at time zone r.tz;
    deliver_at := case when local_now::time < time '08:00'
      then (local_now::date + time '08:00') at time zone r.tz
      when local_now::time >= time '21:00'
      then ((local_now::date+1) + time '08:00') at time zone r.tz else now() end;
    expires := least(expires,(((deliver_at at time zone r.tz)::date + time '21:00') at time zone r.tz));
    perform public.enqueue_gymfeed_reminder(
      r.user_id,kind,old.id::text||':'||txid_current()::text,null,deliver_at,expires,
      case when kind='event_cancelled'
        then case when r.locale='sr' then 'Događaj na koji si se prijavio je otkazan.' else 'An event you joined was cancelled.' end
        else case when r.locale='sr' then 'Promenjeni su detalji događaja na koji si se prijavio.' else 'An event you joined has updated details.' end end,
      'coachEvents',event_data||jsonb_build_object('eventId',old.id)
    );
  end loop;
  if tg_op='DELETE' then return old; end if;
  return new;
end;
$$;
create trigger gymfeed_event_reminder_change before update of starts_at,location_lat,location_lng
  or delete on public.user_trainings for each row execute function public.queue_gymfeed_event_change();

-- Resolve the one current device just before delivery and recheck changes made
-- since enqueue, including Finish, newly logged meals, leave, and opt-out.
create function public.gymfeed_reminder_delivery_token(p_job uuid)
returns text language sql stable set search_path = ''
as $$
  select s.device_token
    from public.push_queue q
    join public.gymfeed_reminder_settings s on s.user_id=q.recipient_ids[1]
   where q.id=p_job and q.status='processing' and q.reminder_expires_at > now()
     and (now() at time zone s.tz)::time >= time '08:00'
     and (now() at time zone s.tz)::time < time '21:00'
     and exists (select from public.fcm_tokens f where f.user_id=s.user_id and f.token=s.device_token)
     and case q.source_kind
       when 'habit_workout' then s.workout
         and (s.calendar->(q.parameter_data->>'date')->>'state'='pending' or
           (s.calendar->(q.parameter_data->>'date')->>'state'='active'
            and s.calendar->(q.parameter_data->>'date')->>'routine' is not null
            and s.calendar_at < now()-interval '2 hours'))
       when 'habit_coach' then s.coach and s.calendar->(q.parameter_data->>'date')->>'state'='free'
         and extract(isodow from (q.parameter_data->>'date')::date)::integer=any(s.coach_days)
       when 'habit_meal' then s.meal and not public.gymfeed_meal_logged(
         s.user_id,(q.parameter_data->>'date')::date,s.tz)
       when 'plan_ready' then s.starter_plan and not s.plan_seen
         and coalesce(s.plan_view_until,'-infinity') < now()
         and exists (select from public.starter_plans p where p.user_id=s.user_id
           and p.status='ready' and p.reminder_seen_at is null)
       when 'event_cancelled' then s.events
       when 'event_reminder' then s.events and exists (
         select from public.training_participants p join public.user_trainings t on t.id=p.training_id
          where p.user_id=s.user_id and t.id=(q.parameter_data->>'eventId')::uuid
            and t.starts_at=(q.parameter_data->>'startsAt')::timestamptz
       )
       when 'event_changed' then s.events and exists (
         select from public.training_participants p join public.user_trainings t on t.id=p.training_id
          where p.user_id=s.user_id and t.id=(q.parameter_data->>'eventId')::uuid
            and (t.starts_at,t.location_lat,t.location_lng) is not distinct from
             ((q.parameter_data->>'startsAt')::timestamptz,(q.parameter_data->>'lat')::float8,(q.parameter_data->>'lng')::float8)
       )
       else false end;
$$;

create or replace function public.claim_push_notifications(p_batch_size integer default 25)
returns setof public.push_queue
language plpgsql security definer set search_path = ''
as $$
begin
  update public.push_queue set status='failed',error='Reminder expired',processed_at=now()
   where reminder_expires_at <= now() and status in ('queued','processing');
  return query
  with candidates as (
    select q.id from public.push_queue q
     where (q.status='queued' or (q.status='processing' and q.reminder_claimed_at < now()-interval '5 minutes'))
       and (q.reminder_send_after is null or q.reminder_send_after <= now())
       and (q.reminder_expires_at is null or q.reminder_expires_at > now())
     order by (q.reminder_expires_at is not null),q.created_at
     for update skip locked limit greatest(1,least(coalesce(p_batch_size,25),100))
  )
  update public.push_queue q set status='processing',error=null,
    reminder_claimed_at=case when q.reminder_expires_at is not null then now() end
   from candidates c where q.id=c.id returning q.*;
end;
$$;
create index gymfeed_reminder_queue_expiry on public.push_queue(reminder_expires_at)
  where status in ('queued','processing') and reminder_expires_at is not null;

revoke all on function public.sync_gymfeed_reminders(text,text,text,text,jsonb,jsonb),
  public.set_gymfeed_plan_view(boolean,boolean), public.detach_gymfeed_reminder_device(text),
  public.disable_gymfeed_reminders()
  from public, anon, authenticated;
grant execute on function public.sync_gymfeed_reminders(text,text,text,text,jsonb,jsonb),
  public.set_gymfeed_plan_view(boolean,boolean), public.detach_gymfeed_reminder_device(text),
  public.disable_gymfeed_reminders()
  to authenticated;
revoke all on function public.gymfeed_meal_logged(uuid,date,text),
  public.enqueue_gymfeed_reminder(uuid,text,text,date,timestamptz,timestamptz,text,text,jsonb),
  public.queue_gymfeed_reminders(timestamptz), public.queue_gymfeed_event_change(),
  public.gymfeed_reminder_delivery_token(uuid), public.claim_push_notifications(integer)
  from public, anon, authenticated;
grant execute on function public.gymfeed_reminder_delivery_token(uuid),
  public.claim_push_notifications(integer) to service_role;

select cron.schedule('gymfeed-opt-in-reminders','* * * * *',
  $$select public.queue_gymfeed_reminders();$$);
