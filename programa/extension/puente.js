// Corre solo en el CRM Novamotos. Le pasa a esa pestaña los números pendientes; el CRM los guarda con su propia sesión y confirma.
(() => {
  const hash = s => { let h = 5381; for (const c of s) h = ((h * 33) ^ c.charCodeAt(0)) >>> 0; return h.toString(36); };
  function lista(d) {
    const L = [];
    for (const [sid, s] of Object.entries(d.solicitudes)) {
      const T = s.telefonos.filter(t => t.clase === 'celular');
      if (!T.length) continue;
      const u = T[T.length - 1];
      L.push({ id: 's:' + sid, tel: u.tel, otros: T.slice(0, -1).map(t => t.tel), hora: T[0].hora, nombre: s.datos.nombre, moto: s.datos.moto, precio: s.datos.precio, enganche: s.datos.enganche, sucursal: s.sucursal });
    }
    for (const [f, x] of Object.entries(d.folios)) if (x.tel)
      L.push({ id: 'f:' + f, tel: x.tel, folio: f, hora: x.fecha ? x.fecha + 'T12:00:00.000Z' : '', nombre: x.nombre, precio: x.precio, enganche: x.enganche, sucursal: x.sucursal, etapa: x.etapa, venta: !!x.venta });
    return L;
  }
  let esperando = {}, reloj;
  async function mandar() {
    const d = await chrome.storage.local.get({ solicitudes: {}, folios: {}, enviados: {} });
    const L = lista(d).filter(x => d.enviados[x.id] !== hash(JSON.stringify(x))).slice(0, 300);
    if (!L.length) return;
    esperando = Object.fromEntries(L.map(x => [x.id, hash(JSON.stringify(x))]));
    window.postMessage({ nm: 'registro', items: L }, location.origin);
  }
  const pronto = () => { clearTimeout(reloj); reloj = setTimeout(() => mandar().catch(() => {}), 200); };
  window.addEventListener('message', e => {
    const m = e.data;
    if (e.source !== window || e.origin !== location.origin || !m || m.nm !== 'registro-ok' || !Array.isArray(m.ids)) return;
    const h = {};
    for (const i of m.ids) if (esperando[i]) h[i] = esperando[i];
    if (Object.keys(h).length) chrome.runtime.sendMessage({ tipo: 'enviados', h }).catch(() => {});
  });
  chrome.storage.onChanged.addListener(c => { if (c.solicitudes || c.folios) pronto(); });
  pronto(); setInterval(pronto, 10000); // reintenta lo que no se confirmó
})();
