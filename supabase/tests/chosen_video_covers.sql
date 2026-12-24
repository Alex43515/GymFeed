-- Run as postgres after the migrations. All fixtures are rolled back.
begin;
do $$
declare v_owner uuid; v_asset uuid := gen_random_uuid(); v_chosen uuid := gen_random_uuid(); v_plain uuid := gen_random_uuid();
begin
  select id into v_owner from public.profiles order by id limit 1;
  insert into public.media_assets (id, owner_id, kind, provider, status, thumbnail_url)
  values (v_asset, v_owner, 'video', 'bunny_stream', 'ready', 'https://example.com/auto.jpg');
  insert into public.posts (id, user_id, video_asset_id, video_thumbnail) values
    (v_chosen, v_owner, v_asset, 'https://example.com/chosen.jpg'), (v_plain, v_owner, v_asset, '');
  perform set_config('request.jwt.claim.sub', v_owner::text, true);
  assert (select video_thumbnail from public.feed_page(0, 50) where post_id = v_chosen) = 'https://example.com/chosen.jpg', 'Chosen cover';
  assert (select video_thumbnail from public.feed_page(0, 50) where post_id = v_plain) = 'https://example.com/auto.jpg', 'Automatic cover';
end $$;
select 'cover tests passed' as result;
rollback;
