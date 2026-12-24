-- Run as postgres after the migrations. All fixtures are rolled back.
begin;

create temporary table f as
select (select id from public.profiles order by id limit 1) as author,
       (select id from public.profiles order by id offset 1 limit 1) as reader,
       gen_random_uuid() as post, gen_random_uuid() as story, gen_random_uuid() as old_story,
       gen_random_uuid() as poll, gen_random_uuid() as story_poll, gen_random_uuid() as old_poll;
grant select on f to authenticated;
do $$ begin assert (select reader is not null from f), 'Two existing profiles are required'; end $$;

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
create function pg_temp.poll(p_id uuid, p_question text default 'Leg day?', p_answers jsonb default '["Yes","No"]')
returns jsonb language sql as $$
  select jsonb_build_object('id', p_id, 'kind', 'poll', 'x', 0.5, 'y', 0.4, 'width', 0.7,
    'data', jsonb_build_object('question', p_question, 'answers', p_answers)) $$;
create function pg_temp.become(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claim.sub', p_id::text, true),
         set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true) $$;

select pg_temp.become(author) from f;
set local role authenticated;
do $$
declare v f%rowtype; workout jsonb := '{"kind":"workout","x":0.2,"y":0.8,"width":0.5,"position":1,"data":{"title":"Push day"}}';
begin
  select * into v from f;
  perform set_media_stickers(v.post, null, jsonb_build_array(pg_temp.poll(v.poll), workout));
  perform set_media_stickers(null, v.story, jsonb_build_array(pg_temp.poll(v.story_poll)));
  perform set_media_stickers(null, v.old_story, jsonb_build_array(pg_temp.poll(v.old_poll)));
  assert (select array_agg(kind order by z) = array['poll','workout'] from media_stickers where post_id = v.post), 'Saved in order';
  assert (select votes = array[0,0] and mine is null from poll_results(array[v.poll])), 'The author sees an empty outcome';
  assert (select votes = array[0,1] and mine = 1 from vote_in_poll(v.story_poll, 1)), 'The author may answer too';
  assert pg_temp.refused(format('select set_media_stickers(%L, null, %L)', v.post, jsonb_build_array(pg_temp.poll(null, '')))), 'Needs a question';
  assert pg_temp.refused(format('select set_media_stickers(%L, null, %L)', v.post, jsonb_build_array(pg_temp.poll(null, 'A?', '["Yes"]')))), 'Needs two answers';
  assert pg_temp.refused(format('select set_media_stickers(%L, null, %L)', v.post, jsonb_build_array(pg_temp.poll(null, 'A?', '["Yes", {"a":1}]')))), 'Answers are texts';
  assert pg_temp.refused(format('select set_media_stickers(%L, null, %L)', v.post, jsonb_build_array(pg_temp.poll(v.story_poll)))), 'Not one of another story';
  assert pg_temp.refused(format('select set_media_stickers(%L, %L, %L)', v.post, v.story, '[]')), 'One place only';
  assert (select count(*) = 2 from media_stickers where post_id = v.post), 'A refused change keeps the old ones';
end $$;

reset role;
select pg_temp.become(reader) from f;
set local role authenticated;
do $$
declare v f%rowtype;
begin
  select * into v from f;
  assert (select count(*) = 2 from media_stickers where post_id = v.post), 'Readable with the post';
  assert not exists (select 1 from poll_results(array[v.poll])), 'No outcome before voting';
  assert (select votes = array[0,1] and mine = 1 from vote_in_poll(v.poll, 1)), 'A vote counts';
  assert (select votes = array[1,0] and mine = 0 from vote_in_poll(v.poll, 0)), 'And can be changed, not added';
  assert (select votes = array[0,2] and mine = 1 from vote_in_poll(v.story_poll, 1)), 'Stories too';
  assert pg_temp.refused(format('select vote_in_poll(%L, 0)', v.old_poll)), 'Not after a story ended';
  assert pg_temp.refused(format('select vote_in_poll(%L, 2)', v.poll)), 'Only an answer that exists';
  assert pg_temp.refused(format('select set_media_stickers(%L, null, %L)', v.post, '[]')), 'Not on the post of someone else';
  assert pg_temp.refused('select * from poll_votes'), 'Who voted stays secret';
  assert pg_temp.refused(format('delete from media_stickers where id = %L', v.poll)), 'No direct changes';
end $$;

reset role;
select pg_temp.become(author) from f;
set local role authenticated;
do $$
declare v f%rowtype;
begin
  select * into v from f;
  assert pg_temp.refused(format('select set_media_stickers(%L, null, %L)', v.post, jsonb_build_array(pg_temp.poll(v.poll, 'Something else?')))), 'No other question after votes';
  perform set_media_stickers(v.post, null, jsonb_build_array(pg_temp.poll(v.poll) || '{"x":0.1}'));
  assert (select votes = array[1,0] from poll_results(array[v.poll])), 'Moving keeps the votes';
  assert (select count(*) = 1 from media_stickers where post_id = v.post), 'The other one is gone';
end $$;

reset role;
insert into public.user_blocks (blocker_id, blocked_id) select author, reader from f;
select pg_temp.become(reader) from f;
set local role authenticated;
do $$
declare v f%rowtype;
begin
  select * into v from f;
  assert not exists (select 1 from media_stickers where id in (v.poll, v.story_poll)), 'Hidden after a block';
  assert pg_temp.refused(format('select vote_in_poll(%L, 1)', v.poll)), 'No vote after a block';
  assert not exists (select 1 from poll_results(array[v.poll, v.story_poll])), 'No outcome after a block';
end $$;

reset role;
set local role anon;
do $$ begin
  assert pg_temp.refused('select * from public.media_stickers'), 'Nothing without an account';
  assert pg_temp.refused('select public.poll_results(array[]::uuid[])'), 'No numbers without an account';
end $$;

reset role;
delete from public.posts where id = (select post from f);
do $$ begin assert not exists (select 1 from public.poll_votes where sticker_id = (select poll from f)), 'Votes go with the post'; end $$;
rollback;
select 'media_stickers ok' as result;
