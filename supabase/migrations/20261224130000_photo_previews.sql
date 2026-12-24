-- A tiny blurred picture (about 30 characters) shown until the photo arrives.
alter table public.posts add column if not exists media_blurhash text;
alter table public.post_media add column if not exists blurhash text;

alter table public.posts drop constraint if exists posts_media_blurhash_check;
alter table public.posts add constraint posts_media_blurhash_check
  check (media_blurhash is null or length(media_blurhash) between 6 and 100);
alter table public.post_media drop constraint if exists post_media_blurhash_check;
alter table public.post_media add constraint post_media_blurhash_check
  check (blurhash is null or length(blurhash) between 6 and 100);

-- A replaced photo must not keep the old preview either.
create or replace function public.clear_replaced_post_media_size()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if (new.legacy_photo_url, new.legacy_video_url, new.photo_asset_id, new.video_asset_id)
       is distinct from
     (old.legacy_photo_url, old.legacy_video_url, old.photo_asset_id, old.video_asset_id) then
    if (new.media_width, new.media_height)
         is not distinct from (old.media_width, old.media_height) then
      new.media_width := null;
      new.media_height := null;
    end if;
    if new.media_blurhash is not distinct from old.media_blurhash then
      new.media_blurhash := null;
    end if;
  end if;
  return new;
end;
$$;

-- One more column in the answer, which needs a new function.
drop function if exists public.post_media_sizes(uuid[]);
create function public.post_media_sizes(p_post_ids uuid[])
returns table (post_id uuid, width integer, height integer, blurhash text)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  select p.id,
         case when p.media_width is not null then p.media_width else ma.width end,
         case when p.media_width is not null then p.media_height else ma.height end,
         p.media_blurhash
    from public.posts p
    left join public.media_assets ma on ma.id = coalesce(p.video_asset_id, p.photo_asset_id)
   where p.id = any (p_post_ids[1:100])
     and ((p.media_width is not null) or (ma.width > 0 and ma.height > 0)
          or p.media_blurhash is not null);
$$;

revoke execute on function public.post_media_sizes(uuid[]) from public;
grant execute on function public.post_media_sizes(uuid[]) to anon, authenticated;

create or replace function public.set_post_media(p_post_id uuid, p_items jsonb)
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
   where id = p_post_id and user_id = v_uid and not deleted
   for update;
  if not found then
    raise exception 'Post was not found or is not yours' using errcode = '42501';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 9 then
    raise exception 'A post can have up to 10 photos and videos' using errcode = '22023';
  end if;
  if exists (
    select 1
      from jsonb_array_elements(p_items) item,
           unnest(array[item ->> 'photo_url', item ->> 'video_url', item ->> 'video_thumbnail']) address
     where address <> '' and (address not like 'https://_%' or length(address) > 2000)
  ) then
    raise exception 'Unusable address' using errcode = '22023';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_items) item
     where nullif(item ->> 'video_asset_id', '') is not null
       and not exists (
         select 1 from public.media_assets ma
          where ma.id = (item ->> 'video_asset_id')::uuid and ma.owner_id = v_uid)
  ) then
    raise exception 'That video is not yours' using errcode = '42501';
  end if;

  delete from public.post_media where post_id = p_post_id;
  insert into public.post_media
    (post_id, position, photo_url, video_url, video_thumbnail, video_asset_id, width, height, blurhash)
  select p_post_id, place,
         coalesce(item ->> 'photo_url', ''),
         coalesce(item ->> 'video_url', ''),
         coalesce(item ->> 'video_thumbnail', ''),
         nullif(item ->> 'video_asset_id', '')::uuid,
         (item ->> 'width')::integer,
         (item ->> 'height')::integer,
         nullif(item ->> 'blurhash', '')
    from jsonb_array_elements(p_items) with ordinality as list (item, place);
end;
$$;

notify pgrst, 'reload schema';
