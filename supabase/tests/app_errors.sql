begin;
do $$
declare v uuid := (select id from auth.users order by id limit 1);
begin
  begin
    perform set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '', true);
    perform public.report_app_error('abcdefgh1', '3', 'ios', 'x');
    raise exception 'without an account';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub', v::text, true),
          set_config('request.jwt.claims', json_build_object('sub', v)::text, true);
  perform public.report_app_error('test-fingerprint', '3.0.35', 'ios', repeat('x', 5000), repeat('y', 9000), 'Feed');
  perform public.report_app_error('test-fingerprint', '3.0.35', 'ios', 'x');
  assert (select times = 2 and length(message) = 600 and length(stack) = 4000 from public.app_errors where fingerprint = 'test-fingerprint'), 'counted and cut';
  for i in 1..60 loop perform public.report_app_error('test-fingerprint', '3.0.35', 'ios', 'x'); end loop;
  assert (select times <= 40 from public.app_errors where fingerprint = 'test-fingerprint'), 'a flood is stopped';
  assert not has_table_privilege('authenticated', 'public.app_errors', 'select'), 'nobody reads it from the app';
end $$;
select 'app errors ok' as result;
rollback;
