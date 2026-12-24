-- Tags at a place in the photo, who may tag whom, and @names in texts.

alter table public.profiles
  add column if not exists tag_permission text not null default 'everyone';
alter table public.profiles drop constraint if exists profiles_tag_permission_check;
alter table public.profiles add constraint profiles_tag_permission_check
  check (tag_permission in ('everyone', 'following', 'nobody'));

-- Without a place the person is only in the list, as before.
alter table public.post_tags
  add column if not exists position smallint not null default 0,
  add column if not exists x real,
  add column if not exists y real;
alter table public.post_tags drop constraint if exists post_tags_place_check;
alter table public.post_tags add constraint post_tags_place_check check (
  position between 0 and 9
  and ((x is null and y is null)
       or (x is not null and y is not null and x between 0 and 1 and y between 0 and 1))
);

-- Whoever took their name off a post is not put on it again.
create table if not exists public.post_tag_removals (
  post_id uuid not null references public.posts (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);
create index if not exists ix_post_tag_removals_user_id on public.post_tag_removals (user_id);
alter table public.post_tag_removals enable row level security;
revoke all on public.post_tag_removals from anon, authenticated;

create or replace function public.may_tag(p_author uuid, p_person uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select p_author is not null
     and p_author <> p_person
     and not exists (
       select 1 from public.user_blocks b
        where (b.blocker_id = p_author and b.blocked_id = p_person)
           or (b.blocker_id = p_person and b.blocked_id = p_author))
     and exists (
       select 1 from public.profiles p
        where p.id = p_person
          and (p.tag_permission = 'everyone'
               or (p.tag_permission = 'following' and exists (
                     select 1 from public.follows f
                      where f.follower_id = p_person and f.followee_id = p_author))));
$$;
revoke execute on function public.may_tag(uuid, uuid) from public, anon, authenticated;

-- Also for older app versions, which write the table directly. A person who
-- cannot be tagged is left out; the rest of the post is still saved.
create or replace function public.guard_post_tag()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_author uuid;
begin
  select user_id into v_author from public.posts where id = new.post_id;
  if not public.may_tag(v_author, new.user_id)
     or exists (select 1 from public.post_tag_removals r
                 where r.post_id = new.post_id and r.user_id = new.user_id) then
    return null;
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_post_tag() from public, anon, authenticated;
drop trigger if exists post_tags_guard on public.post_tags;
create trigger post_tags_guard before insert on public.post_tags
for each row execute function public.guard_post_tag();

create or replace function public.remember_tag_removal()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() = old.user_id and exists (
       select 1 from public.posts p where p.id = old.post_id and p.user_id <> old.user_id) then
    insert into public.post_tag_removals (post_id, user_id)
    values (old.post_id, old.user_id) on conflict do nothing;
  end if;
  return old;
end;
$$;
revoke execute on function public.remember_tag_removal() from public, anon, authenticated;
drop trigger if exists post_tags_remember_removal on public.post_tags;
create trigger post_tags_remember_removal after delete on public.post_tags
for each row execute function public.remember_tag_removal();

-- A blocked person is not shown on posts either.
drop policy if exists "tags readable" on public.post_tags;
create policy "tags readable" on public.post_tags for select to authenticated
  using (user_id = (select auth.uid())
         or (public.can_view_account(user_id)
             and exists (select 1 from public.posts p where p.id = post_id)));

-- Replaces all tags of an own post. Who stays keeps the old notification.
create or replace function public.set_post_tags(p_post_id uuid, p_tags jsonb)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  perform 1 from public.posts
   where id = p_post_id and user_id = v_uid and not deleted for update;
  if not found then
    raise exception 'Post was not found or is not yours' using errcode = '42501';
  end if;
  if p_tags is null or jsonb_typeof(p_tags) <> 'array' or jsonb_array_length(p_tags) > 20 then
    raise exception 'Up to 20 people' using errcode = '22023';
  end if;

  delete from public.post_tags t
   where t.post_id = p_post_id
     and not exists (select 1 from jsonb_array_elements(p_tags) i
                      where (i ->> 'user_id')::uuid = t.user_id);
  update public.post_tags t
     set position = coalesce((i ->> 'position')::smallint, 0),
         x = (i ->> 'x')::real, y = (i ->> 'y')::real
    from jsonb_array_elements(p_tags) i
   where t.post_id = p_post_id and t.user_id = (i ->> 'user_id')::uuid;
  insert into public.post_tags (post_id, user_id, position, x, y)
  select distinct on ((i ->> 'user_id')::uuid)
         p_post_id, (i ->> 'user_id')::uuid,
         coalesce((i ->> 'position')::smallint, 0), (i ->> 'x')::real, (i ->> 'y')::real
    from jsonb_array_elements(p_tags) i
   where not exists (select 1 from public.post_tags t
                      where t.post_id = p_post_id and t.user_id = (i ->> 'user_id')::uuid);
end;
$$;
revoke execute on function public.set_post_tags(uuid, jsonb) from public, anon;
grant execute on function public.set_post_tags(uuid, jsonb) to authenticated;

create or replace function public.post_tag_people(p_post_ids uuid[])
returns table (post_id uuid, user_id uuid, username text, display_name text,
               photo_url text, "position" smallint, x real, y real)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  select t.post_id, t.user_id, p.username, p.display_name, p.photo_url,
         t.position, t.x, t.y
    from public.post_tags t join public.profiles p on p.id = t.user_id
   where t.post_id = any (p_post_ids[1:100])
   order by t.post_id, t.position, p.username;
$$;
revoke execute on function public.post_tag_people(uuid[]) from public, anon;
grant execute on function public.post_tag_people(uuid[]) to authenticated;

-- People for a tag or an @name: those I follow first. Blocked ones never.
create or replace function public.find_people(
  p_query text default '', p_to_tag boolean default false, p_limit integer default 20)
returns table (user_id uuid, username text, display_name text, photo_url text)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  with q as (
    select replace(replace(replace(lower(btrim(coalesce(p_query, ''))),
             '\', '\\'), '%', '\%'), '_', '\_') as text)
  select p.id, p.username, p.display_name, p.photo_url
    from public.profiles p, q
   where auth.uid() is not null
     and p.id <> auth.uid()
     and btrim(coalesce(p.username, '')) <> ''
     and (lower(p.username) like q.text || '%'
          or lower(coalesce(p.display_name, '')) like q.text || '%'
          or lower(coalesce(p.display_name, '')) like '% ' || q.text || '%')
     and public.can_view_account(p.id)
     and (not p_to_tag or public.may_tag(auth.uid(), p.id))
   order by exists (select 1 from public.follows f
                     where f.follower_id = auth.uid() and f.followee_id = p.id) desc,
            lower(p.username)
   limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;
revoke execute on function public.find_people(text, boolean, integer) from public, anon;
grant execute on function public.find_people(text, boolean, integer) to authenticated;

-- #words of a caption, in small letters and each once.
create or replace function public.caption_hashtags(p_caption text)
returns text[]
language sql
immutable
parallel safe
set search_path = pg_catalog
as $$
  select coalesce(array_agg(distinct lower(m[1])), '{}')
    from regexp_matches(coalesce(p_caption, ''), '#([[:alnum:]_]{1,60})', 'g') m;
$$;
create index if not exists ix_posts_caption_hashtags
  on public.posts using gin (public.caption_hashtags(caption)) where not deleted;

create or replace function public.posts_by_hashtag(
  p_tag text, p_before timestamptz default null, p_limit integer default 30)
returns setof public.posts
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  select p.* from public.posts p
   where not p.deleted
     and public.caption_hashtags(p.caption) @> array[lower(p_tag)]
     and (p_before is null or p.created_at < p_before)
   order by p.created_at desc
   limit least(greatest(coalesce(p_limit, 30), 1), 60);
$$;
revoke execute on function public.posts_by_hashtag(text, timestamptz, integer) from public, anon;
grant execute on function public.posts_by_hashtag(text, timestamptz, integer) to authenticated;

-- Tells people that their @name is in a caption or a comment. A failure here
-- never stops the post or the comment itself.
create or replace function public.notify_mentions()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_text text;
  v_before text := '';
  v_post uuid;
  v_comment uuid;
begin
  begin
    if tg_table_name = 'comments' then
      v_text := new.body; v_post := new.post_id; v_comment := new.id;
    else
      if new.deleted then return new; end if;
      v_text := new.caption; v_post := new.id;
      if tg_op = 'UPDATE' then v_before := coalesce(old.caption, ''); end if;
    end if;
    if v_text is null or position('@' in v_text) = 0 then return new; end if;
    insert into public.notifications (recipient_id, actor_id, type, post_id, comment_id)
    select p.id, new.user_id, 'mention', v_post, v_comment
      from (select distinct lower(m[1]) as name
              from regexp_matches(v_text, '(?:^|[^[:alnum:]_@.])@([A-Za-z0-9_]{3,30})(?![A-Za-z0-9_])', 'g') m
             limit 10) named
      join public.profiles p on lower(btrim(p.username)) = named.name
     where p.id <> new.user_id
       and named.name not in (
         select lower(m[1]) from regexp_matches(v_before,
           '(?:^|[^[:alnum:]_@.])@([A-Za-z0-9_]{3,30})(?![A-Za-z0-9_])', 'g') m)
       and not exists (
         select 1 from public.user_blocks b
          where (b.blocker_id = p.id and b.blocked_id = new.user_id)
             or (b.blocker_id = new.user_id and b.blocked_id = p.id))
    on conflict do nothing;
  exception when others then
    raise warning 'Mentions were not sent: %', sqlerrm;
  end;
  return new;
end;
$$;
revoke execute on function public.notify_mentions() from public, anon, authenticated;
drop trigger if exists posts_notify_mentions on public.posts;
create trigger posts_notify_mentions after insert or update of caption on public.posts
for each row execute function public.notify_mentions();
drop trigger if exists comments_notify_mentions on public.comments;
create trigger comments_notify_mentions after insert on public.comments
for each row execute function public.notify_mentions();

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
    if v_kind = 'countdown'
       and (p_story_id is null
            or coalesce(v_data ->> 'at', '') !~ '^20\d\d-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z$') then
      raise exception 'A countdown needs a story and a time' using errcode = '22023';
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
     -- Someone named in the text keeps the notification.
     and n.recipient_id = any (v_before)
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

-- A countdown to a day and time, only in stories.
alter table public.media_stickers
  drop constraint if exists media_stickers_kind_check,
  add constraint media_stickers_kind_check check (kind in
    ('poll', 'workout', 'meal', 'record', 'location', 'mention', 'question', 'slider',
     'countdown'));

notify pgrst, 'reload schema';
