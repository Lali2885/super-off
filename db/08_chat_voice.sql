-- סופר עוף: הקלטות קוליות בצ'אט (30.12.26). להריץ אחרי 06_chat.sql. ביטול: 09_rollback_chat_voice.sql
-- תוספת בלבד: שתי עמודות ריקות בטבלת הצ'אט, פונקציה אחת, ותיקיית קבצים פרטית. לא נוגע בשום טבלה אחרת ולא בהודעות קיימות.
-- מי שומע ומי מקליט: בדיוק מי שיש לו צ'אט. אי אפשר לערוך, להחליף או למחוק הקלטה.

alter table public.chat_messages add column if not exists audio_path text;
alter table public.chat_messages add column if not exists audio_secs smallint;

-- פרטית, רק קבצי קול, עד 2MB לקובץ (הקלטה של 2 דקות היא בערך חצי MB)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat-audio', 'chat-audio', false, 2097152, array['audio/webm', 'audio/mp4', 'audio/ogg'])
on conflict (id) do nothing;

drop policy if exists so_chat_audio_read on storage.objects;
create policy so_chat_audio_read on storage.objects for select to authenticated
  using (bucket_id = 'chat-audio' and (select public.so_can('{chat}'::text[], false)));

-- כל אחד מעלה רק לתיקייה של עצמו
drop policy if exists so_chat_audio_add on storage.objects;
create policy so_chat_audio_add on storage.objects for insert to authenticated
  with check (bucket_id = 'chat-audio' and (select public.so_can('{chat}'::text[], false))
              and (storage.foldername(name))[1] = (select auth.uid())::text);

-- קודם הקובץ עולה, ואז נרשמת ההודעה. השרת קובע את השולח ואת הנתיב, ובודק שהקובץ באמת קיים
create or replace function public.chat_send_audio(p_client_id uuid, p_secs int)
returns public.chat_messages language plpgsql security definer set search_path = public as $$
declare u record; m public.chat_messages; v_path text;
begin
  if not public.so_can('{chat}'::text[], false) then raise exception 'אין הרשאה לצ''אט'; end if;
  select id, username, is_admin into u from public.app_users where id = auth.uid();
  v_path := u.id::text || '/' || p_client_id::text;
  if not exists (select 1 from storage.objects where bucket_id = 'chat-audio' and name = v_path) then
    raise exception 'ההקלטה לא הגיעה לשרת';
  end if;
  insert into public.chat_messages (client_id, sender_id, sender_name, from_admin, body, audio_path, audio_secs)
  values (p_client_id, u.id, u.username, u.is_admin, 'הודעה קולית', v_path, least(greatest(p_secs, 1), 600))
  on conflict (client_id) do nothing;
  select * into m from public.chat_messages where client_id = p_client_id and sender_id = u.id;
  return m;
end $$;
revoke all on function public.chat_send_audio(uuid, int) from public, anon;
grant execute on function public.chat_send_audio(uuid, int) to authenticated;

notify pgrst, 'reload schema';

-- בדיקה: צריכות להופיע שתי שורות, so_chat_audio_add ו-so_chat_audio_read
select policyname, cmd, roles from pg_policies where schemaname = 'storage' and policyname like 'so_chat_audio%' order by 1;
