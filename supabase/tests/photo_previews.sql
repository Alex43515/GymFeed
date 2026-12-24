-- Run after the migrations; leaves nothing behind.
begin;
do $$
declare
  v_me uuid := (select id from public.profiles order by id limit 1);
  v_post uuid; v_row record;
begin
  perform set_config('request.jwt.claim.sub', v_me::text, true);
  insert into public.posts (user_id, legacy_photo_url, media_width, media_height, media_blurhash)
  values (v_me, 'https://x/a.jpg', 3, 4, 'LKO2?U%2Tw=w') returning id into v_post;

  select * into v_row from public.post_media_sizes(array[v_post]);
  assert v_row.width = 3 and v_row.blurhash = 'LKO2?U%2Tw=w', 'preview is returned';

  -- An older app replaces the photo without a preview.
  update public.posts set legacy_photo_url = 'https://x/b.jpg' where id = v_post;
  select media_width, media_blurhash into v_row from public.posts where id = v_post;
  assert v_row.media_width is null and v_row.media_blurhash is null, 'old preview is gone';

  -- The size first and the photo together with a new preview.
  update public.posts set legacy_photo_url = 'https://x/c.jpg', media_blurhash = 'LKO2?U%2Tw=x' where id = v_post;
  assert (select media_blurhash from public.posts where id = v_post) = 'LKO2?U%2Tw=x', 'new preview stays';
  -- Another edit keeps it.
  update public.posts set caption = 'x' where id = v_post;
  assert (select media_blurhash from public.posts where id = v_post) = 'LKO2?U%2Tw=x', 'edit keeps it';

  perform public.set_post_media(v_post, '[{"photo_url":"https://x/2.jpg","width":1,"height":2,"blurhash":"LKO2?U%2Tw=w"},{"photo_url":"https://x/3.jpg"}]');
  assert (select blurhash from public.post_media where post_id = v_post and position = 1) = 'LKO2?U%2Tw=w', 'other media';
  assert (select blurhash from public.post_media where post_id = v_post and position = 2) is null, 'an older app without one';
  begin
    update public.posts set media_blurhash = repeat('x', 101) where id = v_post;
    raise exception 'too long was accepted';
  exception when check_violation then null; end;
end $$;
select 'photo previews ok' as result;
rollback;
