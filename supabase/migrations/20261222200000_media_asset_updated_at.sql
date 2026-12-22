-- gymfeed-media-gc and gymfeed-media-reconcile (0005) both write updated_at,
-- a column media_assets never had, so every run failed. Add it and keep it
-- current; the two jobs then work unchanged.
alter table public.media_assets add column if not exists updated_at timestamptz;

-- Existing rows get their real age, not "just now".
update public.media_assets set updated_at = created_at where updated_at is null;

alter table public.media_assets
  alter column updated_at set default now(),
  alter column updated_at set not null;

create or replace function public.touch_media_asset_updated_at()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke execute on function public.touch_media_asset_updated_at() from public, anon, authenticated;

drop trigger if exists media_assets_touch_updated_at on public.media_assets;
create trigger media_assets_touch_updated_at
before update on public.media_assets
for each row execute function public.touch_media_asset_updated_at();

notify pgrst, 'reload schema';
