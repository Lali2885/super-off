const CACHE = 'super-off-v46';
// נתיבים יחסיים — האתר מוגש תחת /super-off/ ולא בשורש הדומיין
const ASSETS = ['./', './index.html'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(ASSETS)).catch(() => {}));
  self.skipWaiting();
});

self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(keys =>
    Promise.all(keys.filter(k => k !== CACHE).map(k => caches.delete(k)))
  ));
  self.clients.claim();
});

self.addEventListener('fetch', e => {
  const req = e.request;
  // רק בקשות GET מהאתר עצמו. Supabase, ספריות וכו' — ישירות לרשת, בלי התערבות
  if (req.method !== 'GET' || new URL(req.url).origin !== self.location.origin) return;
  // דף האפליקציה: תמיד הגרסה העדכנית מהשרת (עוקף את מטמון הדפדפן) — בלי צורך ב-Ctrl+Shift+R אחרי עדכון
  const isPage = req.mode === 'navigate' || req.destination === 'document';
  e.respondWith(
    fetch(req, isPage ? { cache: 'no-store' } : undefined)
      .then(res => {
        if (isPage && res.ok) { const copy = res.clone(); caches.open(CACHE).then(c => c.put('./index.html', copy)); }
        return res;
      })
      .catch(() => caches.match(isPage ? './index.html' : req))
  );
});

// לחיצה על חלונית הודעה מהצ'אט: חוזרים למערכת ופותחים את הצ'אט
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(list => {
    const c = list[0];
    if (!c) return self.clients.openWindow('./?chat=1');
    c.postMessage('open-chat');
    return c.focus();
  }));
});

// הודעת צ'אט שמגיעה מהשרת, גם כשהמערכת סגורה (api/push.js)
self.addEventListener('push', e => {
  let d = {};
  try { d = e.data.json(); } catch {}
  e.waitUntil((async () => {
    const show = (title, body, data) => self.registration.showNotification(title, {
      body, data, tag: 'so-chat', renotify: true, requireInteraction: true, vibrate: [300, 120, 300], icon: 'icon-192.png', badge: 'badge-96.png', dir: 'rtl', lang: 'he',
    });
    if (d.test) return show('בדיקת התראה', 'אם רואים את זה, ההתראות עובדות במכשיר הזה, גם כשהמערכת סגורה.', {});
    // עובדים עכשיו במערכת: ההודעה הגדולה והצליל כבר מופיעים בתוכה
    const wins = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    if (wins.some(c => c.focused)) return;
    const old = (await self.registration.getNotifications({ tag: 'so-chat' }))[0]?.data || {};
    if (d.id && old.id >= d.id) return; // המערכת הפתוחה כבר הציגה אותה
    // כמה הודעות שעוד לא נקראו מופיעות יחד, כדי שהחדשה לא תסתיר את הקודמות
    const lines = [...(old.lines || []), d.body || 'הודעה חדשה'].slice(-5);
    const count = (old.count || 0) + 1;
    return show(count > 1 ? `${count} הודעות מ${d.from}` : `הודעה מ${d.from || 'סופר עוף'}`, lines.join('\n'), { id: d.id, lines, count });
  })());
});
