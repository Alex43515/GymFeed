-- More stickers: a place, a person, a question that people answer in their own
-- words, and a slider. Older app versions skip kinds they do not know.
set local lock_timeout = '3s';

alter table public.media_stickers
  drop constraint if exists media_stickers_kind_check,
  add constraint media_stickers_kind_check check (kind in
    ('poll', 'workout', 'meal', 'record', 'location', 'mention', 'question', 'slider'));

-- The card of a person goes when their account goes.
alter table public.media_stickers
  add column if not exists mentioned_user_id uuid
    references public.profiles (id) on delete cascade;
create index if not exists ix_media_stickers_mentioned_user_id
  on public.media_stickers (mentioned_user_id) where mentioned_user_id is not null;

create table if not exists public.sticker_answers (
  id uuid primary key default gen_random_uuid(),
  sticker_id uuid not null references public.media_stickers (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 300),
  created_at timestamptz not null default now()
);
create index if not exists ix_sticker_answers_sticker_id
  on public.sticker_answers (sticker_id, created_at desc);
create index if not exists ix_sticker_answers_user_id on public.sticker_answers (user_id);

create table if not exists public.slider_votes (
  sticker_id uuid not null references public.media_stickers (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  value real not null check (value between 0 and 1),
  created_at timestamptz not null default now(),
  primary key (sticker_id, user_id)
);
create index if not exists ix_slider_votes_user_id on public.slider_votes (user_id);

-- Only the functions below read and write these.
alter table public.sticker_answers enable row level security;
alter table public.slider_votes enable row level security;
revoke all on public.sticker_answers, public.slider_votes from anon, authenticated;

-- A mention or an answer can belong to a story.
alter table public.notifications
  add column if not exists story_id uuid references public.stories (id) on delete cascade;
create index if not exists ix_notifications_story_id
  on public.notifications (story_id) where story_id is not null;
create unique index if not exists notifications_sticker_source_unique
  on public.notifications (recipient_id, actor_id, type, coalesce(post_id, story_id))
  where type in ('mention', 'answer');

create or replace function public.enqueue_social_push()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare actor_name text; push_body text; push_image text := '';
begin
  if new.type = 'premium_reminder' then
    return new;
  end if;
  select coalesce(nullif(display_name,''),nullif(username,''),'Someone')
    into actor_name from public.profiles where id=new.actor_id;
  push_body := case new.type
    when 'follow' then 'started following you'
    when 'like' then 'flexed on your post'
    when 'comment' then 'commented on your post'
    when 'tag' then 'tagged you in a post'
    when 'mention' then case when new.story_id is null
      then 'mentioned you in a post' else 'mentioned you in a story' end
    when 'answer' then 'answered your question'
    else 'sent you a new notification' end;
  if new.post_id is not null then
    select coalesce(nullif(video_thumbnail,''),nullif(legacy_photo_url,''),'')
      into push_image from public.posts where id=new.post_id;
  end if;
  insert into public.push_queue(sender_id,recipient_ids,title,body,image_url,
    initial_page,parameter_data,source_kind,source_id)
  values(new.actor_id,array[new.recipient_id],coalesce(actor_name,'GymFeed'),
    push_body,coalesce(push_image,''),'Notifications','{}'::jsonb,
    'notification',new.id)
  on conflict do nothing;
  return new;
end;
$$;

-- Puts exactly these stickers on an own post or story. One that keeps its id
-- keeps its votes and answers, and cannot be given another question then.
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
  v_kind text;
  v_id uuid;
  v_ids uuid[] := '{}';
  v_data jsonb;
  v_answers jsonb;
  v_person uuid;
  v_name text;
  v_before uuid[];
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

  select coalesce(array_agg(s.mentioned_user_id), '{}') into v_before
    from public.media_stickers s
   where (s.post_id = p_post_id or s.story_id = p_story_id)
     and s.mentioned_user_id is not null;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_kind := v_item ->> 'kind';
    v_data := v_item -> 'data';
    v_person := null;
    if v_kind = 'poll' then
      v_answers := v_data -> 'answers';
      if char_length(btrim(coalesce(v_data ->> 'question', ''))) not between 1 and 100
         or v_answers is null or jsonb_typeof(v_answers) <> 'array'
         or jsonb_array_length(v_answers) not between 2 and 4
         or exists (select 1 from jsonb_array_elements(v_answers) a
                     where jsonb_typeof(a) <> 'string'
                        or char_length(btrim(a #>> '{}')) not between 1 and 40) then
        raise exception 'A poll needs a question and 2 to 4 answers' using errcode = '22023';
      end if;
    elsif v_kind = 'mention' then
      v_person := (v_data ->> 'user_id')::uuid;
      select nullif(btrim(p.username), '') into v_name
        from public.profiles p where p.id = v_person and public.can_view_account(p.id);
      -- Gone, or blocked since: the rest of the post can still be saved.
      if v_name is null then
        continue;
      end if;
      -- The name comes from the account, never from the app.
      v_data := v_data || jsonb_build_object('title', v_name);
    elsif char_length(btrim(coalesce(v_data ->> 'title', ''))) not between 1 and 120 then
      raise exception 'This sticker has no name' using errcode = '22023';
    end if;
    if v_kind = 'slider'
       and char_length(coalesce(v_data ->> 'emoji', '')) not between 1 and 16 then
      raise exception 'A slider needs an emoji' using errcode = '22023';
    end if;
    if v_kind = 'location' and v_data ? 'lat' and not coalesce(
         case when jsonb_typeof(v_data -> 'lat') = 'number'
               and jsonb_typeof(v_data -> 'lng') = 'number'
              then abs((v_data ->> 'lat')::numeric) <= 90
               and abs((v_data ->> 'lng')::numeric) <= 180 end, false) then
      raise exception 'This place is not on the map' using errcode = '22023';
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
                  and (s.kind <> v_kind or s.data <> v_data)
                  and (exists (select 1 from public.poll_votes v where v.sticker_id = s.id)
                       or exists (select 1 from public.slider_votes v where v.sticker_id = s.id)
                       or exists (select 1 from public.sticker_answers a where a.sticker_id = s.id))) then
      raise exception 'People have already answered' using errcode = '22023';
    end if;
    insert into public.media_stickers
      (id, post_id, story_id, position, kind, x, y, width, rotation, z, data, mentioned_user_id)
    values (v_id, p_post_id, p_story_id,
            coalesce((v_item ->> 'position')::smallint, 0), v_kind,
            (v_item ->> 'x')::real, (v_item ->> 'y')::real,
            (v_item ->> 'width')::real,
            coalesce((v_item ->> 'rotation')::real, 0), v_order, v_data, v_person)
    on conflict (id) do update
      set position = excluded.position, kind = excluded.kind, x = excluded.x,
          y = excluded.y, width = excluded.width, rotation = excluded.rotation,
          z = excluded.z, data = excluded.data,
          mentioned_user_id = excluded.mentioned_user_id;
    v_ids := v_ids || v_id;
    v_order := v_order + 1;
  end loop;

  delete from public.media_stickers
   where (post_id = p_post_id or story_id = p_story_id) and not (id = any (v_ids));

  -- Tells people once that they were mentioned, and takes it back with the card.
  delete from public.notifications n
   where n.type = 'mention' and n.actor_id = v_uid
     and (n.post_id = p_post_id or n.story_id = p_story_id)
     and not exists (select 1 from public.media_stickers s
                      where (s.post_id = p_post_id or s.story_id = p_story_id)
                        and s.mentioned_user_id = n.recipient_id);
  insert into public.notifications (recipient_id, actor_id, type, post_id, story_id)
  select distinct s.mentioned_user_id, v_uid, 'mention', p_post_id, p_story_id
    from public.media_stickers s
   where (s.post_id = p_post_id or s.story_id = p_story_id)
     and s.mentioned_user_id is not null
     and s.mentioned_user_id <> v_uid
     and not (s.mentioned_user_id = any (v_before))
  on conflict do nothing;
end;
$$;

-- Who placed this sticker, or null when the person may not use it.
create or replace function public.sticker_author(p_sticker_id uuid, p_kind text)
returns uuid
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(p.user_id, st.user_id)
    from public.media_stickers s
    left join public.posts p on p.id = s.post_id
    left join public.stories st on st.id = s.story_id
   where s.id = p_sticker_id and s.kind = p_kind
     and auth.uid() is not null
     and ((p.id is not null and not p.deleted and public.can_view_account(p.user_id))
          or (st.id is not null
              and (st.expires_at > now() or st.user_id = auth.uid())
              and public.can_view_story_author(st.user_id)));
$$;

-- For a question: how many answers its author has, and how many the person sent.
-- For a slider: the outcome, for its author and for people who moved it.
create or replace function public.sticker_numbers(p_sticker_ids uuid[])
returns table (sticker_id uuid, total integer, average real, mine real, own boolean)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select s.id,
         (select count(*)::integer from public.sticker_answers a
           where a.sticker_id = s.id
             and (a.user_id = auth.uid()
                  or (w.author = auth.uid() and public.can_view_account(a.user_id)))),
         null::real, null::real, w.author = auth.uid()
    from public.media_stickers s
    cross join lateral (select public.sticker_author(s.id, 'question') as author) w
   where s.id = any (p_sticker_ids[1:100]) and s.kind = 'question'
     and w.author is not null
  union all
  select s.id, n.total, n.average, n.mine, w.author = auth.uid()
    from public.media_stickers s
    cross join lateral (select public.sticker_author(s.id, 'slider') as author) w
    cross join lateral (
      select count(*)::integer as total, avg(v.value)::real as average,
             max(v.value) filter (where v.user_id = auth.uid()) as mine
        from public.slider_votes v where v.sticker_id = s.id) n
   where s.id = any (p_sticker_ids[1:100]) and s.kind = 'slider'
     and w.author is not null
     and (w.author = auth.uid() or n.mine is not null);
$$;

-- One place for each person, who may change it. Returns the new numbers.
create or replace function public.move_slider(p_sticker_id uuid, p_value real)
returns table (sticker_id uuid, total integer, average real, mine real, own boolean)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
begin
  if public.sticker_author(p_sticker_id, 'slider') is null
     or p_value is null or not (p_value between 0 and 1) then
    raise exception 'You cannot answer here' using errcode = '42501';
  end if;
  insert into public.slider_votes (sticker_id, user_id, value)
  values (p_sticker_id, auth.uid(), p_value)
  on conflict (sticker_id, user_id) do update set value = excluded.value;
  return query select * from public.sticker_numbers(array[p_sticker_id]);
end;
$$;

-- Up to five answers for each person. Its author is told about the first.
create or replace function public.answer_question(p_sticker_id uuid, p_body text)
returns table (sticker_id uuid, total integer, average real, mine real, own boolean)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_author uuid := public.sticker_author(p_sticker_id, 'question');
begin
  if v_author is null or v_author = v_uid then
    raise exception 'You cannot answer here' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_body, ''))) not between 1 and 300 then
    raise exception 'Write up to 300 characters' using errcode = '22023';
  end if;
  -- One after another, so that nobody gets past the limit.
  perform pg_advisory_xact_lock(hashtextextended(p_sticker_id::text || v_uid::text, 0));
  if (select count(*) from public.sticker_answers a
       where a.sticker_id = p_sticker_id and a.user_id = v_uid) >= 5 then
    raise exception 'You already sent five answers' using errcode = 'P0001';
  end if;
  insert into public.sticker_answers (sticker_id, user_id, body)
  values (p_sticker_id, v_uid, btrim(p_body));
  insert into public.notifications (recipient_id, actor_id, type, post_id, story_id)
  select v_author, v_uid, 'answer', s.post_id, s.story_id
    from public.media_stickers s where s.id = p_sticker_id
  on conflict do nothing;
  return query select * from public.sticker_numbers(array[p_sticker_id]);
end;
$$;

-- What people wrote, newest first. Only for the author of the question.
create or replace function public.question_answers(p_sticker_id uuid)
returns table (id uuid, user_id uuid, username text, photo_url text, body text, created_at timestamptz)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select a.id, a.user_id, p.username, p.photo_url, a.body, a.created_at
    from public.sticker_answers a
    join public.profiles p on p.id = a.user_id
   where a.sticker_id = p_sticker_id
     and public.sticker_author(p_sticker_id, 'question') = auth.uid()
     and public.can_view_account(a.user_id)
   order by a.created_at desc
   limit 200;
$$;

create or replace function public.delete_question_answer(p_answer_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  delete from public.sticker_answers a
   where a.id = p_answer_id
     and public.sticker_author(a.sticker_id, 'question') = auth.uid();
  if not found then
    raise exception 'This is not yours' using errcode = '42501';
  end if;
end;
$$;

revoke execute on function public.sticker_author(uuid, text) from public, anon, authenticated;
revoke execute on function public.sticker_numbers(uuid[]) from public, anon;
revoke execute on function public.move_slider(uuid, real) from public, anon;
revoke execute on function public.answer_question(uuid, text) from public, anon;
revoke execute on function public.question_answers(uuid) from public, anon;
revoke execute on function public.delete_question_answer(uuid) from public, anon;
grant execute on function public.sticker_numbers(uuid[]) to authenticated;
grant execute on function public.move_slider(uuid, real) to authenticated;
grant execute on function public.answer_question(uuid, text) to authenticated;
grant execute on function public.question_answers(uuid) to authenticated;
grant execute on function public.delete_question_answer(uuid) to authenticated;

notify pgrst, 'reload schema';
