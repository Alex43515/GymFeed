-- The author may answer the own poll too, as everyone else.
set local lock_timeout = '3s';

-- One vote for each person, who may change it. Returns the new numbers.
create or replace function public.vote_in_poll(p_sticker_id uuid, p_answer integer)
returns table (sticker_id uuid, votes integer[], mine smallint)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  perform 1
    from public.media_stickers s
    left join public.posts p on p.id = s.post_id
    left join public.stories st on st.id = s.story_id
   where s.id = p_sticker_id and s.kind = 'poll'
     and p_answer between 0 and jsonb_array_length(s.data -> 'answers') - 1
     and ((p.id is not null and not p.deleted and public.can_view_account(p.user_id))
          or (st.id is not null and st.expires_at > now()
              and public.can_view_story_author(st.user_id)));
  if not found then
    raise exception 'You cannot vote here' using errcode = '42501';
  end if;
  insert into public.poll_votes (sticker_id, user_id, answer)
  values (p_sticker_id, v_uid, p_answer::smallint)
  on conflict (sticker_id, user_id) do update set answer = excluded.answer;
  return query select * from public.poll_results(array[p_sticker_id]);
end;
$$;

notify pgrst, 'reload schema';
