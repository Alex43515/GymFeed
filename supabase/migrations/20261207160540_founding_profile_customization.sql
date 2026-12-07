create function public.profile_pins_owned(owner_id uuid, ids uuid[]) returns boolean
language sql stable security invoker set search_path = '' as $$
  select cardinality(ids) <= 3 and cardinality(ids) = (select count(distinct x) from unnest(ids) x)
    and not exists(select 1 from unnest(ids) x where not exists (
      select 1 from public.posts p where p.id=x and p.user_id=owner_id and p.deleted=false));
$$;
revoke all on function public.profile_pins_owned(uuid,uuid[]) from public;
grant execute on function public.profile_pins_owned(uuid,uuid[]) to authenticated,service_role;
create table public.profile_customizations (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  background_color text not null default '#FFFFFF' check (background_color in ('#FFFFFF','#E9F7EF','#EAF0FF','#F3ECFF','#FFF0F3','#FFF5DA')),
  accent_color text not null default '#176D43' check (accent_color in ('#176D43','#2457C5','#7041A6','#B12D53','#916600','#0F766E','#A14C00','#A52626')),
  cover_path text not null default '',
  badge_style text not null default 'gold' check (badge_style in ('gold','silver','glow')),
  stats_shown text[] not null default '{}' check (cardinality(stats_shown) in (0,3) and stats_shown <@ array['posts','followers','following','sessions','streak','volume','heaviest']::text[]),
  stats_snapshot jsonb not null default '{}' check (jsonb_typeof(stats_snapshot)='object' and octet_length(stats_snapshot::text)<=2000 and stats_snapshot - array['sessions','streak','volume','heaviest','unit','shared_at']::text[] = '{}'::jsonb),
  check (cardinality(stats_shown)=0 or (stats_shown[1]<>stats_shown[2] and stats_shown[1]<>stats_shown[3] and stats_shown[2]<>stats_shown[3])),
  tagline text not null default '' check (char_length(tagline) <= 100),
  gradient_color text not null default '' check (gradient_color in ('','#FFFFFF','#E9F7EF','#EAF0FF','#F3ECFF','#FFF0F3','#FFF5DA')),
  pinned_post_ids uuid[] not null default '{}' check (public.profile_pins_owned(user_id,pinned_post_ids)),
  check (cover_path = '' or (split_part(cover_path, '/', 1) = user_id::text and cover_path ~ '^[0-9a-f-]+/[0-9a-f-]+\.(jpg|png|webp)$'))
);
alter table public.profile_customizations enable row level security;
grant select on public.profile_customizations to anon, authenticated;
grant insert, update, delete on public.profile_customizations to authenticated;
create policy profile_style_read on public.profile_customizations for select to anon, authenticated using (true);
create policy profile_style_insert on public.profile_customizations for insert to authenticated with check (
  user_id = (select auth.uid()) and exists (select 1 from public.founding_members fm where fm.user_id = (select auth.uid())));
create policy profile_style_update on public.profile_customizations for update to authenticated using (
  user_id = (select auth.uid()) and exists (select 1 from public.founding_members fm where fm.user_id = (select auth.uid()))) with check (
  user_id = (select auth.uid()) and exists (select 1 from public.founding_members fm where fm.user_id = (select auth.uid())));
create policy profile_style_delete on public.profile_customizations for delete to authenticated using (user_id = (select auth.uid()));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('profile-covers','profile-covers',true,5242880,array['image/jpeg','image/png','image/webp']);
create policy founding_cover_insert on storage.objects for insert to authenticated with check (
  bucket_id='profile-covers' and (storage.foldername(name))[1]=(select auth.uid())::text
  and exists(select 1 from public.founding_members fm where fm.user_id=(select auth.uid())));
create policy founding_cover_select on storage.objects for select to authenticated using (
  bucket_id='profile-covers' and (storage.foldername(name))[1]=(select auth.uid())::text);
create policy founding_cover_delete on storage.objects for delete to authenticated using (
  bucket_id='profile-covers' and (storage.foldername(name))[1]=(select auth.uid())::text);
