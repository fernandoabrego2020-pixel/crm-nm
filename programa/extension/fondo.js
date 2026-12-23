// Único que escribe en el almacén: en fila, para que dos pestañas no se pisen.
let fila = Promise.resolve();
const norm = s => (s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toUpperCase().replace(/\s+/g, ' ').trim();
const clave = s => norm(s).split(' ').sort().join(' ');

async function guardar(m) {
  const d = await chrome.storage.local.get({ solicitudes: {}, folios: {}, enviados: {} });
  if (m.tipo === 'enviados') { Object.assign(d.enviados, m.h); await chrome.storage.local.set({ enviados: d.enviados }); return { ok: true }; }
  const ahora = new Date().toISOString();
  if (m.tipo === 'telefono' || m.tipo === 'datos') {
    const s = d.solicitudes[m.sid] || (m.tipo === 'telefono' ? { creada: ahora, telefonos: [], referencias: [], datos: {} } : null);
    if (!s) return { ok: false };
    Object.assign(s.datos, m.datos || {});
    if (m.sucursal) s.sucursal = m.sucursal;
    if (m.tipo === 'telefono') {
      if (m.cliente && !s.telefonos.length) s.telefonos.push({ tel: m.cliente, clase: 'celular', campo: 'ficha', modo: 'ficha', hora: ahora });
      if (m.clase === 'referencia') {
        const fin = m.tel.slice(-4);
        if (!s.referencias.includes(fin)) s.referencias.push(fin);
      } else {
        // Escribieron 52 + número: quita la lectura a medias del mismo campo.
        if (m.crudo.length > 10) s.telefonos = s.telefonos.filter(t => !(t.campo === m.campo && t.tel !== m.tel && m.crudo.startsWith(t.tel)));
        if (!s.telefonos.some(t => t.tel === m.tel)) s.telefonos.push({ tel: m.tel, clase: m.clase, campo: m.campo, modo: m.modo, hora: ahora });
      }
    }
    s.ultima = ahora;
    d.solicitudes[m.sid] = s;
  }
  if (m.tipo === 'tarjetas') {
    for (const t of m.tarjetas) {
      const f = d.folios[t.folio] || { etapas: {} };
      f.nombre = t.nombre; f.precio = t.precio; f.enganche = t.enganche; f.fecha = t.fecha; f.sucursal = m.sucursal;
      if (t.tel) f.tel = t.tel;
      if (!f.etapas[m.etapa]) f.etapas[m.etapa] = ahora;
      f.etapa = m.etapa;
      if (/entregad/i.test(m.etapa)) f.venta = true;
      if (!f.tel) {
        const c = Object.values(d.solicitudes).filter(s => s.datos.nombre && clave(s.datos.nombre) === clave(f.nombre));
        const tels = [...new Set(c.flatMap(s => s.telefonos.filter(x => x.clase === 'celular').slice(-1).map(x => x.tel)))];
        if (tels.length === 1) { f.tel = tels[0]; f.telPorNombre = true; }
      }
      d.folios[t.folio] = f;
    }
  }
  await chrome.storage.local.set(d);
  const n = Object.values(d.solicitudes).filter(s => s.telefonos.length).length;
  chrome.action.setBadgeText({ text: n ? String(n) : '' });
  return { ok: true };
}
chrome.runtime.onMessage.addListener((m, _s, responder) => {
  ultimo = Date.now();
  fila = fila.then(() => guardar(m)).then(responder, e => responder({ ok: false, error: String(e) }));
  return true;
});

// Se actualiza sola: el programa Novamotos cambia estos archivos en la compu; si la version del disco es otra, se recarga.
// Nunca a media captura: espera 10 minutos sin actividad.
let ultimo = 0;
chrome.alarms.create('version', { periodInMinutes: 5 });
chrome.alarms.onAlarm.addListener(async a => {
  if (a.name !== 'version' || Date.now() - ultimo < 10 * 60e3) return;
  try {
    const d = await (await fetch(chrome.runtime.getURL('manifest.json'), { cache: 'no-store' })).json();
    if (d.version && d.version !== chrome.runtime.getManifest().version) chrome.runtime.reload();
  } catch (e) { /* sin cambio */ }
});
