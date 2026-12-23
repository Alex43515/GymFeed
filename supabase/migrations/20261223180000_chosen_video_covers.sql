-- A cover the person chose is stored on the post. The feed functions preferred
-- the automatic picture of the video, which now only fills in when the post has
-- none. The functions are changed in place, so that everything else in them
-- stays as it is on the server.
do $$
declare
  v_old constant text := 'coalesce(nullif(ma_video.thumbnail_url, ''''), p.video_thumbnail)';
  v_new constant text := 'coalesce(nullif(p.video_thumbnail, ''''), ma_video.thumbnail_url, '''')';
  v_function record;
begin
  for v_function in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.prokind = 'f'
       and position(v_old in p.prosrc) > 0
  loop
    execute replace(pg_get_functiondef(v_function.oid), v_old, v_new);
  end loop;
end $$;
