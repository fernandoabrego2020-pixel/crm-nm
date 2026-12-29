/* Cuadro 7 (Ejecutivo), 29-dic-2026. Lo llama arreglo.js con ARREGLO=c7_ver | c7_revisar | c7_aplicar.
 * c7_cruza    solo lectura: renglón por renglón, el libro contra el RepVentas de las 7 agencias (folio y columna, sin importes).
 * c7_ver      solo lectura: imprime las FÓRMULAS (no importes) de la ficha EDO RES y cuántos renglones de diciembre están ocultos en cada hoja VTAS.
 * c7_revisar  dice qué celdas cambiaría; no guarda nada.
 * c7_aplicar  guarda, con respaldo cifrado antes. Solo con el sí de Fer. ARREGLO7_PATHCROSS=1 incluye la preventa de Aodes (otro sí aparte).
 * Cambia celdas de renglones que ya existen; no agrega ni borra renglones. */
"use strict";
module.exports = async function (H, modo) {
  const { arreglarLibro, celdas, valor, col, poner, sinGuardado, norm, at, bajar, subir, respaldo, api } = H;
  const APLICAR = modo === "c7_aplicar", PATH = process.env.ARREGLO7_PATHCROSS === "1", n = (x) => Number(x) || 0;
  const DIC = (x) => n(x) >= 46357 && n(x) < 46388;   // 1 al 31 de dic-2026 en número de Excel
  const regla = (suc, v, C) => {   // qué celdas cambiar en un renglón de ventas; v = valores por columna, C = columnas
    const fo = Number(v[C.folio]), cod = norm(v[C.cod]).replace(/ /g, ""), t = norm(v[C.tipo]), s = [];
    if (!DIC(v[C.mes])) return s;
    const trasp = (f, re) => fo === f && re.test(cod) && /^traspaso/.test(t) && n(v[C.costo]) > 0 && !n(v[C.venta]);
    if (suc === "lerma" && trasp(988, /^0882acorazada150/)) s.push([C.costo, { n: 0 }]);
    if (suc === "santiago" && (trasp(899, /^0504acorazada150/) || trasp(900, /^0882acorazada150/))) s.push([C.costo, { n: 0 }]);
    // Almoloya 407 (5-dic): en su RepVentas ese traspaso ya va en 0 y 0; el libro se quedó con la primera captura (venta = costo) y, al poner diciembre a la vista, la sumaba como venta
    if (suc === "almoloya" && fo === 407 && /^traspaso/.test(t) && n(v[C.venta]) > 0 && Math.abs(n(v[C.venta]) - n(v[C.costo])) < 0.01) s.push([C.venta, { n: 0 }], [C.costo, { n: 0 }]);
    // Aodes 5-dic: la agencia anotó «PREVENTA PENDIENTE ENTREGA», sin folio ni serie; en SICAR no hay ticket. Al entregarla, el robot agrega la venta de verdad. Lo cobrado (Pagos) no se toca.
    if (suc === "aodes" && PATH && !String(v[C.folio] == null ? "" : v[C.folio]).trim() && /^pathcross300l$/.test(cod) && /^moto/.test(t) && n(v[C.venta]) > 0 && n(v[C.costo]) > 0) s.push([C.tipo, { t: "PREVENTA" }], [C.venta, { n: 0 }], [C.costo, { n: 0 }]);
    return s;
  };
  const filasDe = (xml) => { const F = [], re = /<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g; let m; while ((m = re.exec(xml))) F.push({ i: m.index, x: m[0] }); return F; };
  const columnas = (F, ss) => { for (const f of F.slice(0, 25)) { const h = {}; for (const c of celdas(f.x)) h[col(c.a)] = norm(valor(c, ss)); const ks = Object.keys(h).sort((a, b) => a.length - b.length || (a < b ? -1 : 1)), de = (t) => ks.filter((k) => h[k] === t);
    if (de("folio").length && de("con iva").length > 1) return { folio: de("folio")[0], tipo: de("tipo")[0], mes: de("mes")[0], cod: de("codigo")[0], venta: de("con iva")[0], costo: de("con iva")[1] }; } return null; };
  const SUCDE = [[/^ler\b/i, "lerma"], [/^san\b/i, "santiago"], [/off ?road/i, "aodes"], [/^alm\b/i, "almoloya"]];
  const cambia = (suc0, tot) => (xml, et, ss) => {
    const F = filasDe(xml), C = columnas(F, ss); if (!C || !C.mes || !C.cod || !C.tipo) return null;
    const hoja = et.split(" · ").pop(), suc = suc0 || (SUCDE.find((q) => q[0].test(hoja.trim())) || [])[1], ch = []; if (!suc) return null; let pre = 0;
    for (const f of F) {
      if (!/<c\b/.test(f.x)) continue; const v = {}; for (const c of celdas(f.x)) v[col(c.a)] = valor(c, ss); let x = f.x;
      const s = regla(suc, v, C); if (s.length === 3 && ++pre > 1) throw new Error(et + ": hay más de una preventa sin folio, no se toca nada"); if (s.length) { for (const [K, q] of s) x = poner(x, K, q); x = sinGuardado(x); console.log(`${et}: renglón ${at(f.x, "r")} folio «${v[C.folio] == null ? "" : v[C.folio]}»: ${s.length} celdas`); tot.n += s.length; }
      // Almoloya: diciembre nació oculto (copió el renglón de molde) y los totales del libro solo suman lo que se ve
      if (suc === "almoloya" && !suc0 && DIC(v[C.mes]) && /^<row\b[^>]*\bhidden="(1|true)"/.test(x)) { x = x.replace(/^(<row\b[^>]*?)\s+hidden="(?:1|true)"/, "$1"); tot.o = (tot.o || 0) + 1; }
      if (x !== f.x) ch.push([f, x]);
    }
    if (!ch.length) return null; let out = xml; for (const [f, x] of ch.sort((p, q) => q[0].i - p[0].i)) out = out.slice(0, f.i) + x + out.slice(f.i + f.x.length); return out;
  };
  if (modo === "local") return { cambia };   // para la prueba con archivos en disco
  if (modo === "c7_ver") {
    const r = await bajar("maestro"); await arreglarLibro(r.u8, () => true, "maestro", (xml, et, ss) => {
      const hoja = et.split(" · ").pop().trim();
      if (/^EDO RES$/i.test(hoja)) for (const f of filasDe(xml).slice(0, 45)) { const q = celdas(f.x).filter((c) => /<f\b/.test(c.in)).map((c) => at(c.a, "r") + "=" + ((/<f\b[^>]*>([^<]*)<\/f>/.exec(c.in) || [])[1] || "(compartida)")), fijas = celdas(f.x).filter((c) => /<v>/.test(c.in) && !/<f\b/.test(c.in) && !at(c.a, "t")).map((c) => at(c.a, "r")); if (q.length || fijas.length) console.log("EDO RES: " + q.join(" | ") + (fijas.length ? " · ESCRITAS A MANO: " + fijas.join(",") : "")); }
      const F = filasDe(xml), C = /vta/i.test(hoja) ? columnas(F, ss) : null; if (C && C.mes) { let vis = 0, oc = 0; for (const f of F) { if (!/<c\b/.test(f.x)) continue; const c = celdas(f.x).find((q) => col(q.a) === C.mes); if (c && DIC(valor(c, ss))) /^<row\b[^>]*\bhidden="(1|true)"/.test(f.x) ? oc++ : vis++; } console.log(`${hoja}: diciembre a la vista ${vis}, ocultos ${oc}`); }
      return null; }); return;
  }
  if (modo === "c7_cruza") {   // solo lectura: renglón por renglón, diciembre del libro contra el RepVentas de cada agencia. Al log solo va el folio y qué columna difiere, nunca importes ni clientes
    const HOJA = { tenancingo: /^ten\b/i, lerma: /^ler\b/i, atlacomulco: /^atl\b/i, santiago: /^san\b/i, almoloya: /^alm\b/i, valle: /^vbr\b/i, aodes: /off ?road/i };
    const lee = async (u8, prueba) => { const R = { filas: [], arriba: [] }; await arreglarLibro(u8, prueba, "", (xml, et, ss) => { const F = filasDe(xml), C = columnas(F, ss); if (!C || !C.mes || R.filas.length) return null;
      for (const f of F) { if (!/<c\b/.test(f.x)) continue; const cs = celdas(f.x), v = {}; for (const c of cs) v[col(c.a)] = valor(c, ss); const r = Number(at(f.x.slice(0, f.x.indexOf(">")), "r"));
        if (r < 7) for (const c of cs) { const m = /<f\b[^>]*>([^<]*)<\/f>/.exec(c.in); if (m && [C.venta, C.costo].includes(col(c.a))) R.arriba.push(at(c.a, "r") + "=" + m[1]); }
        const oc = /^<row\b[^>]*\bhidden="(1|true)"/.test(f.x), num = typeof v[C.venta] === "number" || typeof v[C.costo] === "number";
        if (!DIC(v[C.mes])) { if (!oc && num && r > 6 && (n(v[C.venta]) || n(v[C.costo]))) R.otros = (R.otros || 0) + 1; continue; }
        R.filas.push({ r, oc, fo: String(v[C.folio] == null ? "" : v[C.folio]).trim(), cod: norm(v[C.cod]).replace(/ /g, ""), t: norm(v[C.tipo]), v: n(v[C.venta]), c: n(v[C.costo]) }); }
      return null; }); return R; };
    const inf = Object.assign({}, (await api("trep_info", { sucs: Object.keys(HOJA) })).info || {}, (await api("trep_info", { sucs: Object.keys(HOJA).map((k) => k + "_inc") })).info || {}), fe = (k) => (inf[k] && inf[k].fecha ? String(inf[k].fecha) : "");
    const M = await bajar("maestro"); let mal = 0, vistas = 0;
    for (const s of Object.keys(HOJA)) {
      const k = fe(s + "_inc") > fe(s) ? s + "_inc" : s, rv = await bajar(k); if (!rv) { console.log(s + ": sin RepVentas"); continue; } vistas++;
      const A = await lee(M.u8, (h) => HOJA[s].test(h.trim()) && /vta/i.test(h)), B = await lee(rv.u8, (h) => /vta|venta/i.test(h)), g = (L) => { const o = {}; for (const x of L) (o[x.fo + "|" + x.cod] = o[x.fo + "|" + x.cod] || []).push(x); return o; }, a = g(A.filas), b = g(B.filas), dif = [];
      for (const q of new Set([...Object.keys(a), ...Object.keys(b)])) { const x = a[q] || [], y = b[q] || [], su = (L, c) => L.reduce((t, z) => t + z[c], 0), d = [];
        if (x.length !== y.length) d.push("renglones " + x.length + "≠" + y.length); if (Math.abs(su(x, "v") - su(y, "v")) > 0.01) d.push("venta"); if (Math.abs(su(x, "c") - su(y, "c")) > 0.01) d.push("costo"); if (x[0] && y[0] && x[0].t !== y[0].t) d.push("tipo " + x[0].t + "≠" + y[0].t);
        if (d.length) dif.push("folio " + (q.split("|")[0] || "(vacío)") + (x[0] ? " renglón " + x.map((z) => z.r).join(",") : "") + ": " + d.join(", ")); }
      const ve = A.filas.filter((x) => !x.oc), T = (L, c) => L.reduce((t, z) => t + z[c], 0), ig = (c) => (Math.abs(T(ve, c) - T(B.filas, c)) < 1 ? "igual" : "DISTINTO"); if (dif.length || ig("v") !== "igual" || ig("c") !== "igual") mal++;
      console.log(`${s} (${k}): libro ${A.filas.length} renglones de diciembre, ${A.filas.length - ve.length} ocultos, ${A.otros || 0} de otro mes a la vista · RepVentas ${B.filas.length} · venta a la vista ${ig("v")} · costo ${ig("c")} · ${A.arriba.join(" ; ").slice(0, 160)}`); dif.forEach((x) => console.log("   " + x));
    }
    console.log(mal ? mal + " agencias con diferencias, de " + vistas + " revisadas" : "libro = RepVentas en " + vistas + " de 7 agencias"); return;
  }
  const claves = ["maestro", "lerma", "santiago", "aodes", "lerma_inc", "santiago_inc", "aodes_inc"], info = (await api("trep_info", { sucs: claves })).info || {};
  for (const k of claves) {
    if (!info[k]) { console.log(k + ": no hay archivo"); continue; }
    const r = await bajar(k), suc0 = k === "maestro" ? "" : k.replace("_inc", ""), tot = { n: 0 }, out = await arreglarLibro(r.u8, () => true, k, cambia(suc0, tot));
    if (!out) { console.log(k + ": sin cambio"); continue; }
    if (await arreglarLibro(out, () => true, k + " (comprobación)", cambia(suc0, { n: 0 }))) throw new Error(k + ": quedó algo sin corregir, no se guarda");
    console.log(`${k}: ${tot.n} celdas y ${tot.o || 0} renglones a la vista ${APLICAR ? "" : "(no se guardó)"}`); if (!APLICAR) continue;
    respaldo(k + "__" + r.nombre, r.u8);
    const g = await subir(k, r.nombre, out, info[k].tipo || (k === "maestro" ? "maestro" : "generado"), info[k].extra); console.log(k + ": guardado " + (g && (g.nombre || g.ok) ? "ok" : "NO"));
  }
};
