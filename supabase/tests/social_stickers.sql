-- Run as postgres after the migrations. All fixtures are rolled back.
begin;

create temporary table f as
select (select id from public.profiles order by id limit 1) as author,
       (select id from public.profiles order by id offset 1 limit 1) as reader,
       gen_random_uuid() as post, gen_random_uuid() as story, gen_random_uuid() as old_story,
       gen_random_uuid() as question, gen_random_uuid() as slider, gen_random_uuid() as mention,
       gen_random_uuid() as story_mention, gen_random_uuid() as old_question;
grant select on f to authenticated;
do $$ begin assert (select reader is not null from f), 'Two existing profiles are required'; end $$;
update public.profiles set username = 'reader_name' where id = (select reader from f);
insert into public.posts (id, user_id, legacy_photo_url) select post, author, 'https://example.com/1.jpg' from f;
insert into public.stories (id, user_id, legacy_photo_url, expires_at)
select story, author, 'https://example.com/1.jpg', now() + interval '1 day' from f
union all select old_story, author, 'https://example.com/1.jpg', now() - interval '1 hour' from f;

create function pg_temp.refused(p_sql text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return true;
end $$;
create function pg_temp.sticker(p_id uuid, p_kind text, p_data jsonb) returns jsonb language sql as $$
  select jsonb_build_object('id', p_id, 'kind', p_kind, 'x', 0.5, 'y', 0.4, 'width', 0.7, 'data', p_data) $$;
create function pg_temp.become(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claim.sub', p_id::text, true),
         set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true) $$;
-- Reads past the rules, to see what others got.
create function pg_temp.notes(p_type text) returns bigint language sql security definer as $$
  select count(*) from public.notifications n, f
   where n.type = p_type and (n.post_id = f.post or n.story_id in (f.story, f.old_story)) $$;

select pg_temp.become(author) from f;
set local role authenticated;
do $$
declare v f%rowtype; person jsonb; items jsonb;
begin
  select * into v from f;
  person := jsonb_build_object('user_id', v.reader, 'title', 'someone_else');
  items := jsonb_build_array(
    pg_temp.sticker(v.question, 'question', '{"title":"Ask me"}'),
    pg_temp.sticker(v.slider, 'slider', '{"title":"How hard?","emoji":"🔥"}'),
    pg_temp.sticker(v.mention, 'mention', person),
    pg_temp.sticker(null, 'location', '{"title":"Gym","area":"Miami","lat":25.7,"lng":-80.2}'));
  perform set_media_stickers(v.post, null, items);
  assert (select data ->> 'title' = 'reader_name' from media_stickers where id = v.mention), 'The name comes from the account';
  assert pg_temp.notes('mention') = 1, 'The person is told';
  perform set_media_stickers(v.post, null, items);
  assert pg_temp.notes('mention') = 1, 'Only once';
  perform set_media_stickers(null, v.story, jsonb_build_array(pg_temp.sticker(v.story_mention, 'mention', person)));
  assert pg_temp.notes('mention') = 2, 'Stories too';
  perform set_media_stickers(null, v.story, '[]');
  assert pg_temp.notes('mention') = 1, 'Taken back with the card';
  perform set_media_stickers(null, v.old_story, jsonb_build_array(pg_temp.sticker(v.old_question, 'question', '{"title":"Late"}')));
  perform set_media_stickers(null, v.story, jsonb_build_array(pg_temp.sticker(null, 'mention', jsonb_build_object('user_id', gen_random_uuid()))));
  assert not exists (select 1 from media_stickers where story_id = v.story), 'Nobody by that id';
  assert pg_temp.refused(format('select set_media_stickers(null, %L, %L)', v.story, jsonb_build_array(pg_temp.sticker(null, 'question', '{"title":" "}')))), 'Needs a question';
  assert pg_temp.refused(format('select set_media_stickers(null, %L, %L)', v.story, jsonb_build_array(pg_temp.sticker(null, 'slider', '{"title":"A"}')))), 'Needs an emoji';
  assert pg_temp.refused(format('select set_media_stickers(null, %L, %L)', v.story, jsonb_build_array(pg_temp.sticker(null, 'location', '{"title":"A","lat":"x","lng":1}')))), 'Needs a real place';
  assert pg_temp.refused(format('select set_media_stickers(null, %L, %L)', v.story, jsonb_build_array(pg_temp.sticker(null, 'location', '{"title":"A","lat":1}')))), 'Needs both numbers';
  assert pg_temp.refused(format('select set_media_stickers(null, %L, %L)', v.story, jsonb_build_array(pg_temp.sticker(null, 'other', '{"title":"A"}')))), 'Only known kinds';
  assert (select own and total = 0 from sticker_numbers(array[v.question])), 'The author sees no answers yet';
  assert (select own and total = 0 and mine is null from sticker_numbers(array[v.slider])), 'And an empty slider';
  assert pg_temp.refused(format('select * from answer_question(%L, %L)', v.question, 'me')), 'Not the own question';
  assert (select total = 1 and mine = 0.5 from move_slider(v.slider, 0.5)), 'The own slider, though';
end $$;

reset role;
select pg_temp.become(reader) from f;
set local role authenticated;
do $$
declare v f%rowtype;
begin
  select * into v from f;
  assert (select count(*) = 4 from media_stickers where post_id = v.post), 'Readable with the post';
  assert not exists (select 1 from sticker_numbers(array[v.slider])), 'No outcome before moving it';
  assert (select total = 2 and mine = 1 and average = 0.75 and not own from move_slider(v.slider, 1)), 'Counts';
  assert (select total = 2 and mine = 0 and average = 0.25 from move_slider(v.slider, 0)), 'Can be changed, not added';
  assert pg_temp.refused(format('select * from move_slider(%L, 1.5)', v.slider)), 'Only on the slider';
  assert pg_temp.refused(format('select * from move_slider(%L, null)', v.slider)), 'Needs a value';
  assert pg_temp.refused(format('select * from move_slider(%L, 0.5)', v.question)), 'Not on another kind';
  assert (select total = 1 and not own from answer_question(v.question, ' Hi ')), 'An answer is sent';
  perform answer_question(v.question, 'again') from generate_series(1, 4);
  assert pg_temp.refused(format('select * from answer_question(%L, %L)', v.question, 'six')), 'Up to five';
  assert pg_temp.refused(format('select * from answer_question(%L, %L)', v.old_question, 'late')), 'Not after a story ended';
  assert pg_temp.notes('answer') = 1, 'The author is told once';
  assert not exists (select 1 from question_answers(v.question)), 'Only the author reads them';
  assert pg_temp.refused('select * from sticker_answers'), 'Not directly either';
  assert pg_temp.refused('select * from slider_votes'), 'Who moved it stays secret';
  assert pg_temp.refused(format('select sticker_author(%L, %L)', v.question, 'question')), 'Not for the app';
end $$;

reset role;
select pg_temp.become(author) from f;
set local role authenticated;
do $$
declare v f%rowtype; one uuid;
begin
  select * into v from f;
  assert (select count(*) = 5 and bool_and(username = 'reader_name') from question_answers(v.question)), 'With names';
  select id into one from question_answers(v.question) where body = 'Hi';
  assert one is not null, 'Without spaces around';
  perform delete_question_answer(one);
  assert (select total = 4 from sticker_numbers(array[v.question])), 'One less';
  assert pg_temp.refused(format('select delete_question_answer(%L)', one)), 'Already gone';
  assert pg_temp.refused(format('select set_media_stickers(%L, null, %L)', v.post, jsonb_build_array(pg_temp.sticker(v.question, 'question', '{"title":"Other"}')))), 'No other question after answers';
  assert pg_temp.refused(format('select set_media_stickers(%L, null, %L)', v.post, jsonb_build_array(pg_temp.sticker(v.slider, 'slider', '{"title":"Other","emoji":"🔥"}')))), 'Nor on the slider';
end $$;

reset role;
do $$ begin
  assert (select count(*) from public.push_queue q join public.notifications n on n.id = q.source_id, f
           where n.post_id = f.post and q.body in ('mentioned you in a post', 'answered your question')) = 2, 'Both say what happened';
end $$;
insert into public.user_blocks (blocker_id, blocked_id) select author, reader from f;
select pg_temp.become(author) from f;
set local role authenticated;
do $$
declare v f%rowtype;
begin
  select * into v from f;
  assert not exists (select 1 from question_answers(v.question)), 'No answers of someone blocked';
  assert (select total = 0 from sticker_numbers(array[v.question])), 'And not counted';
end $$;
reset role;
select pg_temp.become(reader) from f;
set local role authenticated;
do $$
declare v f%rowtype;
begin
  select * into v from f;
  assert pg_temp.refused(format('select * from answer_question(%L, %L)', v.question, 'x')), 'No answer after a block';
  assert pg_temp.refused(format('select * from move_slider(%L, 0.5)', v.slider)), 'No slider after a block';
end $$;

reset role;
set local role anon;
do $$ begin
  assert pg_temp.refused('select public.sticker_numbers(array[]::uuid[])'), 'Nothing without an account';
end $$;
reset role;
delete from public.posts where id = (select post from f);
do $$ begin
  assert not exists (select 1 from public.sticker_answers where sticker_id = (select question from f)), 'Answers go with the post';
  assert not exists (select 1 from public.slider_votes where sticker_id = (select slider from f)), 'So does the slider';
end $$;
rollback;
select 'social_stickers ok' as result;
