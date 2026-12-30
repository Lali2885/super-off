-- סופר עוף: התראות צ'אט גם כשהמערכת סגורה, בטלפון ובמחשב (30.12.26). להריץ אחרי 06 ו-08. ביטול: 11_rollback_chat_push.sql
-- תוספת בלבד: שתי טבלאות חדשות, פונקציות, וטריגר על הודעה חדשה. לא משנה שום נתון קיים.
-- תקלה בהתראה לעולם לא מפילה שליחת הודעה.
create extension if not exists pg_net;

-- המכשירים הרשומים. אין גישה ישירה, רק דרך הפונקציות
create table if not exists public.chat_push_subs (
  endpoint   text primary key check (endpoint like 'https://%'),
  user_id    uuid not null references public.app_users(id) on delete cascade,
  sub        jsonb not null,
  device     text,
  updated_at timestamptz not null default now()
);
create index if not exists chat_push_subs_user on public.chat_push_subs (user_id);
-- משימת שליחה: המספר האקראי הוא האישור, והוא עובד פעם אחת ורק ל-10 דקות
create table if not exists public.chat_push_jobs (
  id         uuid primary key default gen_random_uuid(),
  subs       jsonb not null,
  msg        jsonb not null,
  created_at timestamptz not null default now(),
  claimed_at timestamptz
);
alter table public.chat_push_subs enable row level security;
alter table public.chat_push_jobs enable row level security;
revoke all on public.chat_push_subs, public.chat_push_jobs from public, anon, authenticated;

-- רישום המכשיר הזה למשתמש שמחובר בו עכשיו (מכשיר שעבר למשתמש אחר עובר איתו)
create or replace function public.chat_push_save(p_sub jsonb, p_device text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.so_can('{chat}'::text[], false) then raise exception 'אין הרשאה לצ''אט'; end if;
  if length(p_sub::text) > 2000 or p_sub->'keys'->>'p256dh' is null or p_sub->'keys'->>'auth' is null then raise exception 'רישום לא תקין'; end if;
  insert into public.chat_push_subs (endpoint, user_id, sub, device) values (p_sub->>'endpoint', auth.uid(), p_sub, left(p_device, 60))
  on conflict (endpoint) do update set user_id = excluded.user_id, sub = excluded.sub, device = excluded.device, updated_at = now();
end $$;

create or replace function public.chat_push_remove(p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from public.chat_push_subs where endpoint = p_endpoint and user_id = auth.uid();
$$;

create or replace function public.chat_push_queue(p_subs jsonb, p_msg jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_job uuid;
begin
  if p_subs is null then return; end if;
  delete from public.chat_push_jobs where created_at < now() - interval '1 day';
  insert into public.chat_push_jobs (subs, msg) values (p_subs, p_msg) returning id into v_job;
  perform net.http_post(url := 'https://super-off.vercel.app/api/push', body := jsonb_build_object('job', v_job),
    headers := '{"Content-Type": "application/json"}'::jsonb, timeout_milliseconds := 15000);
end $$;

-- הודעה חדשה: לכל המכשירים של הצד השני
create or replace function public.chat_push_on_message()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_subs jsonb;
begin
  select jsonb_agg(s.sub) into v_subs from public.chat_push_subs s join public.app_users u on u.id = s.user_id
  where u.active and u.is_admin <> new.from_admin and (u.is_admin or coalesce(u.permissions->'pages', '[]'::jsonb) ? 'chat');
  perform public.chat_push_queue(v_subs, jsonb_build_object('id', new.id, 'from', new.sender_name, 'body', left(new.body, 300)));
  return new;
exception when others then raise warning 'chat_push_on_message: %', sqlerrm; return new;
end $$;
create or replace trigger chat_push_on_message after insert on public.chat_messages
  for each row execute function public.chat_push_on_message();

-- "בדיקת התראה": רק למכשיר הזה, דרך השרת
create or replace function public.chat_push_test(p_endpoint text)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_subs jsonb;
begin
  select jsonb_agg(sub) into v_subs from public.chat_push_subs where endpoint = p_endpoint and user_id = auth.uid();
  if v_subs is null then return false; end if;
  perform public.chat_push_queue(v_subs, '{"test": true}'::jsonb);
  return true;
end $$;

-- שתי אלה נקראות מ-api/push בלי כניסה; בלי מספר משימה תקף הן לא מחזירות ולא מוחקות כלום
create or replace function public.chat_push_claim(p_job uuid)
returns jsonb language sql security definer set search_path = public as $$
  update public.chat_push_jobs set claimed_at = now()
  where id = p_job and claimed_at is null and created_at > now() - interval '10 minutes'
  returning jsonb_build_object('subs', subs, 'msg', msg);
$$;
create or replace function public.chat_push_dead(p_job uuid, p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from public.chat_push_subs where endpoint = p_endpoint and exists (
    select 1 from public.chat_push_jobs j where j.id = p_job and j.created_at > now() - interval '10 minutes'
      and j.subs @> jsonb_build_array(jsonb_build_object('endpoint', p_endpoint)));
$$;

revoke all on function public.chat_push_save(jsonb, text), public.chat_push_remove(text), public.chat_push_test(text),
  public.chat_push_queue(jsonb, jsonb), public.chat_push_on_message(), public.chat_push_claim(uuid), public.chat_push_dead(uuid, text)
  from public, anon, authenticated;
grant execute on function public.chat_push_save(jsonb, text), public.chat_push_remove(text), public.chat_push_test(text) to authenticated;
grant execute on function public.chat_push_claim(uuid), public.chat_push_dead(uuid, text) to anon;

notify pgrst, 'reload schema';

-- בדיקה: צריכה להופיע שורה אחת, chat_push_on_message
select tgname, tgrelid::regclass as on_table from pg_trigger where tgname = 'chat_push_on_message';
