-- The athlete's training unit (kg or lb) for the server-made starter plan.
-- Apps from 3.0.33 send it with the request; for older requests the
-- starter-plan Edge Function falls back to the signup_workout_weight_unit
-- saved in the account metadata, then to lb (the app's default).

alter table public.starter_plans
  add column if not exists weight_unit text not null default '';

alter table public.starter_plans
  drop constraint if exists starter_plans_weight_unit_check;
alter table public.starter_plans
  add constraint starter_plans_weight_unit_check
  check (weight_unit in ('', 'kg', 'lb'));

comment on column public.starter_plans.weight_unit is
  'kg or lb as chosen in the app; empty when an older app made the request.';
