-- סופר עוף: צ'אט בין המנהל למחלקת האריזה (30.12.26)
-- תוספת בלבד: טבלה חדשה ושתי פונקציות. לא נוגע בשום טבלה קיימת. ביטול: 07_rollback_chat.sql
-- מי בצ'אט: כל מנהל פעיל, וכל משתמש פעיל שסומן לו "צ'אט עם המנהל" בניהול משתמשים.
-- כתיבה רק דרך הפונקציות: השרת קובע מי השולח, ואי אפשר לערוך או למחוק הודעה.

create table if not exists public.chat_messages (
  id          bigint generated always as identity primary key,
  client_id   uuid not null unique,             -- מונע כפילות כשמנסים לשלוח שוב
  sender_id   uuid not null,
  sender_name text not null,
  from_admin  boolean not null,
  body        text not null check (char_length(btrim(body)) between 1 and 1000),
  created_at  timestamptz not null default now(),
  read_at     timestamptz
);
create index if not exists chat_messages_unread on public.chat_messages (from_admin) where read_at is null;

alter table public.chat_messages enable row level security;
revoke all on public.chat_messages from anon, authenticated;
grant select on public.chat_messages to authenticated;
drop policy if exists so_read on public.chat_messages;
create policy so_read on public.chat_messages for select to authenticated using (public.so_can('{chat}'::text[], false));

create or replace function public.chat_send(p_client_id uuid, p_body text)
returns public.chat_messages language plpgsql security definer set search_path = public as $$
declare u record; m public.chat_messages;
begin
  if not public.so_can('{chat}'::text[], false) then raise exception 'אין הרשאה לצ''אט'; end if;
  select id, username, is_admin into u from public.app_users where id = auth.uid();
  insert into public.chat_messages (client_id, sender_id, sender_name, from_admin, body)
  values (p_client_id, u.id, u.username, u.is_admin, btrim(p_body))
  on conflict (client_id) do nothing;
  select * into m from public.chat_messages where client_id = p_client_id and sender_id = u.id;
  return m;
end $$;

-- מסמן כנקראו את ההודעות של הצד השני, עד ההודעה האחרונה שהוצגה על המסך
create or replace function public.chat_mark_read(p_up_to bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_admin boolean;
begin
  if not public.so_can('{chat}'::text[], false) then raise exception 'אין הרשאה לצ''אט'; end if;
  select is_admin into v_admin from public.app_users where id = auth.uid();
  update public.chat_messages set read_at = now()
  where read_at is null and from_admin <> v_admin and id <= p_up_to;
end $$;

revoke all on function public.chat_send(uuid, text) from public, anon;
revoke all on function public.chat_mark_read(bigint) from public, anon;
grant execute on function public.chat_send(uuid, text) to authenticated;
grant execute on function public.chat_mark_read(bigint) to authenticated;

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'chat_messages') then
    alter publication supabase_realtime add table public.chat_messages;
  end if;
end $$;

-- בדיקה: צריך להופיע כלל אחד, so_read
select tablename, policyname, cmd, roles from pg_policies where schemaname = 'public' and tablename = 'chat_messages';
