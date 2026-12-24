-- Run as postgres after the migrations. All fixtures are rolled back.
begin;
create temporary table f as
select (select id from public.profiles order by id limit 1) as author,
       (select id from public.profiles order by id offset 1 limit 1) as reader,
       gen_random_uuid() as post, gen_random_uuid() as story;
grant select on f to authenticated;
update public.profiles set username = 'reader_name' where id = (select reader from f);
insert into public.posts (id, user_id, legacy_photo_url) select post, author, 'https://example.com/1.jpg' from f;
insert into public.stories (id, user_id, legacy_photo_url, expires_at)
select story, author, 'https://example.com/1.jpg', now() + interval '1 day' from f;
delete from public.fcm_tokens where user_id in (select reader from f union select author from f);
insert into public.fcm_tokens (user_id, token, device_type)
select reader, 'token-of-the-reader-1234567890', 'iOS' from f;

create function pg_temp.push(p_type text, p_post boolean default false, p_story boolean default false, p_comment uuid default null)
returns text language plpgsql as $$
declare v_id uuid; v_body text;
begin
  delete from public.notifications n using f where n.recipient_id = f.reader and n.actor_id = f.author;
  insert into public.notifications (recipient_id, actor_id, type, post_id, story_id, comment_id)
  select reader, author, p_type, case when p_post then post end, case when p_story then story end, p_comment
    from f returning id into v_id;
  select body into v_body from public.push_queue where source_id = v_id;
  return v_body;
end $$;

do $$
declare v f%rowtype; c1 uuid; c2 uuid; n bigint;
begin
  select * into v from f;
  insert into public.comments (post_id, user_id, body) values (v.post, v.author, 'x') returning id into c1;
  insert into public.comments (post_id, user_id, body) values (v.post, v.author, 'y') returning id into c2;

  -- A phone that never told its language gets what it got before.
  assert pg_temp.push('like', true) = 'flexed on your post';
  assert pg_temp.push('tag', true) = 'tagged you in a post';
  assert pg_temp.push('mention', true, false, c1) = 'mentioned you in a comment';

  -- Only the owner of the phone can set it, and only to a known language.
  perform set_config('request.jwt.claim.sub', v.author::text, true),
          set_config('request.jwt.claims', json_build_object('sub', v.author, 'role', 'authenticated')::text, true);
  assert not public.set_push_language('token-of-the-reader-1234567890', 'sr');
  perform set_config('request.jwt.claim.sub', v.reader::text, true),
          set_config('request.jwt.claims', json_build_object('sub', v.reader, 'role', 'authenticated')::text, true);
  begin
    perform public.set_push_language('token-of-the-reader-1234567890', 'de');
    assert false, 'an unknown language was taken';
  exception when invalid_parameter_value then null;
  end;
  assert public.set_push_language('token-of-the-reader-1234567890', 'sr');

  assert pg_temp.push('like', true) = 'Voli tvoju objavu';
  assert pg_temp.push('comment', true, false, c1) = 'Komentariše tvoju objavu';
  assert pg_temp.push('follow') = 'Sada te prati';
  assert pg_temp.push('tag', true) = 'Označava te u objavi';
  assert pg_temp.push('mention', true) = 'Pominje te u objavi';
  assert pg_temp.push('mention', false, true) = 'Pominje te u storiju';
  assert pg_temp.push('mention', true, false, c1) = 'Pominje te u komentaru';
  assert pg_temp.push('answer', false, true) = 'Odgovara na tvoje pitanje';
  assert pg_temp.push('something') = 'Imaš novo obaveštenje';

  insert into public.push_queue (recipient_ids, title, body, source_kind, source_id)
  values (array[v.reader], 'GymFeed', '2 days of Premium left. Invite a friend and you both get 7 more days.', 'premium_reminder', v.post),
         (array[v.reader], 'GymFeed', '1 day of Premium left. Keep your AI coach with GymFeed Pro.', 'premium_reminder', v.story),
         (array[v.author], 'GymFeed', '1 day of Premium left. Keep your AI coach with GymFeed Pro.', 'premium_reminder', c1);
  assert (select body from public.push_queue where source_id = v.post and source_kind = 'premium_reminder')
    = 'Premium ti ističe za 2 dana. Pozovi prijatelja i oboje dobijate još 7 dana.';
  assert (select body from public.push_queue where source_id = v.story and source_kind = 'premium_reminder')
    = 'Premium ti ističe za 1 dan. Zadrži svog AI trenera uz GymFeed Pro.';
  assert (select body from public.push_queue where source_id = c1 and source_kind = 'premium_reminder')
    = '1 day of Premium left. Keep your AI coach with GymFeed Pro.';

  -- The phone used last decides.
  insert into public.fcm_tokens (user_id, token, device_type, locale, locale_at)
  values (v.reader, 'another-token-of-the-reader-123', 'Android', 'en', now() + interval '1 minute');
  assert pg_temp.push('like', true) = 'flexed on your post';
  delete from public.fcm_tokens where token = 'another-token-of-the-reader-123';

  -- Each comment tells once, a repeated sticker does not.
  delete from public.notifications where recipient_id = v.reader and actor_id = v.author;
  insert into public.notifications (recipient_id, actor_id, type, post_id, comment_id)
  values (v.reader, v.author, 'mention', v.post, null), (v.reader, v.author, 'mention', v.post, null),
         (v.reader, v.author, 'mention', v.post, c1), (v.reader, v.author, 'mention', v.post, c2),
         (v.reader, v.author, 'mention', v.post, c2) on conflict do nothing;
  select count(*) into n from public.notifications where recipient_id = v.reader and type = 'mention';
  assert n = 3, n;
end $$;

-- Messages: what a person wrote is never changed.
do $$
declare v f%rowtype; v_chat uuid := gen_random_uuid(); r record; v_id uuid; v_body text;
begin
  select * into v from f;
  insert into public.chats (id) values (v_chat);
  insert into public.chat_members (chat_id, user_id) values (v_chat, v.author), (v_chat, v.reader);
  for r in select * from (values
      ('Shared a post.', null, 'Deli objavu'), ('__gymfeed_share__:{"type":"workout","title":"Push day"}', null, 'Deli trening'),
      ('__gymfeed_share__:{"type":"meal","title":"Rice"}', null, 'Deli obrok'), ('Shared a post with you', null, 'Shared a post with you'),
      ('Hi', null, 'Hi'), ('', 'https://example.com/1.jpg', 'Šalje ti sliku')) t(t, i, b)
  loop
    insert into public.chat_messages (chat_id, user_id, text, image_url)
    values (v_chat, v.author, r.t, coalesce(r.i, '')) returning id into v_id;
    select body into v_body from public.push_queue where source_id = v_id;
    assert v_body = r.b, coalesce(v_body, 'nothing');
  end loop;
end $$;
select 'push languages ok' as result;
rollback;
