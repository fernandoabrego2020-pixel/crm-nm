/* Lo que suma la ficha del libro maestro (EDO RES), agencia por agencia. Solo lee.
 * Las hojas VTAS del libro suman con SUBTOTAL: cuenta lo que está a la vista y hasta donde llega el rango. Por eso la ficha se separa del
 * Ejecutivo cuando un renglón nace oculto, cuando un traspaso trae importe o cuando la agencia corrige un renglón que el libro ya tenía
 * (Juntar solo agrega renglones nuevos, no corrige los viejos: así quedó el 407 de Almoloya, 29-dic-2026).
 * visto(u8, "AAAA-MM") -> { ten: { v, c, ocultos, otros, hasta, ult }, … }
 *   v, c = venta y costo a la vista · ocultos = renglones del mes que no se ven · otros = renglones con importe de otro mes a la vista
 *   hasta = último renglón que alcanza la suma · ult = último renglón con venta */
"use strict";
const { arreglarLibro, celdas, valor, col, norm, at } = require("./arreglo.js");
const HOJA = { ten: /^ten\b/i, ler: /^ler\b/i, atl: /^atl\b/i, san: /^san\b/i, alm: /^alm\b/i, val: /^vbr\b/i, off: /off ?road/i };
const n0 = (x) => (typeof x === "number" && isFinite(x) ? x : 0), r2 = (x) => Math.round(x * 100) / 100;
const mesDe = (x) => (typeof x === "number" && x > 40000 && x < 60000 ? new Date(Math.round((x - 25569) * 864e5)).toISOString().slice(0, 7) : "");
async function visto(u8, mes) {
  const o = {};
  await arreglarLibro(u8, (h) => /vta/i.test(h) && Object.values(HOJA).some((re) => re.test(h.trim())), "libro", (xml, et, ss) => {
    const hoja = et.split(" · ").pop().trim(), k = Object.keys(HOJA).find((q) => HOJA[q].test(hoja)); if (!k || o[k]) return null;
    const re = /<row\b([^>]*?)(?:\/>|>([\s\S]*?)<\/row>)/g; let m, C = null, i = 0, hasta = 0; const s = { v: 0, c: 0, ocultos: 0, otros: 0, hasta: 0, ult: 0 };
    while ((m = re.exec(xml))) {
      if (!m[2] || m[2].indexOf("<c") < 0) continue; const r = Number(at(m[1], "r")), cs = celdas(m[2]);
      if (!C && ++i <= 25) {   // encabezado: Folio y dos veces «Con IVA» (venta y costo)
        const h = {}; for (const c of cs) h[col(c.a)] = norm(valor(c, ss)); const ks = Object.keys(h).sort((a, b) => a.length - b.length || (a < b ? -1 : 1)), de = (t) => ks.filter((q) => h[q] === t);
        if (de("folio").length && de("con iva").length > 1) { C = { mes: de("mes")[0], v: de("con iva")[0], c: de("con iva")[1], hdr: r }; }
      }
      if (!C) { for (const c of cs) { const f = /<f\b[^>]*>SUBTOTAL\((?:9|109),([A-Z]+)\d+:\1(\d+)\)<\/f>/i.exec(c.in); if (f) (s.sumas = s.sumas || {})[f[1]] = Number(f[2]); } continue; }
      if (r <= C.hdr) continue;
      let me = "", v = 0, co = 0; for (const c of cs) { const K = col(c.a); if (K === C.mes) me = mesDe(valor(c, ss)); else if (K === C.v) v = n0(valor(c, ss)); else if (K === C.c) co = n0(valor(c, ss)); }
      if (!v && !co) continue; s.ult = r; const oculto = /\bhidden="(1|true)"/.test(m[1]);
      if (me === mes) { if (oculto) s.ocultos++; } else if (!oculto) s.otros++;
      if (!oculto) { s.v += v; s.c += co; }
    }
    if (!C) return null; s.hasta = (s.sumas || {})[C.v] || 0; delete s.sumas; s.v = r2(s.v); s.c = r2(s.c); o[k] = s; return null;
  });
  return o;
}
module.exports = { visto };
