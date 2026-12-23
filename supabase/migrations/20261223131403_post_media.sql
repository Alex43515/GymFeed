-- A post can have up to 10 photos and videos. The first one stays on the post
-- itself, so older app versions keep showing it. This table holds the others.
create table if not exists public.post_media (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  position smallint not null check (position between 1 and 9),
  photo_url text not null default '',
  video_url text not null default '',
  video_thumbnail text not null default '',
  video_asset_id uuid references public.media_assets (id) on delete set null,
  width integer,
  height integer,
  created_at timestamptz not null default now(),
  unique (post_id, position),
  constraint post_media_one_file check ((photo_url <> '') <> (video_url <> '')),
  constraint post_media_size_check check (
    (width is null and height is null)
    or (width is not null and height is not null
        and width between 1 and 20000 and height between 1 and 20000)
  )
);

create index if not exists ix_post_media_video_asset_id
  on public.post_media (video_asset_id) where video_asset_id is not null;

alter table public.post_media enable row level security;
revoke all on public.post_media from anon, authenticated;
grant select on public.post_media to authenticated;

-- Whoever may see the post may see all of it: the rules on posts decide.
drop policy if exists "post media readable with its post" on public.post_media;
create policy "post media readable with its post"
  on public.post_media for select to authenticated
  using (exists (select 1 from public.posts p where p.id = post_id));

-- Replaces everything after the first photo or video in one step, so a post is
-- never left with half of it. Only the author may do it.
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
    (post_id, position, photo_url, video_url, video_thumbnail, video_asset_id, width, height)
  select p_post_id, place,
         coalesce(item ->> 'photo_url', ''),
         coalesce(item ->> 'video_url', ''),
         coalesce(item ->> 'video_thumbnail', ''),
         nullif(item ->> 'video_asset_id', '')::uuid,
         (item ->> 'width')::integer,
         (item ->> 'height')::integer
    from jsonb_array_elements(p_items) with ordinality as list (item, place);
end;
$$;

revoke execute on function public.set_post_media(uuid, jsonb) from public, anon;
grant execute on function public.set_post_media(uuid, jsonb) to authenticated;

notify pgrst, 'reload schema';
