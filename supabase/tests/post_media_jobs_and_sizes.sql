-- Run as postgres after the migrations. All fixtures are rolled back.
begin;

create temporary table f as
select id as owner_id, gen_random_uuid() as old_pending, gen_random_uuid() as new_pending,
       gen_random_uuid() as stuck, gen_random_uuid() as busy, gen_random_uuid() as ready,
       gen_random_uuid() as photo_post, gen_random_uuid() as video_post, gen_random_uuid() as plain_post
from public.profiles order by id limit 1;

do $$ begin assert (select count(*) = 1 from f), 'One existing profile is required'; end $$;

insert into public.media_assets (id, owner_id, kind, provider, status, created_at, updated_at, width, height)
select old_pending, owner_id, 'video'::media_kind, 'bunny_stream'::media_provider, 'pending'::media_status, now() - interval '2 days', now() - interval '2 days', null::int, null::int from f
union all select new_pending, owner_id, 'video', 'bunny_stream', 'uploading', now(), now(), null, null from f
union all select stuck, owner_id, 'video', 'bunny_stream', 'processing', now() - interval '2 hours', now() - interval '1 hour', null, null from f
union all select busy, owner_id, 'video', 'bunny_stream', 'processing', now() - interval '2 hours', now(), null, null from f
union all select ready, owner_id, 'video', 'bunny_stream', 'ready', now() - interval '9 days', now() - interval '9 days', 1080, 1920 from f;

-- Run the exact commands pg_cron runs.
do $$
declare job record; n int := 0;
begin
  for job in select command from cron.job where jobname in ('gymfeed-media-gc', 'gymfeed-media-reconcile') loop
    execute job.command; n := n + 1;
  end loop;
  assert n = 2, 'Both media jobs must be scheduled';
  assert (select status = 'failed' from public.media_assets where id = (select old_pending from f)), 'Abandoned upload must be failed';
  assert (select status = 'uploading' from public.media_assets where id = (select new_pending from f)), 'Running upload must be kept';
  assert (select status = 'failed' from public.media_assets where id = (select stuck from f)), 'Stuck encoding must be failed';
  assert (select status = 'processing' from public.media_assets where id = (select busy from f)), 'Active encoding must be kept';
  assert (select status = 'ready' from public.media_assets where id = (select ready from f)), 'Finished video must be kept';
  -- A late Bunny callback still wins, and the change time follows.
  update public.media_assets set status = 'ready' where id = (select stuck from f);
  assert (select status = 'ready' and updated_at >= now() from public.media_assets where id = (select stuck from f)), 'updated_at must follow updates';
end $$;

insert into public.posts (id, user_id, legacy_photo_url, media_width, media_height)
select photo_post, owner_id, 'https://example.com/a.jpg', 1440, 1800 from f;
insert into public.posts (id, user_id, video_asset_id) select video_post, owner_id, ready from f;
insert into public.posts (id, user_id, legacy_photo_url) select plain_post, owner_id, 'https://example.com/b.jpg' from f;

do $$
declare ids uuid[];
begin
  select array[photo_post, video_post, plain_post] into ids from f;
  assert (select count(*) = 2 from public.post_media_sizes(ids)), 'Only known sizes are returned';
  assert (select width = 1440 and height = 1800 from public.post_media_sizes(ids) where post_id = ids[1]), 'Stored size';
  assert (select width = 1080 and height = 1920 from public.post_media_sizes(ids) where post_id = ids[2]), 'Video size from its asset';
  update public.posts set caption = 'edited' where id = ids[1];
  assert (select media_width = 1440 from public.posts where id = ids[1]), 'A caption edit keeps the size';
  update public.posts set legacy_photo_url = 'https://example.com/c.jpg' where id = ids[1];
  assert (select media_width is null and media_height is null from public.posts where id = ids[1]), 'A new photo clears the old size';
  begin
    update public.posts set media_width = 0, media_height = 5 where id = ids[1];
    raise exception 'Broken size incorrectly accepted';
  exception when check_violation then null;
  end;
  begin
    update public.posts set media_width = 100, media_height = null where id = ids[1];
    raise exception 'Half a size incorrectly accepted';
  exception when check_violation then null;
  end;
end $$;

rollback;
select 'PASS: media jobs and post sizes; fixtures rolled back' as result;
