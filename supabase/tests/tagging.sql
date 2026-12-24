-- Run after the migrations; leaves nothing behind.
begin;
insert into auth.users (id, email)
select ('aaaaaaaa-0000-0000-0000-00000000000' || n)::uuid, 'tag' || n || '@example.com' from generate_series(1, 5) n;
insert into public.profiles (id) select id from auth.users u where email like 'tag%@example.com'
  and not exists (select 1 from public.profiles p where p.id = u.id);
update public.profiles set username = 'zz_tag' || right(id::text, 1), display_name = 'Žika Test' || right(id::text, 1)
 where id::text like 'aaaaaaaa-0000%';

create function pg_temp.act(n integer) returns uuid language plpgsql as $$
declare v uuid := ('aaaaaaaa-0000-0000-0000-00000000000' || n)::uuid;
begin
  perform set_config('request.jwt.claim.sub', v::text, true),
          set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  return v;
end $$;

create temporary table t (post uuid); grant all on t to authenticated;
do $$
declare a uuid; b uuid; c uuid; d uuid; e uuid; p uuid; n integer;
begin
  b := pg_temp.act(2); c := pg_temp.act(3); d := pg_temp.act(4); e := pg_temp.act(5); a := pg_temp.act(1);
  update public.profiles set tag_permission = 'nobody' where id = c;
  update public.profiles set tag_permission = 'following' where id = d;
  insert into public.user_blocks (blocker_id, blocked_id) values (e, a);

  -- @names in a caption, not in an e-mail address and not for a blocked one.
  insert into public.posts (user_id, legacy_photo_url, caption)
  values (a, 'https://x/1.jpg', 'Bravo @ZZ_tag2 i @zz_tag5, mejl me@zz_tag3.com #Čučanj #legday #LegDay')
  returning id into p;
  insert into t values (p);
  assert (select array_agg(recipient_id) from public.notifications where post_id = p and type = 'mention') = array[b], 'only b is told';
  update public.posts set caption = caption || ' @zz_tag3' where id = p;
  assert (select count(*) from public.notifications where post_id = p and type = 'mention') = 2, 'an added name is told';

  perform public.set_post_tags(p, jsonb_build_array(
    jsonb_build_object('user_id', b, 'position', 1, 'x', 0.25, 'y', 0.5),
    jsonb_build_object('user_id', c), jsonb_build_object('user_id', d), jsonb_build_object('user_id', e)));
  assert (select array_agg(user_id) from public.post_tags where post_id = p) = array[b], 'only who allows it';
  assert (select x from public.post_tags where post_id = p) = 0.25, 'place kept';
  insert into public.follows (follower_id, followee_id) values (d, a);
  perform public.set_post_tags(p, jsonb_build_array(
    jsonb_build_object('user_id', b, 'x', 0.75, 'y', 0.5), jsonb_build_object('user_id', d)));
  assert (select count(*) from public.post_tags where post_id = p) = 2, 'd follows a';
  assert (select x from public.post_tags where post_id = p and user_id = b) = 0.75, 'moved';
  assert (select count(*) from public.notifications where post_id = p and type = 'tag' and recipient_id = b) = 1, 'told once';

  -- Saving stickers does not take back a mention from the text.
  perform public.set_media_stickers(p, null, '[]');
  assert exists (select 1 from public.notifications where post_id = p and type = 'mention' and recipient_id = b), 'mention stays';

  begin
    perform public.set_media_stickers(p, null, '[{"kind":"countdown","x":0.5,"y":0.5,"width":0.7,"data":{"title":"Trka","at":"2027-01-01T10:00:00.000Z"}}]');
    raise exception 'a countdown was put on a post';
  exception when invalid_parameter_value then null; end;
  insert into public.stories (user_id) values (a) returning id into c;
  perform public.set_media_stickers(null, c, '[{"kind":"countdown","x":0.5,"y":0.5,"width":0.7,"data":{"title":"Trka","at":"2027-01-01T10:00:00.000Z"}}]');
  assert (select kind from public.media_stickers where story_id = c) = 'countdown', 'countdown saved';
  begin
    perform public.set_media_stickers(null, c, '[{"kind":"countdown","x":0.5,"y":0.5,"width":0.7,"data":{"title":"Trka","at":"sutra"}}]');
    raise exception 'a countdown without a time';
  exception when invalid_parameter_value then null; end;
  c := 'aaaaaaaa-0000-0000-0000-000000000003';

  begin
    perform public.set_post_tags(p, jsonb_build_array(jsonb_build_object('user_id', b, 'x', 2, 'y', 0)));
    raise exception 'outside the photo was accepted';
  exception when check_violation then null; end;

  -- b takes the name off; the author cannot put it back, in any way.
  perform pg_temp.act(2);
  begin
    perform public.set_post_tags(p, '[]');
    raise exception 'a stranger changed the tags';
  exception when insufficient_privilege then null; end;
  delete from public.post_tags where post_id = p and user_id = b;
  perform pg_temp.act(1);
  perform public.set_post_tags(p, jsonb_build_array(jsonb_build_object('user_id', b), jsonb_build_object('user_id', d)));
  insert into public.post_tags (post_id, user_id) values (p, b);
  assert (select array_agg(user_id) from public.post_tags where post_id = p) = array[d], 'stays off';
  -- The author taking someone off is not such a wish.
  perform public.set_post_tags(p, '[]');
  perform public.set_post_tags(p, jsonb_build_array(jsonb_build_object('user_id', d)));
  assert (select count(*) from public.post_tags where post_id = p) = 1, 'author may change the mind';

  select count(*) into n from public.find_people('zz_tag'); assert n = 3, 'blocked one is hidden, got ' || n;
  select count(*) into n from public.find_people('zz_tag', true); assert n = 2, 'only who can be tagged, got ' || n;
  select count(*) into n from public.find_people('%'); assert n = 0, 'signs are only signs';
  select count(*) into n from public.find_people('žika test2'); assert n = 1, 'by name';
  assert public.caption_hashtags('#Čučanj x #legday#LegDay # !') = array['legday', 'čučanj'], 'words';

  insert into public.comments (post_id, user_id, body) values (p, a, 'vidi @zz_tag4');
  assert exists (select 1 from public.notifications where recipient_id = d and type = 'mention' and comment_id is not null), 'comment';
end $$;

set local role authenticated;
do $$
declare p uuid := (select post from t);
begin
  perform pg_temp.act(2);
  assert (select count(*) from public.posts_by_hashtag('ČUČANJ') where id = p) = 1, 'found by word';
  assert (select count(*) from public.post_tag_people(array[p])) = 1, 'people readable';
  perform pg_temp.act(5);
  assert (select count(*) from public.post_tag_people(array[p])) = 0, 'not after a block';
end $$;
reset role;
select 'tagging ok' as result;
rollback;
