-- Run only in an isolated test database with the migration installed.
begin;
insert into auth.users(id, created_at, email_confirmed_at, raw_user_meta_data, is_anonymous)
values
('10000000-0000-4000-8000-000000000001',now()-interval '1 hour',now(),'{"gymfeed_discovery_source":"tiktok_ad"}',false),
('10000000-0000-4000-8000-000000000002',now()-interval '1 hour',now(),'{"invited_by":"TikTok"}',false),
('10000000-0000-4000-8000-000000000003',now()-interval '1 hour',null,'{"gymfeed_discovery_source":"tiktok_post"}',false);
set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-4000-8000-000000000001';
do $$
declare
  s bigint := floor(extract(epoch from now()))::bigint - 3600;
begin
  assert not public.claim_play_signup_source(auth.uid(),'tiktok_ad',s+1);
  assert not public.claim_play_signup_source(auth.uid(),'tiktok_ad',s-604801);
  begin
    perform public.claim_play_signup_source('10000000-0000-4000-8000-000000000002','tiktok_ad',s);
    raise exception 'Cross-account write allowed';
  exception when insufficient_privilege then null; end;
  begin
    perform public.claim_play_signup_source(auth.uid(),'free_text',s);
    raise exception 'Unknown source allowed';
  exception when invalid_parameter_value then null; end;
  assert public.claim_play_signup_source(auth.uid(),'tiktok_ad',s-604800);
  assert public.claim_play_signup_source(auth.uid(),'meta',s);
end;
$$;
set local request.jwt.claim.sub = '10000000-0000-4000-8000-000000000003';
do $$ begin
  assert not public.claim_play_signup_source(auth.uid(),'tiktok_ad',floor(extract(epoch from now()))::bigint - 3800);
end; $$;
reset role;
do $$ begin
  assert not has_function_privilege('anon','public.claim_play_signup_source(uuid,text,bigint)','execute');
  assert not has_schema_privilege('authenticated','acquisition','usage');
  assert (select count(*)=1 from acquisition.play_signup_sources);
  assert (select play_ad_tag=1 and reported_ad=1 and unique_with_ad_signal=1
    and mentioned_tiktok=1 and confirmed=2 and signups=3 and reported_post=0 from acquisition.tiktok_daily);
end; $$;
delete from auth.users where id='10000000-0000-4000-8000-000000000001';
do $$ begin assert not exists(select 1 from acquisition.play_signup_sources); end; $$;
rollback;
