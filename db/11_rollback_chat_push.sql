-- ביטול ההתראות כשהמערכת סגורה. הצ'אט, ההקלטות וההתראות כשהמערכת פתוחה ממשיכים לעבוד. שום הודעה לא נמחקת.
drop trigger if exists chat_push_on_message on public.chat_messages;
revoke all on function public.chat_push_save(jsonb, text), public.chat_push_test(text) from authenticated;
