-- Every push in the language of the person who gets it. A phone tells its
-- language with set_push_language; until then it stays English, so the store
-- version of the app sees no difference.
alter table public.fcm_tokens
  add column if not exists locale text,
  add column if not exists locale_at timestamptz;
alter table public.fcm_tokens drop constraint if exists fcm_tokens_locale_check;
alter table public.fcm_tokens add constraint fcm_tokens_locale_check
  check (locale is null or locale in ('en', 'sr'));

create or replace function public.set_push_language(p_token text, p_locale text)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if p_locale is null or p_locale not in ('en', 'sr') then
    raise exception 'Unknown language' using errcode = '22023';
  end if;
  update public.fcm_tokens set locale = p_locale, locale_at = now()
   where token = btrim(p_token) and user_id = auth.uid();
  return found;
end $$;
revoke execute on function public.set_push_language(text, text) from public, anon;
grant execute on function public.set_push_language(text, text) to authenticated;

-- The language of the phone that was used last.
create or replace function public.push_in_serbian(p_user uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce((select f.locale = 'sr' from public.fcm_tokens f
                    where f.user_id = p_user and f.locale is not null
                    order by f.locale_at desc nulls last limit 1), false) $$;
revoke execute on function public.push_in_serbian(uuid) from public, anon, authenticated;

create or replace function public.enqueue_social_push()
returns trigger language plpgsql security definer set search_path = public as $$
declare actor_name text; push_body text; push_image text := ''; sr boolean;
begin
  if new.type = 'premium_reminder' then
    return new;
  end if;
  sr := public.push_in_serbian(new.recipient_id);
  select coalesce(nullif(display_name,''),nullif(username,''),case when sr then 'Neko' else 'Someone' end)
    into actor_name from public.profiles where id=new.actor_id;
  push_body := case new.type
    when 'follow' then case when sr then 'Sada te prati' else 'started following you' end
    when 'like' then case when sr then 'Voli tvoju objavu' else 'flexed on your post' end
    when 'comment' then case when sr then 'Komentariše tvoju objavu' else 'commented on your post' end
    when 'tag' then case when sr then 'Označava te u objavi' else 'tagged you in a post' end
    when 'mention' then case
      when new.story_id is not null then case when sr then 'Pominje te u storiju' else 'mentioned you in a story' end
      when new.comment_id is not null then case when sr then 'Pominje te u komentaru' else 'mentioned you in a comment' end
      else case when sr then 'Pominje te u objavi' else 'mentioned you in a post' end end
    when 'answer' then case when sr then 'Odgovara na tvoje pitanje' else 'answered your question' end
    else case when sr then 'Imaš novo obaveštenje' else 'sent you a new notification' end end;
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

create or replace function public.enqueue_chat_push()
returns trigger language plpgsql security definer set search_path = public as $$
declare recipients uuid[]; actor_name text; preview text; sr boolean;
begin
  if new.text like '__gymfeed_reaction__:%' or new.text like '__gymfeed_read__:%' then return new; end if;
  select array_agg(user_id) into recipients from public.chat_members
   where chat_id=new.chat_id and user_id<>new.user_id;
  if recipients is null or cardinality(recipients)=0 then return new; end if;
  -- One push goes to the whole chat: Serbian only when everybody reads it.
  select bool_and(public.push_in_serbian(r)) into sr from unnest(recipients) r;
  select coalesce(nullif(display_name,''),nullif(username,''),
                  case when sr then 'Nova poruka' else 'New message' end)
    into actor_name from public.profiles where id=new.user_id;
  preview := case
    -- What a person wrote stays as it is. These are the app's own words.
    when sr and new.text ~ '^Shared a post\.?$' then 'Deli objavu'
    when sr and new.text ~ '^Shared a comment\.?$' then 'Deli komentar'
    when sr and new.text like 'Shared a workout: %' then left('Deli trening: '||substr(new.text,19),140)
    when sr and new.text like 'Shared a meal: %' then left('Deli obrok: '||substr(new.text,16),140)
    when nullif(trim(new.text),'') is not null then left(new.text,140)
    when nullif(new.video_url,'') is not null then case when sr then 'Šalje ti video' else 'Sent a video' end
    when nullif(new.image_url,'') is not null then case when sr then 'Šalje ti sliku' else 'Sent a photo' end
    else case when sr then 'Šalje ti poruku' else 'Sent you a message' end end;
  insert into public.push_queue(sender_id,recipient_ids,title,body,initial_page,
    parameter_data,source_kind,source_id)
  values(new.user_id,recipients,coalesce(actor_name,case when sr then 'Nova poruka' else 'New message' end),preview,
    'Messages',jsonb_build_object('chat_id',new.chat_id),'chat_message',new.id)
  on conflict do nothing;
  return new;
end;
$$;

create or replace function public.enqueue_starter_plan_ready_push()
returns trigger language plpgsql security definer set search_path = public as $$
declare sr boolean;
begin
  if new.status = 'ready'
     and old.status is distinct from 'ready'
     and new.generated_by = 'server' then
    sr := public.push_in_serbian(new.user_id);
    insert into public.push_queue (
      sender_id, recipient_ids, title, body, image_url, initial_page, parameter_data
    ) values (
      null,
      array[new.user_id],
      case when sr then 'Tvoj GymFeed plan je spreman' else 'Your GymFeed plan is ready' end,
      case when sr then 'Čeka te plan treninga i obroka za 4 nedelje.'
           else 'Your 4-week workout and meal plan is waiting for you.' end,
      '',
      'trainingHome',
      '{}'::jsonb
    );
  end if;
  return new;
end;
$$;

-- The reminder about Premium is made by a long function that also decides who
-- gets it. Only its words change, just before they are queued.
create or replace function public.translate_premium_push()
returns trigger language plpgsql security definer set search_path = public as $$
declare days integer := substring(new.body from '^(\d+) days? of Premium left\.')::integer;
begin
  if days is null or not public.push_in_serbian(new.recipient_ids[1]) then return new; end if;
  new.body := 'Premium ti ističe za '||days||case when days = 1 then ' dan. ' else ' dana. ' end
    || case when new.body like '%Invite a friend%'
            then 'Pozovi prijatelja i oboje dobijate još 7 dana.'
            else 'Zadrži svog AI trenera uz GymFeed Pro.' end;
  return new;
end;
$$;
revoke execute on function public.translate_premium_push() from public, anon, authenticated;
drop trigger if exists push_queue_premium_language on public.push_queue;
create trigger push_queue_premium_language before insert on public.push_queue
for each row when (new.source_kind = 'premium_reminder')
execute function public.translate_premium_push();

-- A mention in another comment is news, also when the post already had one.
create unique index if not exists notifications_mention_place_unique on public.notifications
  (recipient_id, actor_id, type, coalesce(comment_id, post_id, story_id))
  where type in ('mention', 'answer');
drop index if exists public.notifications_sticker_source_unique;

notify pgrst, 'reload schema';
