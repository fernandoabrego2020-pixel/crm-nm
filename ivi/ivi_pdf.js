/* Informe PDF con pdf-lib (corre en node; en Apps Script falta probarlo). ivirPdf(PDFLib, informe, {factura:bytes, ine:[bytes jpg], sinPrivados}) */
/* en el anexo no salen NIP, códigos ni contraseñas */
function ivirTapa(x) {
  return String(x || '')
    .replace(/((?:contrase[nñ]a|password|\bnip\b|\bpin\b|\btoken\b)\s*(?:es|:|=)?\s*)(?!(?:es|:|=)(?![\wñ]))[^\s,;]*\d[^\s,;]*/gi, '$1[oculto]')
    .replace(/((?:contrase[nñ]a|password)\s*(?:es|:|=)\s*)(?!\[oculto\])[^\s,;]+/gi, '$1[oculto]')
    .replace(/((?:\bnip\b|\bpin\b|c[oó]digo(?! postal)|\bclave\b(?! de elector))(?:[^\n\d]{0,30}?[^A-Za-z0-9\n\[])?)(?<![A-Za-z0-9])[A-Za-z\-]*\d[A-Za-z0-9\-]*/gi, '$1[oculto]')
    .replace(/^\s*\d{4,8}\s*$/gm, '[número oculto]');
}
async function ivirPdf(L, h, o) {
  o = o || {}; const d = await L.PDFDocument.create(), F = await d.embedFont(L.StandardFonts.Helvetica), N = await d.embedFont(L.StandardFonts.HelveticaBold);
  const gris = L.rgb(.42, .42, .42), negro = L.rgb(.08, .08, .08), linea = L.rgb(.82, .82, .82);
  let p = d.addPage([612, 792]), y = 752;
  const lim = s => String(s == null ? '' : s).replace(/[^\x20-\x7E\u00A0-\u00FF·«»“”’–—…]/g, '').replace(/\s+/g, ' ').trim();
  const f = ms => { const x = new Date(ms - 6 * 36e5); return x.getUTCDate() + ' ' + 'ene feb mar abr may jun jul ago sep oct nov dic'.split(' ')[x.getUTCMonth()] + ' ' + ('0' + x.getUTCHours()).slice(-2) + ':' + ('0' + x.getUTCMinutes()).slice(-2); };
  const cel = t => t ? t.replace(/(\d{3})(\d{3})(\d{4})/, '$1 $2 $3') : 'no hay';
  function salto(n) { if (y - n < 40) { p = d.addPage([612, 792]); y = 752; } }
  function parte(s, ancho, fu, tam) { const out = []; let cur = ''; lim(s).split(' ').forEach(w => { const q = cur ? cur + ' ' + w : w; if (fu.widthOfTextAtSize(q, tam) > ancho && cur) { out.push(cur); cur = w; } else cur = q; }); out.push(cur); return out; }
  function txt(s, x, yy, tam, fu, col) { p.drawText(lim(s), { x, y: yy, size: tam, font: fu || F, color: col || negro }); }
  function titulo(s) { salto(40); y -= 10; txt(s.toUpperCase(), 40, y, 9, N, gris); y -= 5; p.drawLine({ start: { x: 40, y }, end: { x: 572, y }, thickness: .7, color: linea }); y -= 14; }
  function par(k, v, x, ancho) { const L2 = parte(v, ancho - 70, F, 10); txt(k, x, y, 9, F, gris); L2.forEach((l, i) => txt(l, x + 70, y - i * 12, 10)); return L2.length; }
  function fila(a, b, c, e) { const n1 = par(a, b, 40, 300); const n2 = c ? par(c, e, 355, 217) : 0; y -= 12 * Math.max(n1, n2) + 3; }
  const v = h.venta, c = h.cliente, camb = !!o.camb;
  const medio = t => t ? t.slice(0, 2) + '****' + t.slice(-4) : 'no hay';
  /* en la copia, el texto de la historia tampoco lleva folio, serie, correo, identificación, números ni importes */
  const limpio = s => [v.serie, v.folio].concat(c.correo || []).filter(Boolean).reduce((t, x) => t.split(String(x)).join('[dato]'), String(s).replace(/factura [A-Z]{2,6} ?-{1,2}\d+ ·|factura ticket \S+ ·/gi, 'compra ·'))
    .replace(/[^\s@]+@[^\s@]+/g, '[correo]').replace(/\b(?=[A-Z0-9\-]*\d)(?=[A-Z0-9\-]*[A-Z])[A-Z0-9\-]{10,}\b/gi, '[dato]').replace(/\$\s?[\d.,]+/g, '[importe]').replace(/\d[\d ]{8,}\d/g, '[número]')
    .replace(/despu[eé]s de facturar/gi, 'después de la venta').replace(/factur\w*/gi, 'venta').replace(/\bINE\b/gi, 'identificación').replace(/\b(n[uú]mero de )?serie\b|\bVIN\b/gi, '[dato]').replace(/\bcorreos?\b|\be-?mail\b/gi, '[dato]');
  function historia() {
    let ult = '';
    h.linea.forEach(e => { const q = e.quien + ': ' + e.que + (e.otro ? ' (registro a otro nombre)' : '') + (e.despues ? ' (después de facturar)' : ''), k = q + f(e.t); if (k === ult) return; ult = k; const L2 = parte(camb ? limpio(q) : q, 355, F, 9.5); salto(12 * L2.length + 4); txt(f(e.t), 40, y, 9, F, gris); L2.forEach((l, i) => txt(l, 112, y - i * 12, 9.5)); if (!camb) txt(e.base, 478, y, 8.5, F, gris); y -= 12 * L2.length + 3; });
  }
  if (camb) {   /* copia para cambaceadores: sin INE, correo, serie, precio ni factura */
    txt('Venta en ' + v.agencia.toUpperCase(), 40, y, 18, N); y -= 20; txt(h.dueno.quien ? 'De: ' + h.dueno.quien : h.tramito ? 'Sin registro antes de la venta. La tramitó: ' + h.tramito : 'Sin registro antes de la venta', 40, y, 12, N); y -= 8;
    titulo('Venta'); fila('Moto', v.moto, 'Fecha', f(v.fecha)); fila('Cliente', c.nombre, 'Celular', medio(c.celular));
    titulo('Historia'); historia();
    if (h.liga) parte('¿Cometimos un error? Presenta evidencia aquí: ' + h.liga, 530, F, 9).forEach((l, i) => { salto(14); txt(l, 40, y - (i ? 0 : 8), 9, F, gris); y -= i ? 12 : 20; });
    return { bytes: await d.save(), paginas: d.getPageCount() };
  }
  txt('Informe de venta ' + v.folio, 40, y, 18, N); y -= 17; txt(v.moto + ' · ' + v.agencia.toUpperCase() + ' · ' + f(v.fecha), 40, y, 11, F, gris); y -= 24;
  const dq = h.dueno.quien ? 'De: ' + h.dueno.quien : 'Sin registro antes de la venta' + (h.tramito ? ' · la tramitó ' + h.tramito : '');
  p.drawRectangle({ x: 40, y: y - 27, width: 532, height: 40, color: L.rgb(.94, .94, .94) }); txt(dq, 50, y - 2, 14, N);
  txt(h.dueno.quien ? 'Lo registró el ' + f(h.dueno.desde) + ' (' + h.dueno.por + ')' : 'Nadie lo registró en el CRM antes de facturar. Origen: ' + h.origen + '.', 50, y - 19, 9.5); y -= 36;
  h.ojo.forEach(z => { parte('OJO: ' + z, 530, N, 9.5).forEach(l => { txt(l, 40, y - 4, 9.5, N); y -= 13; }); });
  if (h.liga) { salto(16); txt('¿Cometimos un error? Presenta evidencia aquí: ' + h.liga, 40, y - 4, 9, F, gris); y -= 14; }
  if ((h.evidencia || []).length) { titulo('Evidencia presentada (en revisión; no cambia sola al dueño)'); h.evidencia.forEach(e => parte(e.cuando + ' · ' + e.quien + ': ' + e.texto + (e.nombre ? ' [archivo: ' + e.nombre + ']' : ''), 530, F, 9.5).forEach(l => { salto(12); txt(l, 40, y, 9.5); y -= 12; })); }
  if (h.claude) { titulo('Investigación (Claude)'); parte(h.claude.resumen, 530, F, 10).forEach(l => { salto(13); txt(l, 40, y, 10); y -= 13; });
    h.claude.hallazgos.forEach(z => parte((z.supuesto ? 'SUPUESTO: ' : '') + z.dato + ' [' + z.fuente + ']', 520, F, 9.5).forEach((l, i) => { salto(12); txt((i ? '  ' : '- ') + l, 40, y, 9.5); y -= 12; }));
    h.claude.avisos.forEach(z => parte('Aviso: ' + z, 530, N, 9.5).forEach(l => { salto(12); txt(l, 40, y, 9.5, N); y -= 12; })); }
  else if (h.liga) { salto(14); txt('Sin investigación de Claude todavía: esto salió solo con las reglas del servidor.', 40, y - 4, 9, N); y -= 14; }
  if ((h.trabajo || []).length) {
    titulo('Quién trabajó esta venta (solo hechos)');
    h.trabajo.forEach(w => { salto(26); txt(w.quien, 40, y, 10, N); y -= 12; w.hechos.forEach(z => { const cuando = z.t1 ? f(z.t1) + (z.t2 && z.t2 !== z.t1 ? ' a ' + f(z.t2) : '') : 'sin hora guardada'; const L2 = parte(z.que + (z.n > 1 ? ' · ' + z.n + ' veces' : ''), 250, F, 9.5); salto(11 * L2.length + 3); L2.forEach((l, i) => txt(l, 52, y - i * 11, 9.5)); txt(cuando, 310, y, 8.5, F, gris); txt(z.fuente, 478, y, 8.5, F, gris); y -= 11 * L2.length + 2; }); y -= 2; });
  }
  titulo('Venta');
  fila('Folio', v.folio, 'Precio', '$' + Number(v.precio).toLocaleString('en-US')); fila('Moto', v.moto, 'Agencia', v.agencia); fila('Serie', v.serie || 'no hay', 'Fecha', f(v.fecha)); fila('Pago', v.pago || 'no hay');
  titulo('Cliente');
  fila('Nombre', c.nombre); fila('Celular', cel(c.celular), c.otros.length ? 'Otro cel.' : '', c.otros.map(cel).join(', ')); fila('Correo', c.correo.join(', ') || 'no se encontró', 'Origen', h.origen);
  titulo('INE');
  if (o.sinPrivados) { txt('No se incluye en esta copia.', 40, y, 10, F, gris); y -= 14; }
  else if (o.ine && o.ine.length) { salto(130); let x = 40; for (const b of o.ine.slice(0, 2)) { const im = await d.embedJpg(b), k = Math.min(250 / im.width, 120 / im.height); p.drawImage(im, { x, y: y - 120, width: im.width * k, height: im.height * k }); x += 270; } y -= 130; }
  else { parte(h.ine || 'No disponible: no hay foto de INE ligada a esta venta.', 530, F, 10).forEach(l => { txt(l, 40, y, 10, F, gris); y -= 13; }); }
  titulo('Historia (con quién y cuándo)');
  historia();
  titulo('Dónde se encontró cada dato');
  const nom = { tel: 'Teléfono', correo: 'Correo', curp: 'CURP', rfc: 'RFC', serie: 'Serie', folio: 'Folio', idfin: 'ID financiera', nombre: 'Nombre' };
  Object.keys(h.datos).forEach(t => h.datos[t].forEach(x => { if (t === 'curp' && o.sinPrivados) return; const val = t === 'tel' ? cel(x.v) : t === 'nombre' ? c.nombre : x.v; const L2 = parte(x.de, 250, F, 9); salto(12 * L2.length + 3); txt(nom[t], 40, y, 9, F, gris); txt(val, 112, y, 9); L2.forEach((l, i) => txt(l, 322, y - i * 11, 9, F, gris)); y -= 11 * L2.length + 3; }));
  titulo('Se buscó y no hay');
  parte(h.nohay.length ? h.nohay.join(', ') + '.' : 'Nada más que reportar.', 530, F, 10).forEach(l => { salto(12); txt(l, 40, y, 10); y -= 12; });
  titulo('Todavía no se busca o no se pudo leer');
  parte((h.nobusco || []).join('; ') + '.', 530, F, 9.5).forEach(l => { salto(12); txt(l, 40, y, 9.5, F, gris); y -= 12; });
  titulo('Dónde se buscó');
  (h.donde || []).forEach(z => { salto(12); txt(z.base, 40, y, 9); txt(z.revisados == null ? '' : Number(z.revisados).toLocaleString('en-US') + ' registros revisados', 150, y, 9, F, gris); txt(z.salio ? 'salió: ' + z.salio : 'nada', 310, y, 9); if (z.estado !== 'ok') txt(z.estado.toUpperCase(), 390, y, 9, N); y -= 11; });
  /* anexo: conversaciones completas, solo en la copia de Fer */
  if (!o.sinPrivados && (o.chats || []).length) {
    p = d.addPage([612, 792]); y = 752; txt('Anexo: conversaciones completas', 40, y, 14, N); y -= 22;
    o.chats.forEach(ch => { titulo(ch.titulo); ch.msgs.forEach(m => { const quien = { CLIENTE: 'Cliente', ANA: 'Ana', VENDEDOR: 'Vendedor' }[m.q] || m.q; String(ivirTapa(m.x)).split('\n').forEach((tx, k) => { const L2 = parte(tx, 400, F, 8.5); L2.forEach((l, i) => { salto(11); if (!k && !i) { txt(m.t ? f(m.t) : '', 40, y, 7.5, F, gris); txt(quien, 108, y, 8.5, N); } txt(l, 160, y, 8.5); y -= 10.5; }); }); y -= 1; }); });
  }
  const paginas = d.getPageCount();
  if (o.factura) { const s = await L.PDFDocument.load(o.factura); (await d.copyPages(s, s.getPageIndices())).forEach(x => d.addPage(x)); }
  else { salto(30); y -= 8; txt(o.sinPrivados ? 'Factura de SICAR: no se incluye en esta copia.' : 'Factura de SICAR: no disponible.', 40, y, 10, N); }
  return { bytes: await d.save(), paginas };
}
if (typeof module !== 'undefined') module.exports = { ivirPdf, ivirTapa };
