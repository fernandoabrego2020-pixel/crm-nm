/* CRM Novamotos: arranque rápido en las compus (v485). Solo guarda la pantalla principal; lo demás pasa directo, igual que siempre.
   Abre al instante con lo último guardado y en segundo plano baja lo nuevo; cuando sube la versión, la página recarga con ?v=N y esa siempre viene de internet. */
const C = 'crm-1', RAIZ = new URL('./', self.registration.scope).pathname;
const sirve = async r => { if (!r || !r.ok || r.redirected) return false; const t = await r.clone().text(); return t.length > 300000 && t.includes("const APPV='v") && t.trimEnd().endsWith('</html>'); };
const baja = async () => { const r = await fetch(RAIZ, { cache: 'no-cache' }); if (await sirve(r)) { const c = await caches.open(C); await c.put(RAIZ, r.clone()); } return r; };
self.addEventListener('install', e => { self.skipWaiting(); e.waitUntil(baja().catch(() => {})); });
self.addEventListener('activate', e => e.waitUntil((async () => { for (const k of await caches.keys()) if (k.startsWith('crm-') && k !== C) await caches.delete(k); await self.clients.claim(); })()));
self.addEventListener('fetch', e => {
  const q = e.request; if (q.mode !== 'navigate' || q.method !== 'GET') return;
  const u = new URL(q.url); if (u.origin !== location.origin || (u.pathname !== RAIZ && u.pathname !== RAIZ + 'index.html')) return;
  e.respondWith((async () => {
    const g = await (await caches.open(C)).match(RAIZ), n = baja();
    if (g && !u.searchParams.has('v')) { e.waitUntil(n.catch(() => {})); return g; }
    try { const r = await n; return r.ok || !g ? r : g; } catch (x) { if (g) return g; throw x; }
  })());
});
