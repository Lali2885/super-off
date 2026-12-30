-- ביטול ההקלטות בלי למחוק כלום: אי אפשר להקליט או לשמוע, הצ'אט הכתוב ממשיך לעבוד, וההקלטות הקיימות נשארות שמורות.
drop policy if exists so_chat_audio_add on storage.objects;
drop policy if exists so_chat_audio_read on storage.objects;
revoke all on function public.chat_send_audio(uuid, int) from authenticated;
