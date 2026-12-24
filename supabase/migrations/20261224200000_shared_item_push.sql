-- A shared workout or meal showed its stored data in the push.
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
    -- A shared workout or meal is stored as data, which nobody should read.
    when new.text like '\_\_gymfeed\_share\_\_:%' then case
      when new.text like '%"type":"meal"%' then case when sr then 'Deli obrok' else 'Shared a meal' end
      else case when sr then 'Deli trening' else 'Shared a workout' end end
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
