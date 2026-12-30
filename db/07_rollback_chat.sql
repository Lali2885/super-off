-- ביטול הצ'אט בלי למחוק הודעות: אף אחד לא קורא ולא שולח, והכפתור נעלם מהמערכת. הטבלה וההיסטוריה נשארות.
drop policy if exists so_read on public.chat_messages;
revoke all on function public.chat_send(uuid, text) from authenticated;
revoke all on function public.chat_mark_read(bigint) from authenticated;
revoke all on public.chat_messages from authenticated;
