-- Stickers that people can touch: polls, workouts, meals and records on a post
-- or a story. They lie above the photo or video, so older app versions simply
-- show the post without them.
create table if not exists public.media_stickers (
  id uuid primary key default gen_random_uuid(),
  post_id uuid references public.posts (id) on delete cascade,
  story_id uuid references public.stories (id) on delete cascade,
  -- Which photo or video of the post, 0 is the first.
  position smallint not null default 0 check (position between 0 and 9),
  kind text not null check (kind in ('poll', 'workout', 'meal', 'record')),
  -- The middle and the width, as parts of the photo's or video's own size.
  x real not null check (x between 0 and 1),
  y real not null check (y between 0 and 1),
  width real not null check (width between 0.05 and 2),
  rotation real not null default 0 check (rotation between -7 and 7),
  z smallint not null default 0,
  data jsonb not null check (jsonb_typeof(data) = 'object' and pg_column_size(data) < 4000),
  created_at timestamptz not null default now(),
  constraint media_stickers_one_place check ((post_id is null) <> (story_id is null))
);

create index if not exists ix_media_stickers_post_id
  on public.media_stickers (post_id) where post_id is not null;
create index if not exists ix_media_stickers_story_id
  on public.media_stickers (story_id) where story_id is not null;

create table if not exists public.poll_votes (
  sticker_id uuid not null references public.media_stickers (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  answer smallint not null check (answer between 0 and 3),
  created_at timestamptz not null default now(),
  primary key (sticker_id, user_id)
);
create index if not exists ix_poll_votes_user_id on public.poll_votes (user_id);

alter table public.media_stickers enable row level security;
alter table public.poll_votes enable row level security;
revoke all on public.media_stickers, public.poll_votes from anon, authenticated;
grant select on public.media_stickers to authenticated;

-- Whoever may see the post or story may see its stickers. Votes are not
-- readable at all: the functions below return only numbers.
drop policy if exists "stickers readable with their post or story" on public.media_stickers;
create policy "stickers readable with their post or story"
  on public.media_stickers for select to authenticated
  using (
    exists (select 1 from public.posts p where p.id = post_id)
    or exists (select 1 from public.stories s where s.id = story_id)
  );

-- Puts exactly these stickers on an own post or story. One that keeps its id
-- keeps its votes, and a poll with votes cannot be given another question.
create or replace function public.set_media_stickers(
  p_post_id uuid, p_story_id uuid, p_items jsonb)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_item jsonb;
  v_id uuid;
  v_ids uuid[] := '{}';
  v_data jsonb;
  v_answers jsonb;
  v_order integer := 0;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if (p_post_id is null) = (p_story_id is null) then
    raise exception 'Choose a post or a story' using errcode = '22023';
  end if;
  if p_post_id is not null then
    perform 1 from public.posts
     where id = p_post_id and user_id = v_uid and not deleted for update;
  else
    perform 1 from public.stories
     where id = p_story_id and user_id = v_uid for update;
  end if;
  if not found then
    raise exception 'This is not yours' using errcode = '42501';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 20 then
    raise exception 'Up to 20 stickers' using errcode = '22023';
  end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_data := v_item -> 'data';
    if v_item ->> 'kind' = 'poll' then
      v_answers := v_data -> 'answers';
      if char_length(btrim(coalesce(v_data ->> 'question', ''))) not between 1 and 100
         or v_answers is null or jsonb_typeof(v_answers) <> 'array'
         or jsonb_array_length(v_answers) not between 2 and 4
         or exists (select 1 from jsonb_array_elements(v_answers) a
                     where jsonb_typeof(a) <> 'string'
                        or char_length(btrim(a #>> '{}')) not between 1 and 40) then
        raise exception 'A poll needs a question and 2 to 4 answers' using errcode = '22023';
      end if;
    elsif char_length(btrim(coalesce(v_data ->> 'title', ''))) not between 1 and 120 then
      raise exception 'This sticker has no name' using errcode = '22023';
    end if;

    v_id := coalesce(nullif(v_item ->> 'id', '')::uuid, gen_random_uuid());
    if v_id = any (v_ids) then
      raise exception 'The same sticker twice' using errcode = '22023';
    end if;
    if exists (select 1 from public.media_stickers s
                where s.id = v_id
                  and (s.post_id is distinct from p_post_id
                       or s.story_id is distinct from p_story_id)) then
      raise exception 'This is not yours' using errcode = '42501';
    end if;
    if exists (select 1 from public.media_stickers s
                where s.id = v_id
                  and (s.kind <> v_item ->> 'kind' or s.data <> v_data)
                  and exists (select 1 from public.poll_votes v where v.sticker_id = s.id)) then
      raise exception 'People have already voted' using errcode = '22023';
    end if;
    insert into public.media_stickers
      (id, post_id, story_id, position, kind, x, y, width, rotation, z, data)
    values (v_id, p_post_id, p_story_id,
            coalesce((v_item ->> 'position')::smallint, 0), v_item ->> 'kind',
            (v_item ->> 'x')::real, (v_item ->> 'y')::real,
            (v_item ->> 'width')::real,
            coalesce((v_item ->> 'rotation')::real, 0), v_order, v_data)
    on conflict (id) do update
      set position = excluded.position, kind = excluded.kind, x = excluded.x,
          y = excluded.y, width = excluded.width, rotation = excluded.rotation,
          z = excluded.z, data = excluded.data;
    v_ids := v_ids || v_id;
    v_order := v_order + 1;
  end loop;

  delete from public.media_stickers
   where (post_id = p_post_id or story_id = p_story_id) and not (id = any (v_ids));
end;
$$;

-- Numbers for people who voted and for the author. Everybody else gets no row
-- and sees the question without an outcome.
create or replace function public.poll_results(p_sticker_ids uuid[])
returns table (sticker_id uuid, votes integer[], mine smallint)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select s.id,
         array(select (select count(*)::integer from public.poll_votes v
                        where v.sticker_id = s.id and v.answer = place)
                 from generate_series(0, jsonb_array_length(s.data -> 'answers') - 1) place
                order by place),
         (select v.answer from public.poll_votes v
           where v.sticker_id = s.id and v.user_id = auth.uid())
    from public.media_stickers s
    left join public.posts p on p.id = s.post_id
    left join public.stories st on st.id = s.story_id
   where s.id = any (p_sticker_ids[1:100])
     and s.kind = 'poll'
     and auth.uid() is not null
     and ((p.id is not null and not p.deleted and public.can_view_account(p.user_id))
          or (st.id is not null and public.can_view_story_author(st.user_id)))
     and (coalesce(p.user_id, st.user_id) = auth.uid()
          or exists (select 1 from public.poll_votes v
                      where v.sticker_id = s.id and v.user_id = auth.uid()));
$$;

-- One vote for each person, who may change it. Returns the new numbers.
create or replace function public.vote_in_poll(p_sticker_id uuid, p_answer integer)
returns table (sticker_id uuid, votes integer[], mine smallint)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  perform 1
    from public.media_stickers s
    left join public.posts p on p.id = s.post_id
    left join public.stories st on st.id = s.story_id
   where s.id = p_sticker_id and s.kind = 'poll'
     and p_answer between 0 and jsonb_array_length(s.data -> 'answers') - 1
     and coalesce(p.user_id, st.user_id) <> v_uid
     and ((p.id is not null and not p.deleted and public.can_view_account(p.user_id))
          or (st.id is not null and st.expires_at > now()
              and public.can_view_story_author(st.user_id)));
  if not found then
    raise exception 'You cannot vote here' using errcode = '42501';
  end if;
  insert into public.poll_votes (sticker_id, user_id, answer)
  values (p_sticker_id, v_uid, p_answer::smallint)
  on conflict (sticker_id, user_id) do update set answer = excluded.answer;
  return query select * from public.poll_results(array[p_sticker_id]);
end;
$$;

revoke execute on function public.set_media_stickers(uuid, uuid, jsonb) from public, anon;
revoke execute on function public.poll_results(uuid[]) from public, anon;
revoke execute on function public.vote_in_poll(uuid, integer) from public, anon;
grant execute on function public.set_media_stickers(uuid, uuid, jsonb) to authenticated;
grant execute on function public.poll_results(uuid[]) to authenticated;
grant execute on function public.vote_in_poll(uuid, integer) to authenticated;

notify pgrst, 'reload schema';
