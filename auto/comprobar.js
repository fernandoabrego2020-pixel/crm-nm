/* Comprobación del Ejecutivo antes de publicarlo (29-dic-2026).
 * Cada cifra se vuelve a calcular desde su fuente con código aparte del que la pinta:
 *   venta, utilidad bruta y motos del mes  → el RepVentas de cada agencia (el archivo, no el libro)
 *   motos                                  → SICAR sin traspasos (vtd), con el ajuste del mes en que la agencia la registró (cqm)
 *   presupuesto                            → uno solo: Ventas = Resultados
 *   leads, aprobados, ventas de ayer       → que exista el día de ayer (nunca «sin datos»)
 *   quejas                                 → una por cliente
 *   inventario                             → que estén las 7 agencias y que ningún precio esté fuera de rango contra el mismo modelo en las otras
 *   mes y año                              → que el panel no se quede en un mes viejo
 *   el libro (EDO RES)                     → que lo que suma su ficha sea lo mismo que el RepVentas, sin renglones ocultos ni de otro mes
 * grave = no se publica y se queda el Ejecutivo anterior. Lo demás se publica y queda anotado en «Ejecutivo cifras (Checklist).json» → cuadre.
 * No imprime clientes ni teléfonos: solo agencia, folio y cantidades. */
"use strict";
const SUC = { tenancingo: "ten", lerma: "ler", atlacomulco: "atl", santiago: "san", almoloya: "alm", valle: "val", aodes: "off" };
const NOM = { ten: "Tenancingo", ler: "Lerma", atl: "Atlacomulco", san: "Santiago", ins: "Institucional", alm: "Almoloya", val: "Valle", off: "Aodes" };
const norm = (s) => String(s == null ? "" : s).normalize("NFD").replace(/[\u0300-\u036f]/g, "").toUpperCase().replace(/\s+/g, " ").trim();
const ESSUC = /^(NOVAMOTOS.*|(SUCURSAL )?(LERMA|TENANCINGO|SANTIAGO( TIANGUISTENCO)?|VALLE( DE BRAVO)?|ATLACOMULCO|ALMOLOYA( DE JUAREZ)?|AODES))$/;
const n0 = (x) => (typeof x === "number" && isFinite(x) ? x : 0), r2 = (x) => Math.round(x * 100) / 100, $ = (x) => "$" + Math.round(x).toLocaleString("en-US");
const mxHoy = (d) => new Date((d || new Date()).getTime() - 6 * 36e5).toISOString().slice(0, 10), mas = (iso, n) => new Date(Date.parse(iso + "T12:00:00Z") + n * 864e5).toISOString().slice(0, 10);

// ventas de un mes (AAAA-MM) según el archivo RepVentas de una agencia: { ins|suc: {u, v, c} }, y los renglones que no cuentan
function deRepVentas(rv, k, mes) {
  const o = {}, raros = [];
  for (const h of Object.keys((rv && rv.sh) || {})) {
    const R = rv.sh[h]; const val = (f, c) => (f && f[c] ? f[c][0] : null);
    const hi = R.slice(0, 15).findIndex((f) => { const t = (f || []).map((c) => norm(c && c[0])); return t.includes("FOLIO") && t.includes("CON IVA"); }); if (hi < 0) continue;
    const enc = R[hi].map((c) => norm(c && c[0])), c = (t, d) => { const i = enc.indexOf(t); return i < 0 ? d : i; };
    const cM = c("MES", 2), cF = c("FOLIO", 5), cT = c("TIPO", 6), cA = c("ARTICULO", 8), cC = c("CLIENTE", 9), cV = c("CON IVA", 13), cK = enc.indexOf("CON IVA", cV + 1);
    for (const f of R.slice(hi + 1)) {
      if (String(val(f, cM) || "").slice(0, 7) !== mes) continue;
      const v = n0(val(f, cV)), co = n0(val(f, cK)), t = norm(val(f, cT)), art = norm(val(f, cA)), fo = String(val(f, cF) == null ? "" : val(f, cF)).trim(); if (!v && !art) continue;
      const tr = /TRASPASO/.test(t + " " + norm(val(f, 1)) + " " + art) || ESSUC.test(norm(val(f, cC))), moto = t.startsWith("MOTO") && v > 0;
      if (tr) { if (co || v) raros.push({ k, fo, que: "traspaso con importe", v, c: co }); continue; }
      if (moto && !fo) { raros.push({ k, fo: "", que: "moto sin folio", v, c: co }); }
      const kk = k === "san" && norm(val(f, 1)) === "MAGY" ? "ins" : k, a = (o[kk] = o[kk] || { u: 0, v: 0, c: 0 });
      a.v += v; a.c += co; if (moto) a.u++;
    }
    break;
  }
  return { o, raros };
}
function comprobar(app, ahora) {
  const F = [], falla = (t, grave) => F.push({ t, grave: grave ? 1 : 0 }), hoy = mxHoy(ahora), ayer = mas(hoy, -1), M = app.last, V = app.vivo || {}; let n = 0;
  const mes = String((app.avance && app.avance.fecha) || "").slice(0, 7) || (app.anio || hoy.slice(0, 4)) + "-" + ("0" + (M + 1)).slice(-2);
  // 1) venta, utilidad y motos contra el RepVentas
  const rv = app.rv || {}, suma = {}, raros = []; let nuevo = "";
  for (const s of Object.keys(SUC)) {
    if (!rv[s]) { falla("falta el RepVentas de " + NOM[SUC[s]]); continue; }
    const x = deRepVentas(rv[s], SUC[s], mes); raros.push(...x.raros); Object.assign(suma, x.o); if (!suma[SUC[s]]) suma[SUC[s]] = { u: 0, v: 0, c: 0 };
    if (hoy.slice(0, 7) > mes && Object.keys(deRepVentas(rv[s], SUC[s], hoy.slice(0, 7)).o).length) nuevo = nuevo || NOM[SUC[s]];
  }
  if (nuevo) falla("el panel sigue en " + mes + " y " + nuevo + " ya tiene ventas de " + hoy.slice(0, 7));   // así se congelaría el 1-ene
  for (const k of Object.keys(suma)) {
    const d = app.pl && app.pl[k], x = suma[k]; if (!d) continue; n += 3;
    const sf = raros.filter((q) => q.k === k && q.que === "moto sin folio"), v = d.v.r[M], ub = d.ub.r[M], u = d.u.r[M];
    // una moto sin folio puede no contar (SICAR no la tiene): se aceptan las dos cuentas
    const bien = (e, real, quita) => Math.abs(e - real) <= 5 || (sf.length && Math.abs(e - (real - quita)) <= 5);
    if (!bien(v, x.v, sf.reduce((a, q) => a + q.v, 0))) falla(NOM[k] + ": venta " + $(v) + ", RepVentas " + $(x.v), Math.abs(v - x.v) > Math.max(50000, x.v * 0.25));   // grave = disparate (17-dic: Santiago salió en $16.5 M); una corrección chica no debe congelar el panel
    if (!bien(ub, x.v - x.c, sf.reduce((a, q) => a + q.v - q.c, 0))) falla(NOM[k] + ": utilidad " + $(ub) + ", RepVentas " + $(x.v - x.c));
    if (u !== x.u && u !== x.u - sf.length) falla(NOM[k] + ": " + u + " motos, RepVentas " + x.u);
  }
  for (const q of raros) falla(NOM[q.k] + ": " + q.que + (q.fo ? " " + q.fo : "") + " (" + $(q.v || q.c) + "), hace que la ficha del libro no cuadre");
  // 2) motos contra SICAR
  const td = V.vtd;
  if (td && typeof td === "object" && !Array.isArray(td) && Object.keys(td).some((d) => d.slice(0, 7) === mes)) for (const s of Object.keys(SUC)) {
    let x = 0; for (const d of Object.keys(td)) if (d.slice(0, 7) === mes) x += n0(+(td[d] || {})[s]); x += n0(+(((app.cqm || {})[s] || {}).n));
    const k = SUC[s], e = n0(app.pl[k].u.r[M]) + (k === "san" ? n0(app.pl.ins && app.pl.ins.u.r[M]) : 0); n++; if (e !== x) falla(NOM[k] + ": " + e + " motos, SICAR " + x);
  }
  // 3) un solo presupuesto
  const T = app.pl && app.pl.total, av = (app.avance && app.avance.mes_tot) || {}; if (T && av.p) { n++; if (Math.abs(T.v.p[M] - av.p) > 10) falla("presupuesto distinto: Ventas " + $(av.p) + ", Resultados " + $(T.v.p[M])); }
  // 4) ayer no puede salir «sin datos» ni en 0 por falta de datos
  if (V.lnd) { n++; const l = V.lnd[ayer]; if (!l) falla("leads: falta el día " + ayer); else if (Object.keys(l).length < 8) falla("leads: ayer solo trae " + Object.keys(l).length + " de 8 cuentas"); else if (!Object.values(l).reduce((a, b) => a + (+b || 0), 0)) falla("leads: ayer salió en 0"); } else falla("no llegaron los leads");
  if (!Array.isArray(V.apc)) falla("no llegaron los aprobados");
  // 5) quejas: una por cliente
  if (Array.isArray(V.quejas)) { n++; const c = {}; V.quejas.forEach((q) => { if (q.t) c[q.t] = (c[q.t] || 0) + 1; }); const rep = Object.values(c).filter((x) => x > 1).length; if (rep) falla("quejas: " + rep + " clientes repetidos en la lista"); } else falla("no llegaron las quejas");
  // 6) inventario
  if (V.inv) {
    const mod = {}; for (const s of Object.keys(SUC)) { n++; const l = V.inv[s] || []; if (!l.length) falla("inventario: " + NOM[SUC[s]] + " sin motos");
      l.forEach((r) => { const id = norm(r[0]).replace(/CATT\b/, "CAT").replace(/[^A-Z0-9]/g, "").replace(/(ROJO|NEGRO|BLANCO|AZUL|VERDE|GRIS|AMARILLO|NARANJA|MARRON|DORADO|BLANCA|NEGRA|ROJA).*$/, ""); (r[4] || []).forEach((p) => { if (+p > 0) (mod[id] = mod[id] || []).push([+p, SUC[s]]); }); }); }
    for (const id of Object.keys(mod)) { const l = mod[id]; if (l.length < 3) continue; const o = l.map((x) => x[0]).sort((a, b) => a - b), med = o[Math.floor(o.length / 2)]; l.forEach(([p, k]) => { if (p > 3 * med || p < med / 3) falla("precio raro en SICAR: " + id + " en " + NOM[k] + " " + $(p) + " (las demás " + $(med) + ")"); }); }
  } else falla("no llegó el inventario");
  // 7) el libro (EDO RES): sus hojas suman lo que está a la vista y hasta donde llega el rango (app.libro sale de libro.js)
  if (app.libro) {
    const K = Object.keys(app.libro), otroMes = K.filter((k) => app.libro[k].otros);
    if (otroMes.length) falla("el libro tiene a la vista renglones de otro mes en " + otroMes.map((k) => NOM[k]).join(", ") + ": su ficha suma dos meses (falta mover el filtro a " + mes + ")");
    for (const k of K) {
      const L = app.libro[k], x = suma[k], ins = (k === "san" && suma.ins) || { v: 0, c: 0 }; if (!x) continue; n += 2;
      if (!L.otros && (Math.abs(L.v - x.v - ins.v) > 5 || Math.abs(L.c - x.c - ins.c) > 5)) falla(NOM[k] + ": la ficha del libro suma " + $(L.v) + " de venta y " + $(L.c) + " de costo; el RepVentas, " + $(x.v + ins.v) + " y " + $(x.c + ins.c));
      if (L.ocultos) falla(NOM[k] + ": " + L.ocultos + " renglones del mes están ocultos en el libro y no se suman");
      if (L.hasta && L.hasta - L.ult < 60) falla(NOM[k] + ": la suma del libro llega al renglón " + L.hasta + " y ya va en el " + L.ult);
    }
  }
  return { ok: !F.length, n, mes, fallas: F };
}
module.exports = { comprobar, deRepVentas };
