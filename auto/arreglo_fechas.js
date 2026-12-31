/* Fechas de 4 ventas de dic-2025 en Lerma que quedaron como 31/12/26 (Fer 30-dic: sí). Lo llama arreglo.js con ARREGLO=fechas_revisar | fechas_aplicar.
 * Encuentra cada venta por su FACT y porque su fecha guardada es exactamente la equivocada. En cada libro: o hay exactamente una
 * coincidencia de cada una de las 4, o no se toca nada de ese libro. Solo cambia el valor de la celda de Fecha (conserva el estilo).
 * Correrlo dos veces no hace nada. fechas_aplicar guarda respaldo cifrado antes. En el log solo hojas, renglones y conteos. */
"use strict";
const D3025 = 46021, D3125 = 46022, MALA = (v) => v === 46386 || v === 46387;   // número de Excel: 30/12/2025 y 31/12/2025; equivocadas: 30/12/2026 (así están dos en el maestro) y 31/12/2026
const BUENAS = { "ler-345": D3025, "ler-346": D3025, "ler-347": D3025, "ler-348": D3125 };
module.exports = async function (H, modo) {
  if (/^(fechas2_|local2$)/.test(modo)) return fechas2(H, modo);
  const { arreglarLibro, celdas, valor, col, poner, norm, at, bajar, subir, respaldo, api } = H;
  const APLICAR = modo === "fechas_aplicar";
  if (!APLICAR && modo !== "fechas_revisar" && modo !== "fechas_diag" && modo !== "local") throw new Error("modo desconocido: " + modo);
  const filasDe = (xml) => { const F = [], re = /<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g; let m; while ((m = re.exec(xml))) F.push({ i: m.index, x: m[0] }); return F; };
  const columnas = (F, ss) => {
    for (const f of F.slice(0, 25)) {
      const h = {}; for (const c of celdas(f.x)) h[col(c.a)] = norm(valor(c, ss));
      const de = (t) => Object.keys(h).find((k) => h[k] === t);
      if (de("fecha") && de("folio") && de("fact")) return { fecha: de("fecha"), fact: de("fact") };
    }
    return null;
  };
  // recorre una hoja: llama a fn(fila, factura, columna de fecha, valor, ¿fórmula?) en cada renglón de las 4 ventas
  const recorre = (xml, ss, fn) => {
    const F = filasDe(xml), C = columnas(F, ss); if (!C) return;
    for (const f of F) {
      const cs = celdas(f.x), cf = cs.find((c) => col(c.a) === C.fact); if (!cf) continue;
      const k = String(valor(cf, ss) == null ? "" : valor(cf, ss)).toLowerCase().replace(/\s+/g, "");
      if (!Object.prototype.hasOwnProperty.call(BUENAS, k)) continue;
      const c = cs.find((q) => col(q.a) === C.fecha);
      fn(f, k, C.fecha, c ? valor(c, ss) : null, !!c && (/<f\b/.test(c.in) || !!at(c.a, "t")));   // fórmula o texto: no se considera igual
    }
  };
  const examina = async (u8, etq) => {
    const R = {}; for (const k in BUENAS) R[k] = { mal: [], bien: [] };
    await arreglarLibro(u8, () => true, etq, (xml, et, ss) => {
      const hoja = et.split(" · ").pop();
      recorre(xml, ss, (f, k, L, v, raro) => { if (raro) return; const r = hoja + " renglón " + at(f.x, "r"); if (MALA(v)) R[k].mal.push(r); else if (v === BUENAS[k]) R[k].bien.push(r); });
      return null;
    });
    return R;
  };
  // regresa { u8: libro nuevo | null, estado: "listo" | "ya" | "no" }
  const corrige = async (u8, etq) => {
    const R = await examina(u8, etq), ks = Object.keys(BUENAS);
    ks.forEach((k, i) => console.log(`${etq}: venta ${i + 1} de 4: con fecha equivocada ${R[k].mal.length} (${R[k].mal.join(", ") || "-"}), ya correcta ${R[k].bien.length}`));
    if (ks.every((k) => !R[k].mal.length && R[k].bien.length === 1)) { console.log(etq + ": ya estaba bien, 0 cambios"); return { u8: null, estado: "ya" }; }
    if (!ks.every((k) => R[k].mal.length === 1 && !R[k].bien.length)) { console.log(etq + ": no hay exactamente una coincidencia de cada una; NO se toca nada"); return { u8: null, estado: "no" }; }
    let n = 0;
    const out = await arreglarLibro(u8, () => true, etq, (xml, et, ss) => {
      const ch = [];
      recorre(xml, ss, (f, k, L, v, raro) => { if (!raro && MALA(v)) ch.push([f, poner(f.x, L, { n: BUENAS[k] })]); });
      if (!ch.length) return null;
      let o = xml; for (const [f, x] of ch.sort((p, q) => q[0].i - p[0].i)) o = o.slice(0, f.i) + x + o.slice(f.i + f.x.length);
      n += ch.length; return o;
    });
    const Q = await examina(out, etq);
    if (n !== 4 || !ks.every((k) => !Q[k].mal.length && Q[k].bien.length === 1)) throw new Error(etq + ": la comprobación no cuadra, no se guarda");
    console.log(etq + ": 4 celdas listas");
    return { u8: out, estado: "listo" };
  };
  if (modo === "local") return { corrige };   // para la prueba con archivos en disco
  if (modo === "fechas_diag") {   // solo lectura: cómo están guardados esos renglones (folio, factura y número de fecha; nada de clientes)
    const r = await bajar("maestro");
    await arreglarLibro(r.u8, (n) => /^LER VTAS/i.test(n), "maestro", (xml, et, ss) => {
      const F = filasDe(xml), C = columnas(F, ss); console.log(et + ": columnas " + JSON.stringify(C));
      const enc = F.slice(0, 25).map((f) => { const h = {}; for (const c of celdas(f.x)) h[col(c.a)] = norm(valor(c, ss)); return h; }).find((h) => Object.values(h).includes("fact")) || {}, FO = Object.keys(enc).find((k) => enc[k] === "folio");
      for (const f of F) { const cs = celdas(f.x), v = (L) => { const c = cs.find((q) => col(q.a) === L); return c ? valor(c, ss) : null; }, fo = Number(v(FO)); if (fo >= 766 && fo <= 773) { const c = cs.find((q) => col(q.a) === C.fecha); console.log(et + " renglón " + at(f.x, "r") + " · folio " + fo + " · fact " + JSON.stringify(v(C.fact)) + " · fecha " + JSON.stringify(v(C.fecha)) + (c && /<f\b/.test(c.in) ? " (fórmula)" : "") + (c && at(c.a, "t") ? " t=" + at(c.a, "t") : "")); } }
      return null;
    });
    return;
  }
  const claves = ["lerma", "lerma_inc", "maestro"], info = (await api("trep_info", { sucs: claves })).info || {};
  let mal = 0;
  for (const k of claves) {
    if (!info[k]) { console.log(k + ": no hay archivo"); if (k !== "lerma_inc") mal++; continue; }
    const r = await bajar(k); if (!r) { console.log(k + ": no se pudo bajar"); mal++; continue; }
    const res = await corrige(r.u8, k);
    if (res.estado === "no") mal++;
    if (!res.u8) continue;
    if (!APLICAR) { console.log(k + ": solo revisión, no se guardó"); continue; }
    respaldo(k + "__" + r.nombre, r.u8);
    const ahora = ((await api("trep_info", { sucs: [k] })).info || {})[k];
    if (!ahora || String(ahora.fecha) !== String(info[k].fecha)) { console.log(k + ": el archivo cambió mientras tanto, no se guarda; volver a correr"); mal++; continue; }
    const g = await subir(k, r.nombre, res.u8, info[k].tipo || (k === "maestro" ? "maestro" : "generado"), info[k].extra);
    const ok = g && (g.nombre || g.ok); console.log(k + ": guardado " + (ok ? "ok" : "NO")); if (!ok) mal++;
  }
  if (mal) throw new Error(mal + " libros sin quedar; revisar el log");
};

/* Segunda tanda (Fer 30-dic: sí): 14 renglones de dic-2025 guardados con año 2026. ARREGLO=fechas2_revisar | fechas2_aplicar.
 * Anulación del ticket 767 (ventas de Lerma) y 13 pagos de Almoloya. Cada uno se ubica por ticket y fecha equivocada exacta; solo se le quita
 * un año (número de Excel menos 365). En los RepVentas tienen que estar todos mal (o todos ya bien); en el maestro se acepta que algunos ya estén bien. */
const ANIO = 365;
// [ticket, fecha equivocada, renglones de ese ticket con esa fecha ya corregida contando éste]  (el 214 tiene además un pago que siempre estuvo bien)
const GRUPOS = {
  lerma: { hoja: { lerma: /^tol ventas$/i, maestro: /^ler vtas$/i }, ticket: "folio", fecha: "fecha", tipo: /^anulacion/, lista: [[767, 46386, 1]] },
  almoloya: { hoja: { almoloya: /^alm ?pagos$/i, maestro: /^alm ?pagos$/i }, ticket: "operacion de venta", fecha: "fecha pago", tipo: null,
    lista: [[214, 46379, 2], [216, 46379, 1], [217, 46379, 1]].concat([219, 220, 221, 222, 223, 224, 225, 226, 227, 228].map((t) => [t, 46381, 1])) },
};
async function fechas2(H, modo) {
  const { arreglarLibro, celdas, valor, col, poner, norm, at, bajar, subir, respaldo, api } = H;
  const APLICAR = modo === "fechas2_aplicar";
  if (!APLICAR && modo !== "fechas2_revisar" && modo !== "local2") throw new Error("modo desconocido: " + modo);
  const filasDe = (xml) => { const F = [], re = /<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g; let m; while ((m = re.exec(xml))) F.push({ i: m.index, x: m[0] }); return F; };
  // recorre los renglones del grupo en una hoja: fn(fila, índice en la lista, columna de fecha, "mal" | "bien")
  const recorre = (xml, ss, G, fn) => {
    const F = filasDe(xml); let C = null;
    for (const f of F.slice(0, 25)) {
      const h = {}; for (const c of celdas(f.x)) h[col(c.a)] = norm(valor(c, ss));
      const de = (t) => Object.keys(h).find((k) => h[k] === t);
      if (de(G.ticket) && de(G.fecha) && (!G.tipo || de("tipo"))) { C = { t: de(G.ticket), f: de(G.fecha), tipo: de("tipo") }; break; }
    }
    if (!C) return false;
    for (const f of F) {
      const cs = celdas(f.x), de = (L) => cs.find((c) => col(c.a) === L), ct = de(C.t), cf = de(C.f); if (!ct || !cf) continue;
      if (/<f\b/.test(cf.in) || at(cf.a, "t")) continue;   // fórmula o texto: no se toca ni se cuenta
      if (G.tipo) { const c = de(C.tipo); if (!c || !G.tipo.test(norm(valor(c, ss)))) continue; }
      const t = Number(valor(ct, ss)), v = valor(cf, ss);
      G.lista.forEach(([tk, mala], i) => { if (t === tk && (v === mala || v === mala - ANIO)) fn(f, i, C.f, v === mala ? "mal" : "bien"); });
    }
    return true;
  };
  const libro = (k) => k.replace("_inc", "");
  const gruposDe = (k) => Object.keys(GRUPOS).filter((g) => GRUPOS[g].hoja[libro(k)]);
  const examina = async (u8, k) => {
    const R = {}; for (const g of gruposDe(k)) R[g] = { hojas: 0, n: GRUPOS[g].lista.map(() => ({ mal: 0, bien: 0 })), mal: [] };
    await arreglarLibro(u8, () => true, k, (xml, et, ss) => {
      const hoja = et.split(" · ").pop().trim();
      for (const g of gruposDe(k)) {
        if (!GRUPOS[g].hoja[libro(k)].test(hoja)) continue;
        if (recorre(xml, ss, GRUPOS[g], (f, i, L, q) => { R[g].n[i][q]++; if (q === "mal") R[g].mal.push(at(f.x, "r")); })) R[g].hojas++;
      }
      return null;
    });
    return R;
  };
  const corrige = async (u8, k) => {
    const R = await examina(u8, k), M = libro(k) === "maestro"; let cuadra = true, porHacer = 0, hechos = 0, esperados = 0;
    for (const g of gruposDe(k)) {
      const G = GRUPOS[g], r = R[g], mal = r.n.reduce((a, x) => a + x.mal, 0), bien = r.n.reduce((a, x) => a + x.bien, 0), tot = G.lista.reduce((a, x) => a + x[2], 0);
      const raros = G.lista.filter((x, i) => r.n[i].mal > 1 || r.n[i].mal + r.n[i].bien !== x[2]).length;
      console.log(`${k} · ${g}: hojas ${r.hojas} · con año equivocado ${mal} de ${G.lista.length} (renglones ${r.mal.join(",") || "-"}) · ya correctos ${bien} de ${tot} · casos que no cuadran ${raros}`);
      if (r.hojas !== 1 || raros) cuadra = false;
      porHacer += mal; esperados += G.lista.length;
    }
    if (cuadra && !porHacer) { console.log(k + ": ya estaba bien, 0 cambios"); return { u8: null, estado: "ya" }; }
    if (!cuadra || (!M && porHacer !== esperados)) { console.log(k + ": no aparecen exactamente los esperados; NO se toca nada"); return { u8: null, estado: "no" }; }
    const out = await arreglarLibro(u8, () => true, k, (xml, et, ss) => {
      const hoja = et.split(" · ").pop().trim(), ch = new Map();
      for (const g of gruposDe(k)) if (GRUPOS[g].hoja[libro(k)].test(hoja)) recorre(xml, ss, GRUPOS[g], (f, i, L, q) => { if (q === "mal") { ch.set(f, poner(f.x, L, { n: GRUPOS[g].lista[i][1] - ANIO })); hechos++; } });
      if (!ch.size) return null;
      let o = xml; for (const [f, x] of [...ch].sort((p, q) => q[0].i - p[0].i)) o = o.slice(0, f.i) + x + o.slice(f.i + f.x.length);
      return o;
    });
    const Q = await examina(out, k);
    if (hechos !== porHacer || gruposDe(k).some((g) => Q[g].n.some((x, i) => x.mal || x.bien !== GRUPOS[g].lista[i][2]))) throw new Error(k + ": la comprobación no cuadra, no se guarda");
    console.log(`${k}: ${hechos} celdas listas`);
    return { u8: out, estado: "listo" };
  };
  if (modo === "local2") return { corrige };
  const claves = ["lerma", "lerma_inc", "almoloya", "almoloya_inc", "maestro"], info = (await api("trep_info", { sucs: claves })).info || {};
  let mal = 0;
  for (const k of claves) {
    if (!info[k]) { console.log(k + ": no hay archivo"); if (!/_inc$/.test(k)) mal++; continue; }
    const r = await bajar(k); if (!r) { console.log(k + ": no se pudo bajar"); mal++; continue; }
    const res = await corrige(r.u8, k);
    if (res.estado === "no") mal++;
    if (!res.u8) continue;
    if (!APLICAR) { console.log(k + ": solo revisión, no se guardó"); continue; }
    respaldo(k + "__" + r.nombre, r.u8);
    const ahora = ((await api("trep_info", { sucs: [k] })).info || {})[k];
    if (!ahora || String(ahora.fecha) !== String(info[k].fecha)) { console.log(k + ": el archivo cambió mientras tanto, no se guarda; volver a correr"); mal++; continue; }
    const g = await subir(k, r.nombre, res.u8, info[k].tipo || (k === "maestro" ? "maestro" : "generado"), info[k].extra);
    const ok = g && (g.nombre || g.ok); console.log(k + ": guardado " + (ok ? "ok" : "NO")); if (!ok) mal++;
  }
  if (mal) throw new Error(mal + " libros sin quedar; revisar el log");
}
