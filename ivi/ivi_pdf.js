/* Informe PDF con pdf-lib (navegador y node). ivirPdf(PDFLib, informe, {factura:bytes, ine:[bytes jpg], pre, atr:{n,por}, chats, sinPrivados}) */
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
  const AGN = { almoloya: 'Zinacantepec', aodes: 'Off Road', valle: 'Valle', lerma: 'Lerma', santiago: 'Santiago', tenancingo: 'Tenancingo', atlacomulco: 'Atlacomulco', general: 'General' };   /* como les decimos */
  const lim = s => String(s == null ? '' : s).replace(/(^|[^@\wáéíóúñ])(almoloya|aodes|valle|lerma|santiago|tenancingo|atlacomulco|general)(?![@\wáéíóúñ.])/g, (m, x, y) => x + AGN[y]).replace(/[^\x20-\x7E\u00A0-\u00FF·«»“”’–—…]/g, '').replace(/\s+/g, ' ').trim();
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
  /* ---------- primera hoja: todo lo que se sabe de esta venta ---------- */
  const at = o.atr || { n: h.dueno.quien || h.tramito || '', por: h.dueno.quien ? 'lo registró en el CRM antes de la venta' : h.tramito ? 'tramitó la venta; nadie lo había registrado antes' : 'todavía no se sabe' };
  const pre = o.pre !== undefined ? o.pre : !h.claude, naranja = L.rgb(.88, .42, .05), verde = L.rgb(.1, .5, .25), suave = L.rgb(.96, .96, .96), motoN = lim(v.moto).replace(/\b(MOTOCICLETA|MOTONETA)\b ?/gi, '');
  txt('IDENTIFICADOR DE VENTAS INSTANTÁNEO', 40, y, 8.5, N, gris);
  { const et = pre ? 'PRELIMINAR' : 'REVISADO', w = N.widthOfTextAtSize(et, 10) + 20; p.drawRectangle({ x: 572 - w, y: y - 7, width: w, height: 20, color: pre ? naranja : verde }); txt(et, 582 - w, y - 1, 10, N, L.rgb(1, 1, 1)); }
  y -= 26; parte(motoN, 520, N, 19).slice(0, 2).forEach(l => { txt(l, 40, y, 19, N); y -= 22; });
  txt(({ aodes: 'Valle de Bravo Off Road', almoloya: 'Zinacantepec', valle: 'Valle de Bravo' }[v.agencia] || v.agencia.charAt(0).toUpperCase() + v.agencia.slice(1)) + ' · ' + f(v.fecha) + ' · ' + v.folio, 40, y + 2, 11, F, gris); y -= 18;
  p.drawRectangle({ x: 40, y: y - 30, width: 532, height: 42, color: suave }); txt(at.n ? 'Venta de ' + at.n : 'Todavía no se sabe de quién es', 52, y - 5, 15, N); txt(lim(at.por).charAt(0).toUpperCase() + lim(at.por).slice(1) + '.', 52, y - 22, 9.5, F, gris); y -= 46;
  if (o.ine && o.ine.length && !o.sinPrivados) {
    let x = 40, alto = 0; for (const b of o.ine.slice(0, 2)) { try { const im = await d.embedJpg(b), k = Math.min(262 / im.width, 165 / im.height); p.drawImage(im, { x, y: y - im.height * k, width: im.width * k, height: im.height * k }); alto = Math.max(alto, im.height * k); x += 270; } catch (e) {} }
    if (alto) { y -= alto + 11; txt('INE' + (h.ineComo ? ' · encontrada ' + h.ineComo : ''), 40, y, 8, F, gris); y -= 8; }
  }
  const nomD = { curp: 'CURP', rfc: 'RFC', idfin: 'Solicitud de crédito' }, val = t => ((h.datos || {})[t] || []).map(x => x.v), D = [], pon = (k, z, n) => { if (z) D.push([k, String(z), n]); };
  pon('Cliente', c.nombre, 1); pon('Celular', c.celular ? cel(c.celular) : ''); pon('Otros celulares', c.otros.map(cel).join(', ')); pon('Correo', c.correo.join(', ')); ['curp', 'rfc', 'idfin'].forEach(t => pon(nomD[t], val(t).join(', ')));
  ((h.claude || {}).ficha || []).forEach(z => pon(z.k + (z.supuesto ? ' (supuesto)' : ''), z.v, 2));
  const pri = (h.linea || []).filter(e => e.t <= v.fecha && !e.otro && !/^factura/.test(e.que))[0], dias = pri ? Math.round((v.fecha - pri.t) / 864e5) : 0;
  pon('Cómo llegó', h.origen === 'sin comprobar' ? '' : h.origen); if (pri) { pon('Primer contacto', f(pri.t) + ' · ' + pri.quien + ': ' + pri.que); pon('Tardó en comprar', dias < 1 ? 'el mismo día' : dias === 1 ? '1 día' : dias + ' días'); }
  pon('La tramitó', h.tramito); pon('Precio', v.precio ? '$' + Number(v.precio).toLocaleString('en-US') : ''); pon('Pago', v.pago); pon('Serie', v.serie); if ((h.agencias || []).length > 1) pon('Agencias que lo vieron', h.agencias.join(', '));
  if (!(o.ine && o.ine.length)) pon('INE', h.ine ? 'no se ha encontrado' : '');
  y -= 6; D.forEach(z => { const L2 = parte(z[1], 372, z[2] === 1 ? N : F, 10.5), K2 = parte(z[0], 142, F, 9.5), n = Math.max(L2.length, K2.length); salto(13 * n + 8); p.drawLine({ start: { x: 40, y: y + 11 }, end: { x: 572, y: y + 11 }, thickness: .5, color: linea }); K2.forEach((l, i) => txt(l, 40, y - i * 12, 9.5, F, gris)); L2.forEach((l, i) => txt(l, 196, y - i * 13, 10.5, z[2] === 1 ? N : F)); y -= 13 * n + 6; });
  h.ojo.forEach(z => { parte('OJO: ' + z, 530, N, 9.5).forEach(l => { salto(13); txt(l, 40, y - 2, 9.5, N, naranja); y -= 13; }); });
  ((h.claude || {}).avisos || []).forEach(z => parte('OJO: ' + z, 530, N, 9.5).forEach(l => { salto(13); txt(l, 40, y - 2, 9.5, N, naranja); y -= 13; }));
  /* ---------- la historia ---------- */
  p = d.addPage([612, 792]); y = 752; txt('La historia de esta venta', 40, y, 17, N); y -= 12;
  if (h.claude && h.claude.resumen) { y -= 8; parte(h.claude.resumen, 530, F, 10.5).forEach(l => { salto(14); txt(l, 40, y, 10.5); y -= 14; }); }
  if ((h.trabajo || []).length) {
    titulo('Con quién habló y cuánto');
    h.trabajo.forEach(w => { salto(26); txt(w.quien, 40, y, 10, N); y -= 12; w.hechos.forEach(z => { const cuando = z.t1 ? f(z.t1) + (z.t2 && z.t2 !== z.t1 ? ' a ' + f(z.t2) : '') : 'sin hora guardada'; const L2 = parte(z.que + (z.n > 1 ? ' · ' + z.n + ' veces' : ''), 250, F, 9.5); salto(11 * L2.length + 3); L2.forEach((l, i) => txt(l, 52, y - i * 11, 9.5)); txt(cuando, 310, y, 8.5, F, gris); txt(z.fuente, 478, y, 8.5, F, gris); y -= 11 * L2.length + 2; }); y -= 2; });
  }
  titulo('Paso a paso');
  historia();
  if ((h.evidencia || []).length) { titulo('Evidencia presentada'); const EV = {}; ((h.claude || {}).evidencia || []).forEach(z => { EV[z.id] = z; }); h.evidencia.forEach(e => { const q = EV[e.id]; parte(e.cuando + ' · ' + e.quien + ': ' + e.texto + (e.nombre ? ' [archivo: ' + e.nombre + ']' : ''), 530, F, 9.5).forEach(l => { salto(12); txt(l, 40, y, 9.5); y -= 12; }); parte(q ? ({ si: 'CREÍBLE: ', no: 'NO ES CREÍBLE: ', dudosa: 'DUDOSA: ' }[q.creible] || '') + q.porque : 'Claude la revisa a las 7 pm.', 520, N, 9).forEach(l => { salto(12); txt(l, 50, y, 9, N, q ? (q.creible === 'si' ? verde : naranja) : gris); y -= 13; }); y -= 3; }); }
  if (((h.claude || {}).hallazgos || []).length) { titulo('Lo que encontró Claude'); h.claude.hallazgos.forEach(z => parte((z.supuesto ? 'SUPUESTO: ' : '') + z.dato + ' [' + z.fuente + ']', 520, F, 9.5).forEach((l, i) => { salto(12); txt((i ? '  ' : '- ') + l, 40, y, 9.5); y -= 12; })); }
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
if (typeof window !== 'undefined') window.ivirPdf = ivirPdf;
if (typeof module !== 'undefined') module.exports = { ivirPdf, ivirTapa };
