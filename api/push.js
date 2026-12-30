// סופר עוף: שולח התראות צ'אט לטלפון ולמחשב גם כשהמערכת סגורה (30.12.26, db/10_chat_push.sql).
// מסד הנתונים קורא לכאן עם מספר משימה אקראי וחד-פעמי בלבד. את הנמענים והטקסט מושכים מהמסד לפי המספר, ולכן אי אפשר לשלוח מבחוץ הודעה מומצאת.
// Env: VAPID_PUBLIC, VAPID_PRIVATE
const webpush = require('web-push');
const SB_URL = 'https://tqcoeapxjzolrhwaasah.supabase.co';
const SB_KEY = 'sb_publishable_qamU2RU-O_cwKOL_a-JI2A_q0PTIsPW';
// רק שרתי התראות אמיתיים, כדי שאי אפשר יהיה להפנות את השרת לכתובת אחרת
const OK_HOST = /(^|\.)(googleapis\.com|push\.services\.mozilla\.com|push\.apple\.com|notify\.windows\.com)$/;
const okSub = (s) => { try { const u = new URL(s.endpoint); return u.protocol === 'https:' && OK_HOST.test(u.hostname) && !!s.keys?.p256dh && !!s.keys?.auth; } catch { return false; } };
const rpc = (fn, body) => fetch(`${SB_URL}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: SB_KEY, 'Content-Type': 'application/json' }, body: JSON.stringify(body) });

module.exports = async (req, res) => {
  const { VAPID_PUBLIC, VAPID_PRIVATE } = process.env;
  if (req.method === 'GET') { res.setHeader('Cache-Control', 'no-store'); return res.status(200).json({ key: VAPID_PUBLIC || null }); } // מפתח ציבורי, לרישום המכשיר
  if (req.method !== 'POST') return res.status(405).json({ error: 'method' });
  if (!VAPID_PUBLIC || !VAPID_PRIVATE) return res.status(503).json({ error: 'not_configured' });
  const job = String(req.body?.job || '');
  if (!/^[0-9a-f-]{36}$/.test(job)) return res.status(400).json({ error: 'job' });
  const r = await rpc('chat_push_claim', { p_job: job });
  const d = r.ok ? await r.json() : null;
  if (!d) return res.status(404).json({ error: 'unknown_job' });
  webpush.setVapidDetails('https://super-off.vercel.app', VAPID_PUBLIC, VAPID_PRIVATE);
  const msg = JSON.stringify(d.msg);
  const out = await Promise.all((d.subs || []).filter(okSub).map(s =>
    webpush.sendNotification(s, msg, { TTL: 86400, urgency: 'high', timeout: 8000 }).then(() => ({ ok: true }), e => ({ ok: false, code: e.statusCode || 0, endpoint: s.endpoint }))));
  // מכשיר שכבר לא קיים (הוסרה האפליקציה או בוטלה ההרשאה) נמחק מהרשימה
  await Promise.all(out.filter(o => o.code === 404 || o.code === 410).map(o => rpc('chat_push_dead', { p_job: job, p_endpoint: o.endpoint }).catch(() => {})));
  res.status(200).json({ sent: out.filter(o => o.ok).length, failed: out.filter(o => !o.ok).map(o => o.code) });
};
