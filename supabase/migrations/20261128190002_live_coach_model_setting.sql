-- Additive configuration for the Android internal Live Coach trial.
alter table public.ai_model_settings
  drop constraint ai_model_settings_feature_check;
alter table public.ai_model_settings
  add constraint ai_model_settings_feature_check check (feature in (
    'ai_coach', 'equipment_scan', 'body_scan', 'food_scan', 'starter_plan', 'live_coach'
  ));
insert into public.ai_model_settings (feature, model)
values ('live_coach', 'gpt-6-luna') on conflict (feature) do nothing;
