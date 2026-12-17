/* Cifras del Ejecutivo sin cifrar, solo números (Fer 17-dic 00:54, para el chat Checklist).
 * Se guarda en el Drive privado de los RepVentas, nunca en el repo ni en la página.
 * Dos partes:
 *  - calculado: lo que sale del maestro (estado de resultados por sucursal, avance y ranking), tal cual lo usa la página.
 *  - pantalla: el texto que la página pinta en el panel y en el resumen de arriba de cada pestaña.
 *    Se abre la página con jsdom. De las pestañas con clientes (quejas, esperando, leads, aprobados) solo se toma el resumen de arriba, nunca la lista. */
"use strict";
const MX = "America/Mexico_City";
const r2 = (x) => Math.round((Number(x) || 0) * 100) / 100;

function calculado(app, E) {
  const M = app.last, out = { mes: M + 1, sucursales: {} };
  for (const k of Object.keys(app.pl || {})) {
    const d = app.pl[k], m = {}, a = {};
    for (const f of ["u", "v", "c", "ub", "g", "ua"]) {
      const r = (d[f] && d[f].r) || [];
      m[f] = r2(r[M]); a[f] = r2(r.slice(0, M + 1).reduce((s, x) => s + (Number(x) || 0), 0));
    }
    const nom = { u: "motos", v: "venta", c: "costo", ub: "utilidad_bruta", g: "gastos", ua: "utilidad" }, mm = {}, aa = {};
    for (const f of Object.keys(m)) { mm[nom[f]] = m[f]; aa[nom[f]] = a[f]; }
    out.sucursales[k] = { nombre: d.name, mes: mm, anio_hasta_el_mes: aa };
  }
  try { out.ranking = E.ranking(app); } catch (e) { out.ranking = null; }
  return out;
}

async function pantalla(html) {
  let JSDOM, VirtualConsole;
  try { ({ JSDOM, VirtualConsole } = require("jsdom")); } catch (e) { return { error: "sin jsdom" }; }
  const vc = new VirtualConsole(), errores = [];
  vc.on("jsdomError", (e) => errores.push(String((e && e.message) || e).slice(0, 160)));
  const dom = new JSDOM(html, { runScripts: "dangerously", pretendToBeVisual: true, url: "https://cifras.local/conciliacion/", virtualConsole: vc,
    beforeParse(w) { w.matchMedia = w.matchMedia || (() => ({ matches: false, addListener() {}, removeListener() {}, addEventListener() {}, removeEventListener() {} })); w.scrollTo = () => {}; } });
  const w = dom.window, d = w.document, espera = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const texto = (el) => (el ? el.textContent.replace(/\s+/g, " ").trim() : null);
  await espera(1500);
  const out = { panel: texto(d.getElementById("v-panel")) };
  // vistas sin datos de clientes: se toma toda la vista. Con clientes: solo el resumen (…-hero).
  const VISTAS = { ranking: null, resultados: "rs-hero", tendencia: "td-hero", inv: "iv-hero", quejas: "qj-hero", corte: "ct-hero", leads: "ld-hero", aprob: "ap-hero" };
  const COMPLETA = { ranking: 1, resultados: 1, tendencia: 1 };
  for (const v of Object.keys(VISTAS)) {
    try {
      w.location.hash = v; await espera(400);
      const sec = d.getElementById("v-" + v);
      out[v] = COMPLETA[v] ? texto(sec) : texto(d.getElementById(VISTAS[v]));
    } catch (e) { out[v] = "error: " + ((e && e.message) || e); }
  }
  if (errores.length) out.errores = errores.slice(0, 5);
  w.close();
  return out;
}

async function cifras(html, app, E) {
  const ahora = new Date();
  const res = { generado: ahora.toISOString(), generado_mx: ahora.toLocaleString("es-MX", { timeZone: MX }), nota: "Solo números del Ejecutivo. Sin datos de clientes." };
  try { res.calculado = calculado(app, E); } catch (e) { res.calculado = { error: (e && e.message) || String(e) }; }
  try { res.pantalla = await pantalla(html); } catch (e) { res.pantalla = { error: (e && e.message) || String(e) }; }
  return res;
}

module.exports = { cifras };
