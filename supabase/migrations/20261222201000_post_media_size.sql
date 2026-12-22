-- Width and height of a post's photo or video, so the app can reserve the right
-- box before the media loads. Unknown stays null and the app measures it.
alter table public.posts
  add column if not exists media_width integer,
  add column if not exists media_height integer;

alter table public.posts drop constraint if exists posts_media_size_check;
alter table public.posts add constraint posts_media_size_check check (
  (media_width is null and media_height is null)
  or (media_width is not null and media_height is not null
      and media_width between 1 and 20000 and media_height between 1 and 20000)
);

-- A replaced photo or video must not keep the old size. Older app versions do
-- not send one, so the database clears it.
create or replace function public.clear_replaced_post_media_size()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if (new.legacy_photo_url, new.legacy_video_url, new.photo_asset_id, new.video_asset_id)
       is distinct from
     (old.legacy_photo_url, old.legacy_video_url, old.photo_asset_id, old.video_asset_id)
     and (new.media_width, new.media_height)
       is not distinct from (old.media_width, old.media_height) then
    new.media_width := null;
    new.media_height := null;
  end if;
  return new;
end;
$$;

revoke execute on function public.clear_replaced_post_media_size() from public, anon, authenticated;

drop trigger if exists posts_clear_replaced_media_size on public.posts;
create trigger posts_clear_replaced_media_size
before update on public.posts
for each row execute function public.clear_replaced_post_media_size();

-- Runs with the caller's rights, so row level security on posts still decides
-- which posts are visible.
create or replace function public.post_media_sizes(p_post_ids uuid[])
returns table (post_id uuid, width integer, height integer)
language sql
stable
security invoker
set search_path = public, pg_temp
as $$
  select p.id,
         case when p.media_width is not null then p.media_width else ma.width end,
         case when p.media_width is not null then p.media_height else ma.height end
    from public.posts p
    left join public.media_assets ma on ma.id = coalesce(p.video_asset_id, p.photo_asset_id)
   where p.id = any (p_post_ids[1:100])
     and ((p.media_width is not null) or (ma.width > 0 and ma.height > 0));
$$;

revoke execute on function public.post_media_sizes(uuid[]) from public;
grant execute on function public.post_media_sizes(uuid[]) to anon, authenticated;

notify pgrst, 'reload schema';
