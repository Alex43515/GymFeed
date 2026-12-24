-- Run as postgres after the migrations. All fixtures are rolled back.
begin;

create temporary table f as
select (select id from public.profiles order by id limit 1) as owner_id,
       (select id from public.profiles order by id offset 1 limit 1) as other_id,
       gen_random_uuid() as post, gen_random_uuid() as asset, gen_random_uuid() as foreign_asset;
grant select on f to authenticated;

do $$ begin assert (select other_id is not null from f), 'Two existing profiles are required'; end $$;

insert into public.posts (id, user_id, legacy_photo_url) select post, owner_id, 'https://example.com/1.jpg' from f;
insert into public.media_assets (id, owner_id, kind, provider, status)
select asset, owner_id, 'video'::media_kind, 'bunny_stream'::media_provider, 'ready'::media_status from f
union all select foreign_asset, other_id, 'video', 'bunny_stream', 'ready' from f;

create function pg_temp.refused(p_sql text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return true;
end $$;

select set_config('request.jwt.claim.sub', owner_id::text, true),
       set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated')::text, true) from f;
set local role authenticated;

do $$
declare p uuid; a uuid; b uuid;
begin
  select post, asset, foreign_asset into p, a, b from f;
  perform public.set_post_media(p, jsonb_build_array(
    jsonb_build_object('photo_url', 'https://example.com/2.jpg', 'width', 1440, 'height', 1800),
    jsonb_build_object('video_url', 'https://example.com/3.m3u8', 'video_asset_id', a)));
  assert (select array_agg(photo_url || video_url order by position)
            = array['https://example.com/2.jpg', 'https://example.com/3.m3u8']
            from public.post_media where post_id = p), 'Kept in order';

  -- A refused change leaves the old ones.
  assert pg_temp.refused(format('select public.set_post_media(%L, %L)', p,
    '[{"photo_url":"https://example.com/9.jpg"},{"photo_url":"javascript:alert(1)"}]')), 'Only https';
  assert pg_temp.refused(format('select public.set_post_media(%L, %L)', p, '[{}]')), 'Something in each';
  assert pg_temp.refused(format('select public.set_post_media(%L, %L)', p,
    (select jsonb_agg(jsonb_build_object('photo_url', 'https://example.com/x.jpg')) from generate_series(1, 10)))), 'At most 10';
  assert pg_temp.refused(format('select public.set_post_media(%L, %L)', p,
    jsonb_build_array(jsonb_build_object('video_url', 'https://example.com/v.m3u8', 'video_asset_id', b)))), 'Only own videos';
  assert (select count(*) = 2 from public.post_media where post_id = p), 'Nothing lost';

  -- Only through the function.
  assert pg_temp.refused(format('delete from public.post_media where post_id = %L', p)), 'No direct delete';
  assert pg_temp.refused(format('insert into public.post_media (post_id, position, photo_url) values (%L, 3, %L)', p, 'https://example.com/z.jpg')), 'No direct insert';
end $$;

reset role;
select set_config('request.jwt.claim.sub', other_id::text, true),
       set_config('request.jwt.claims', json_build_object('sub', other_id, 'role', 'authenticated')::text, true) from f;
set local role authenticated;
do $$ begin
  assert pg_temp.refused(format('select public.set_post_media(%L, %L)', (select post from f), '[]')), 'Not a stranger''s post';
end $$;

reset role;
delete from public.posts where id = (select post from f);
do $$ begin
  assert not exists (select 1 from public.post_media where post_id = (select post from f)), 'Deleted with its post';
end $$;

select 'post media tests passed' as result;
rollback;
