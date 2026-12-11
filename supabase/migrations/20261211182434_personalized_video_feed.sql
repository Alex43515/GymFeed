-- Personal viewing signals stay scoped to the signed-in viewer.
-- A row summarizes the last observed playback for one video.
create table public.feed_video_watches (
  viewer_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid references public.posts(id) on delete cascade,
  training_id uuid references public.user_trainings(id) on delete cascade,
  watched_ms integer not null,
  duration_ms integer not null check (duration_ms between 1 and 86400000),
  skipped boolean not null,
  seen_at timestamptz not null default now(),
  check (num_nonnulls(post_id, training_id) = 1),
  check (watched_ms between 1 and duration_ms),
  constraint feed_video_watches_target unique nulls not distinct (viewer_id, post_id, training_id)
);

create index feed_video_watches_recency_idx on public.feed_video_watches (viewer_id, seen_at desc);
create index feed_video_watches_post_idx on public.feed_video_watches (post_id) where post_id is not null;
create index feed_video_watches_training_idx on public.feed_video_watches (training_id) where training_id is not null;
create index feed_post_likes_recent_idx on public.post_likes (user_id, created_at desc);
create index feed_comments_recent_idx on public.comments (user_id, created_at desc);
create index feed_bookmarks_recent_idx on public.bookmarks (user_id, created_at desc);

alter table public.feed_video_watches enable row level security;
revoke all on public.feed_video_watches from public, anon, authenticated;
grant select, insert, update on public.feed_video_watches to authenticated;
create policy feed_video_watches_read on public.feed_video_watches
  for select to authenticated using ((select auth.uid()) = viewer_id);
create policy feed_video_watches_write on public.feed_video_watches
  for insert to authenticated with check (
    (select auth.uid()) = viewer_id and (
      exists (select 1 from public.posts p where p.id = post_id and not p.deleted
              and (p.video_asset_id is not null or nullif(p.legacy_video_url, '') is not null))
      or exists (select 1 from public.user_trainings t where t.id = training_id
                 and (t.video_asset_id is not null or nullif(t.legacy_video_url, '') is not null))
    )
  );
create policy feed_video_watches_update on public.feed_video_watches
  for update to authenticated using ((select auth.uid()) = viewer_id)
  with check (
    (select auth.uid()) = viewer_id and (
      exists (select 1 from public.posts p where p.id = post_id and not p.deleted
              and (p.video_asset_id is not null or nullif(p.legacy_video_url, '') is not null))
      or exists (select 1 from public.user_trainings t where t.id = training_id
                 and (t.video_asset_id is not null or nullif(t.legacy_video_url, '') is not null))
    )
  );

create function public.record_feed_video_watch(
  p_post_id uuid, p_training_id uuid, p_watched_ms integer, p_duration_ms integer, p_skipped boolean
)
returns void
language sql volatile security invoker set search_path = ''
as $$
  insert into public.feed_video_watches (viewer_id, post_id, training_id, watched_ms, duration_ms, skipped)
  values ((select auth.uid()), p_post_id, p_training_id, p_watched_ms, p_duration_ms, p_skipped)
  on conflict on constraint feed_video_watches_target do update set
    watched_ms = excluded.watched_ms, duration_ms = excluded.duration_ms,
    skipped = excluded.skipped, seen_at = now();
$$;

-- A prefix keeps categories separate from literal hashtags.
create function public.feed_topics_v1(p_text text, p_category text default '')
returns text[]
language sql immutable security invoker set search_path = ''
as $$
  select array(
    select distinct '#' || lower(m[1])
    from regexp_matches(left(coalesce(p_text,''), 4000),
      '(?:^|[^[:alnum:]_#])#([[:alnum:]_]{1,48})', 'g') as m
    order by 1 limit 12
  ) || case when trim(coalesce(p_category,'')) <> ''
    then array['category:' || lower(trim(p_category))] else array[]::text[] end;
$$;

create function public.feed_interest_signals_v1()
returns table (creator_id uuid, topics text[], weight double precision)
language sql stable security invoker set search_path = ''
as $$
  with viewer as (select auth.uid() as id),
  actions as (
    (select w.post_id, w.training_id,
            case when w.skipped then -1.1
                 when w.watched_ms::float8 / w.duration_ms >= 0.8 then 2.6
                 when w.watched_ms >= 3000 then 1.2 else 0.2 end as weight,
            w.seen_at as at
       from public.feed_video_watches w, viewer v
       where w.viewer_id = v.id and w.seen_at > now() - interval '30 days'
       order by w.seen_at desc limit 100)
    union all
    (select l.post_id, null::uuid, 2.5, l.created_at from public.post_likes l, viewer v
       where l.user_id = v.id and l.created_at > now() - interval '30 days'
       order by l.created_at desc limit 60)
    union all
    (select b.post_id, b.training_id, 3.5, b.created_at from public.bookmarks b, viewer v
       where b.user_id = v.id and b.created_at > now() - interval '30 days'
       order by b.created_at desc limit 60)
    union all
    (select c.post_id, null::uuid, 2.0, c.created_at from public.comments c, viewer v
       where c.user_id = v.id and c.created_at > now() - interval '30 days'
       order by c.created_at desc limit 60)
    union all
    -- Older workout likes have no timestamp. Limit their influence and use them
    -- only for clips created within the same recommendation window.
    (select null::uuid, l.training_id, 2.5, t.created_at
       from public.training_likes l join public.user_trainings t on t.id = l.training_id, viewer v
       where l.user_id = v.id and t.created_at > now() - interval '30 days'
       order by t.created_at desc limit 60)
  )
  select coalesce(p.user_id, t.user_id),
         case when p.id is not null then public.feed_topics_v1(
                     p.caption, case when p.food_post then 'nutrition' else '' end)
              else public.feed_topics_v1(t.title || ' ' || t.description, t.category) end,
         a.weight::float8 * exp(-extract(epoch from now() - a.at)::float8 / 1209600)
  from actions a
  cross join viewer v
  left join public.posts p on p.id = a.post_id and not p.deleted
  left join public.user_trainings t on t.id = a.training_id
  where coalesce(p.user_id, t.user_id) <> v.id;
$$;

-- The original feed_page remains available to installed clients. A bounded pool
-- per section limits per-request work. Excluding delivered IDs lets refreshed
-- preferences affect the next page without duplicating already loaded posts.
create function public.personalized_home_v1(p_exclude uuid[] default '{}', p_limit integer default 10)
returns table(
  post_id uuid, created_at timestamptz, caption text, photo_url text,
  video_url text, video_thumbnail text, blurhash text, food_post boolean,
  allow_comments boolean, allow_likes boolean, location text,
  call_to_action_enabled boolean, call_to_action_text text,
  call_to_action_link text, food_title text, food_description text,
  recipe text, nutrition_facts text, cooking_time text, meal_type text,
  calories integer, protein integer, fats text, carbs text,
  tagged_user_ids uuid[], like_count integer, comment_count integer,
  liked_by_me boolean, author_id uuid, author_username text,
  author_display_name text, author_photo_url text, feed_section text
)
language sql
stable
security invoker
set search_path = ''
as $function$
  with me as (select auth.uid() as uid),
  my_follows as (
    select f.followee_id from public.follows f, me where f.follower_id = me.uid
  ),
  signals as materialized (select * from public.feed_interest_signals_v1()),
  creators as (
    select creator_id, greatest(-3, least(7, sum(weight))) as score
    from signals group by creator_id
  ),
  interests as (
    select topic, greatest(-3, least(8, sum(weight))) as score
    from signals cross join lateral unnest(topics) as topic group by topic
  ),
  candidates as (
    (select p.*, 0 as section_rank from public.posts p, me
       where not p.deleted and (p.user_id = me.uid or p.user_id in (select followee_id from my_follows))
       order by p.created_at desc, p.id desc limit 240)
    union all
    (select p.*, 1 as section_rank from public.posts p, me
       where not p.deleted and p.user_id <> me.uid
         and p.user_id not in (select followee_id from my_follows)
       order by p.created_at desc, p.id desc limit 240)
  ),
  ranked as (
    select p.*,
      greatest(0, 7 - extract(epoch from now() - p.created_at) / 86400 * 0.45)
      + least(4, ln(1 + greatest(0, p.like_count + 2 * p.comment_count)))
      + coalesce(c.score, 0) * 0.45
      + (select greatest(-3, least(9, coalesce(sum(i.score), 0)))
           from interests i where i.topic = any(public.feed_topics_v1(
             p.caption, case when p.food_post then 'nutrition' else '' end)))
      - case when w.skipped then 6 when w.seen_at is not null then 4 else 0 end
      as score
    from candidates p
    left join creators c on c.creator_id = p.user_id
    left join public.feed_video_watches w on w.viewer_id = (select uid from me)
      and w.post_id = p.id and w.seen_at > now() - interval '7 days'
    where not (p.id = any(coalesce(p_exclude, '{}')))
  ),
  diversified as (
    select p.*, row_number() over (partition by p.section_rank, p.user_id
      order by p.score desc, p.created_at desc, p.id) as creator_position
    from ranked p
  )
  select p.id, p.created_at, p.caption,
         coalesce(ma_photo.storage_path, p.legacy_photo_url),
         coalesce(nullif(ma_video.playback_url, ''), p.legacy_video_url),
         coalesce(nullif(ma_video.thumbnail_url, ''), p.video_thumbnail),
         coalesce(ma_photo.blurhash, ma_video.blurhash, ''),
         p.food_post, p.allow_comments, p.allow_likes,
         p.location, p.call_to_action_enabled, p.call_to_action_text,
         p.call_to_action_link, p.food_title, p.food_description, p.recipe,
         p.nutrition_facts, p.cooking_time, p.meal_type, p.calories,
         p.protein, p.fats, p.carbs,
         coalesce((select array_agg(pt.user_id order by pt.user_id)
                     from public.post_tags pt where pt.post_id = p.id), '{}'),
         p.like_count, p.comment_count,
         exists (select 1 from public.post_likes pl
                  where pl.post_id = p.id and pl.user_id = (select uid from me)),
         pr.id, pr.username, pr.display_name, pr.photo_url,
         case when p.section_rank = 0 then 'following' else 'suggested' end
    from diversified p
    join public.profiles pr on pr.id = p.user_id
    left join public.media_assets ma_photo on ma_photo.id = p.photo_asset_id
    left join public.media_assets ma_video on ma_video.id = p.video_asset_id
   order by p.section_rank, p.score - least(9, (p.creator_position - 1) * 1.5) desc,
            p.created_at desc, p.id
   limit greatest(0, least(coalesce(p_limit, 10), 50));
$function$;

create function public.personalized_fitclips_v1(p_exclude uuid[] default '{}', p_limit integer default 12)
returns table (training_id uuid)
language sql stable security invoker set search_path = ''
as $$
  with me as (select auth.uid() as uid),
  signals as materialized (select * from public.feed_interest_signals_v1()),
  creators as (
    select creator_id, greatest(-3, least(7, sum(weight))) as score
    from signals group by creator_id
  ),
  interests as (
    select topic, greatest(-3, least(8, sum(weight))) as score
    from signals cross join lateral unnest(topics) as topic group by topic
  ),
  candidates as (
    select t.* from public.user_trainings t
    where (t.video_asset_id is not null or t.legacy_video_url <> '')
      and (nullif(t.legacy_video_url, '') is not null or exists (
        select 1 from public.media_assets a
        where a.id = t.video_asset_id and nullif(a.playback_url, '') is not null
      ))
    order by t.created_at desc, t.id desc limit 360
  ),
  ranked as (
    select t.id, t.user_id, t.created_at, w.seen_at,
      greatest(0, 6 - extract(epoch from now() - t.created_at) / 86400 * 0.35)
      + least(3, ln(1 + greatest(0, t.like_count)))
      + case when f.followee_id is not null then 2 else 0 end
      + coalesce(c.score, 0) * 0.45
      + (select greatest(-4, least(10, coalesce(sum(i.score), 0))) from interests i
          where i.topic = any(public.feed_topics_v1(t.title || ' ' || t.description, t.category)))
      - case when w.skipped then 6 else 0 end as score
    from candidates t
    cross join me
    left join public.follows f on f.follower_id = me.uid and f.followee_id = t.user_id
    left join creators c on c.creator_id = t.user_id
    left join public.feed_video_watches w on w.viewer_id = me.uid
      and w.training_id = t.id and w.seen_at > now() - interval '14 days'
    where not (t.id = any(coalesce(p_exclude, '{}')))
  ),
  diversified as (
    select r.*, row_number() over (partition by r.user_id
      order by (r.seen_at is null) desc, r.score desc, r.created_at desc, r.id) as creator_position
    from ranked r
  )
  select r.id from diversified r
  order by (r.seen_at is null) desc, r.score - least(9, (r.creator_position - 1) * 1.5) desc,
           r.created_at desc, r.id
  limit greatest(0, least(coalesce(p_limit, 12), 50));
$$;

revoke all on function public.record_feed_video_watch(uuid, uuid, integer, integer, boolean),
  public.feed_topics_v1(text, text), public.feed_interest_signals_v1(),
  public.personalized_home_v1(uuid[], integer), public.personalized_fitclips_v1(uuid[], integer)
  from public, anon;
grant execute on function public.record_feed_video_watch(uuid, uuid, integer, integer, boolean),
  public.feed_topics_v1(text, text), public.feed_interest_signals_v1(),
  public.personalized_home_v1(uuid[], integer), public.personalized_fitclips_v1(uuid[], integer)
  to authenticated;
