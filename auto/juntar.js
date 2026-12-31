/* Juntar archivos automático (GitHub Actions, sin la compu de Fer).
 * 1) Pide a GitHub un token firmado (OIDC) que prueba que es este workflow; el CRM lo verifica. No hay claves guardadas.
 * 2) Si alguna sucursal subió un Repventas después del último maestro: junta, guarda el maestro y actualiza el Ejecutivo cifrado.
 * La contraseña del Ejecutivo viene del secreto EJECUTIVO_CLAVE (opcional; sin ella solo se junta el maestro). */
"use strict";
process.env.TZ = "America/Mexico_City";   // fechas en hora de México aunque GitHub corra en UTC
const fs = require("fs"), path = require("path");
globalThis.XLSX = require("xlsx");
const JSZip = require("jszip");
require(path.join(__dirname, "..", "trep.js"));
const E = require(path.join(__dirname, "..", "ejecutivo.js"));
const { comprobar } = require(path.join(__dirname, "comprobar.js"));
const sinPesos = (t) => String(t).replace(/\$-?[\d,.]+/g, "$…");   // el registro de Actions es público
const M = globalThis.TREPM;
const EX = process.env.CRM_EX || "https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec";
const SUCS = ["tenancingo", "lerma", "atlacomulco", "santiago", "almoloya", "valle", "aodes"];
const PARTE = 1500000;

let OIDC = "", OIDC_T = 0;
async function oidc() {
  if (OIDC && Date.now() - OIDC_T < 4 * 60e3) return OIDC;
  const u = process.env.ACTIONS_ID_TOKEN_REQUEST_URL, t = process.env.ACTIONS_ID_TOKEN_REQUEST_TOKEN;
  if (!u || !t) throw new Error("sin permiso id-token en el workflow");
  const r = await fetch(u + "&audience=crm-novamotos", { headers: { Authorization: "Bearer " + t } });
  OIDC = (await r.json()).value; OIDC_T = Date.now(); return OIDC;
}
async function api(op, p) {
  for (let intento = 1; ; intento++) {
    try {
      const r = await fetch(EX, { method: "POST", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify({ crm: 1, req: Object.assign({ op, oidc: await oidc() }, p) }) });
      const j = JSON.parse(await r.text());
      if (j && j.err) throw new Error(op + ": " + j.err);
      return j;
    } catch (e) { if (intento >= 3) throw e; await new Promise((ok) => setTimeout(ok, 4000 * intento)); }
  }
}
async function bajar(suc) {
  const tam = 6000000, p0 = await api("trep_bajar", { suc, i: 0, tam }); if (!p0 || !p0.n) return null;
  let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await api("trep_bajar", { suc, i, tam })).parte;
  return { nombre: p0.nombre, u8: new Uint8Array(Buffer.from(b, "base64")) };
}
async function subir(suc, nombre, u8, tipo) {
  const b64 = Buffer.from(u8).toString("base64"), id = "auto" + Date.now().toString(36), n = Math.ceil(b64.length / PARTE), fids = [];
  for (let i = 0; i < n; i++) fids.push((await api("trep_parte", { suc, id, i, n, parte: b64.slice(i * PARTE, (i + 1) * PARTE) })).fid);
  return api("trep_guardar", { suc, id, n, nombre, tipo, fids });
}
// v6 (Fer 14-dic): el Ejecutivo trae el maestro para descargar, sin la hoja de precios (Sergio no ve precios).
// Quita las hojas «PRECIO…»; en las demás, las fórmulas que las usaban se quedan con su último valor.
async function maestroSinPrecios(u8) {
  const z = await JSZip.loadAsync(u8), wbP = "xl/workbook.xml", relP = "xl/_rels/workbook.xml.rels";
  let wb = await z.file(wbP).async("string"), rel = await z.file(relP).async("string"), ct = await z.file("[Content_Types].xml").async("string");
  const ent = (x) => x.replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">");
  const quitar = [];
  wb = wb.replace(/<sheet\b[^>]*\/>/g, (tag) => {
    const n = ent((tag.match(/\bname="([^"]*)"/) || [])[1] || ""), id = (tag.match(/\br:id="([^"]*)"/) || [])[1];
    if (!/precio/i.test(n)) return tag; quitar.push({ n, id }); return "";
  });
  if (!quitar.length) return u8;
  for (const q of quitar) {
    const m = rel.match(new RegExp('<Relationship\\b[^>]*\\bId="' + q.id + '"[^>]*/>'));
    if (m) { const tgt = (m[0].match(/\bTarget="([^"]*)"/) || [])[1] || ""; const f = tgt.startsWith("/") ? tgt.slice(1) : "xl/" + tgt;
      z.remove(f); z.remove(f.replace(/worksheets\/(sheet\d+\.xml)$/, "worksheets/_rels/$1.rels"));
      ct = ct.replace(new RegExp('<Override\\b[^>]*PartName="/' + f.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + '"[^>]*/>'), ""); rel = rel.replace(m[0], ""); }
  }
  // nombres definidos que apuntan a las hojas quitadas
  wb = wb.replace(/<definedName\b[^>]*>([^<]*)<\/definedName>/g, (t, v) => quitar.some((q) => ent(v).includes(q.n)) ? "" : t).replace(/<definedNames>\s*<\/definedNames>/, "");
  // la cadena de cálculo se rehace sola
  if (z.file("xl/calcChain.xml")) { z.remove("xl/calcChain.xml"); rel = rel.replace(/<Relationship\b[^>]*calcChain[^>]*\/>/, ""); ct = ct.replace(/<Override\b[^>]*calcChain[^>]*\/>/, ""); }
  // fórmulas de otras hojas que leían precios: se quedan con su valor
  for (const f of Object.keys(z.files).filter((f) => /^xl\/worksheets\/sheet\d+\.xml$/.test(f))) {
    const x = await z.file(f).async("string"); let c = 0;
    const y = x.replace(/<f\b[^>]*>([^<]*)<\/f>/g, (t, v) => quitar.some((q) => /precio/i.test(ent(v))) ? (c++, "") : t);
    if (c) z.file(f, y);
  }
  z.file(wbP, wb); z.file(relP, rel); z.file("[Content_Types].xml", ct);
  return new Uint8Array(await z.generateAsync({ type: "uint8array", compression: "DEFLATE" }));
}
async function ejecutivo(maestro, extra) {
  const g = await E.generar(JSZip, maestro, undefined, { vtd: extra && extra.vivo && extra.vivo.vtd, vtk: extra && extra.vivo && extra.vivo.vtk });
  try { const c = g.app.cqm; if (c && Object.keys(c).length) console.log("Motos registradas en otro mes que SICAR (se respeta el registrado): " + JSON.stringify(c)); } catch (e) {}
  try {   // v24 (Fer 27-dic): gastos del Proyecto Novamotos de Sergio. Al log solo va si llegaron y hasta qué día, nunca importes
    const gas = extra && extra.vivo && extra.vivo.gas, x = gas ? E.ponGastos(g.app, gas) : null; if (extra && extra.vivo) delete extra.vivo.gas;
    console.log("Gastos de Sergio: " + (x ? "puestos, capturados hasta " + x.hasta + " (Excel guardado " + x.guardado + ")" : gas ? "llegaron, sin movimientos de este mes" : "todavía no llegan"));
  } catch (e) { console.log("Gastos de Sergio: " + (e && e.message || e)); }
  try { const x = (extra && extra.vivo && extra.vivo.vtd) || {}; const m = {}; Object.keys(x).filter((d) => d >= new Date(Date.now() - 31 * 864e5).toISOString().slice(0, 10)).sort().forEach((d) => { m[d] = x[d]; }); console.log("Revisión SICAR motos por día y agencia: " + JSON.stringify(m)); } catch (e) {}
  try { const m = {}; for (const v of g.app.ventas || []) { if (v[2] !== g.app.last || v[3] !== 0 || !(v[5] > 0)) continue; const d = String(g.app.last + 1).padStart(2, "0") + "-" + String(v[7]).padStart(2, "0"); (m[d] = m[d] || {})[v[0]] = (m[d][v[0]] || 0) + 1; } console.log("Revisión RepVentas motos por día y agencia: " + JSON.stringify(Object.keys(m).sort().reduce((o, k) => (o[k] = m[k], o), {}))); } catch (e) {}
  try { const l = extra && extra.vivo && extra.vivo.lnd; console.log("Revisión lnd del CRM: " + (l && typeof l === "object" ? Object.keys(l).length + " días, último " + Object.keys(l).sort().pop() : String(l))); } catch (e) {}
  if (g.sinFolio && g.sinFolio.length) console.log("Motos sin folio y sin venta en SICAR (no cuentan): " + g.sinFolio.join(", "));
  if (extra) Object.assign(g.app, extra);
  try {   // v15 (Fer 15-dic): revisión de Valle, solo conteos, días y modelos (sin importes)
    const Mx = g.app.last, vv = (g.app.ventas || []).filter((x) => (x[0] === "val" || x[0] === "off") && x[2] === Mx && x[3] === 0 && x[5] > 0);
    const pd = {}, vis = {}, dup = [];
    for (const x of vv) { const kd = x[0] + " " + x[7]; pd[kd] = (pd[kd] || 0) + 1; const id = x[0] + "|" + x[7] + "|" + x[4] + "|" + x[5]; if (vis[id]) dup.push(x[0] + " día " + x[7] + " " + String(x[4]).slice(0, 25)); vis[id] = 1; }
    console.log("Revisión Valle (maestro): motos " + vv.filter((x) => x[0] === "val").length + " · off " + vv.filter((x) => x[0] === "off").length + " · por día " + JSON.stringify(pd) + " · modelos val " + JSON.stringify(vv.filter((x) => x[0] === "val").map((x) => x[7] + ":" + String(x[4]).slice(0, 20))) + " · repetidas " + JSON.stringify(dup));
  } catch (e) { console.log("Revisión Valle: " + (e && e.message || e)); }
  const xln = extra && extra.xln; delete g.app.xln;

  const rvDe = extra && extra.rvDe; delete g.app.rvDe;
  if (rvDe) {   // v11 (Fer 15-dic): RepVentas de cada agencia para verlo como en Excel dentro del Ejecutivo
    g.app.rv = {}; var vsd = g.app.vsd = {}, vsl = g.app.vsl = [];
    const hoyMx = new Date(Date.now() - 6 * 36e5).toISOString().slice(0, 10), hace3 = new Date(Date.now() - 6 * 36e5 - 3 * 864e5).toISOString().slice(0, 10);
    for (const [k, s] of rvDe) {
      try {
        const r = await bajar(s); if (!r) continue;
        // v12 (Fer 15-dic): todo el archivo, con su forma (anchos, combinadas, colores, bordes), para verse igual que en Juntar archivos / Excel
        let x = await E.hojasDe(JSZip, r.u8, 4000, 40), tam = JSON.stringify(x).length;
        if (tam > 3500000) { x = await E.hojasDe(JSZip, r.u8, 1500, 30); tam = JSON.stringify(x).length; }
        const sh = x.sh, filas = Object.keys(sh).map((n) => sh[n].length).join("/");
        g.app.rv[k] = { n: r.nombre, sh, ex: x.ex };
        try {   // v12 (Fer 15-dic): motos vendidas por día según el RepVentas (columna Fecha), para ver quién vende sin «Tramitar venta»
          for (const n of Object.keys(sh)) { if (!/vta|venta/i.test(n)) continue; const R = sh[n]; let hi = -1; for (let i = 0; i < Math.min(15, R.length); i++) if ((R[i] || []).some((c) => c && /^fecha/i.test(String(c[0]).trim()))) { hi = i; break; } if (hi < 0) continue;
            const cF = R[hi].findIndex((c) => c && /^fecha/i.test(String(c[0]).trim())), cFo = R[hi].findIndex((c) => c && /^folio/i.test(String(c[0]).trim())), cT = R[hi].findIndex((c) => c && /^tipo/i.test(String(c[0]).trim())), cFa = R[hi].findIndex((c) => c && /^fact/i.test(String(c[0]).trim())), cCl = R[hi].findIndex((c) => c && /^cliente/i.test(String(c[0]).trim())), SUCRX = /^(NOVAMOTOS.*|(SUCURSAL )?(LERMA|TENANCINGO|SANTIAGO( TIANGUISTENCO)?|VALLE( DE BRAVO)?|ATLACOMULCO|ALMOLOYA( DE JUAREZ)?|AODES))$/, cA = R[hi].findIndex((c) => c && /^articulo/i.test(String(c[0]).trim()));
            for (let i = hi + 1; i < R.length; i++) { const r0 = R[i] || [], f = r0[cF] && r0[cF][0], t = String((r0[cT] && r0[cT][0]) || "").toUpperCase(), ar = String((r0[cA] && r0[cA][0]) || "");
              if (typeof f !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(f) || !t.startsWith("MOTO") || /TRASPASO/i.test(t + " " + ar) || SUCRX.test(String((cCl >= 0 && r0[cCl] && r0[cCl][0]) || "").trim().toUpperCase())) continue;   // v18 (Fer 17-dic): cliente = otra sucursal es traspaso, no venta
              const v = r0[13] && r0[13][0]; if (!(+v > 0)) continue;
              if (f <= hoyMx) ((vsd[f] = vsd[f] || {})[k] = (vsd[f][k] || 0) + 1);   // CRM 17-dic (Checklist #11): una fecha futura es un renglón mal fechado, no cuenta
              // v13 (Fer 15-dic): cada venta (folio y modelo) para cruzarla una por una contra «Tramitar venta»
              if (f > hoyMx) console.log("  fecha futura " + k + ": " + f + " folio " + String((cFo >= 0 && r0[cFo] && r0[cFo][0]) || "-").trim() + " " + ar.trim().slice(0, 25));
              if (f >= hace3 && f <= hoyMx) vsl.push({ d: f, s: k, fo: String((cFo >= 0 && r0[cFo] && r0[cFo][0]) || "").trim(), fa: String((cFa >= 0 && r0[cFa] && r0[cFa][0]) || "").trim(), mod: ar.trim().slice(0, 40) }); }
            break; }
        } catch (e) { console.log("  diag " + k + ": " + (e && e.message || e)); } console.log("RepVentas " + k + ": " + r.nombre + " · " + Object.keys(sh).length + " hojas (renglones " + filas + ") · " + Math.round(tam / 1024) + " KB");
      } catch (e) { console.log("RepVentas " + k + ": " + (e && e.message || e)); }
    }
  }
  try { const vs = g.app.vsd || {}, td = g.app.vivo && g.app.vivo.vtd, dias = Object.keys(vs).sort().slice(-6);
    const tr = g.app.vivo && g.app.vivo.vtr; console.log("Ventas del RepVentas (3 días): " + (g.app.vsl || []).length + " · trámites de venta del CRM: " + (Array.isArray(tr) ? tr.length : "aún no llegan"));
    if (Array.isArray(tr)) { const L = g.app.vsl || [], U = {}, ok = {}, F = (x) => String(x || "").replace(/[^0-9A-Z]/gi, "").toUpperCase().replace(/^[A-Z]+0*/, "");
      L.forEach((v, k) => { const vf = v.fa || v.fo; if (vf) { const i = tr.findIndex((t, j) => !U[j] && t.s === v.s && t.fo && F(t.fo) === F(vf)); if (i >= 0) { U[i] = 1; ok[k] = 1; } } });
      L.forEach((v, k) => { if (ok[k]) return; const i = tr.findIndex((t, j) => !U[j] && t.s === v.s && !t.fo && t.d === v.d); if (i >= 0) { U[i] = 1; ok[k] = 1; } });
      console.log("Sin Tramitar venta (folio → mismo día): " + L.filter((v, k) => !ok[k]).map((v) => v.d + " " + v.s).join(", ") + " · trámites por día: " + JSON.stringify(tr.reduce((o, t) => { (o[t.d] = o[t.d] || []).push(t.s + (t.fo ? "+f" : "")); return o; }, {}))); }
    console.log("Motos RepVentas vs SICAR: " + dias.map((d) => d + " rep " + JSON.stringify(vs[d]) + " tram " + JSON.stringify(td && !Array.isArray(td) ? td[d] || {} : "?")).join(" | ")); } catch (e) { console.log("Motos: " + (e && e.message || e)); }
  // v32 (29-dic): se compara cada cifra contra su fuente ANTES de publicar. Lo que no cuadra va a «Ejecutivo cifras» (cuadre) y al registro; con una falla grave no se pisa el Ejecutivo bueno.
  try { g.app.libro = await require(path.join(__dirname, "libro.js")).visto(maestro, String((g.app.avance && g.app.avance.fecha) || "").slice(0, 7)); } catch (e) { console.log("Libro a la vista: " + (e && e.message || e)); }   // la ficha del libro también se compara (29-dic: decía otra utilidad que el Ejecutivo)
  try { g.app.cuadre = comprobar(g.app); console.log("Cuadre antes de publicar: " + (g.app.cuadre.ok ? "todo cuadra (" + g.app.cuadre.n + " cifras)" : g.app.cuadre.fallas.map((x) => (x.grave ? "GRAVE " : "") + sinPesos(x.t)).join(" · "))); } catch (e) { g.app.cuadre = { ok: false, n: 0, fallas: [{ grave: 0, t: "no se pudo comprobar: " + (e && e.message || e) }] }; console.log("Cuadre: " + (e && e.message || e)); }
  delete g.app.libro;
  if (g.app.cuadre.fallas.some((x) => x.grave) && process.env.FORZAR !== "true") { try { await api("ejec_cifras", { data: cifrasDe(g.app) }); } catch (e) { /* sin cifras */ } return "no se publicó: " + g.app.cuadre.fallas.filter((x) => x.grave).map((x) => sinPesos(x.t)).join(" · "); }
  try { const r = await api("ejec_cifras", { data: cifrasDe(g.app) }); console.log("Cifras para Checklist (Drive privado): " + (r && r.ok ? "al día" : "no (" + ((r && r.err) || "sin respuesta") + ")")); } catch (e) { console.log("Cifras para Checklist: " + (e && e.message || e)); }
  const pw = process.env.EJECUTIVO_CLAVE;
  if (!pw) return "sin contraseña del Ejecutivo (secreto EJECUTIVO_CLAVE)";
  let act = null;
  try { const p0 = await api0("ejec_bajar", { i: 0 }); if (p0 && p0.ok && p0.n) { let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await api0("ejec_bajar", { i })).parte; act = new Uint8Array(Buffer.from(b, "base64")); } } catch (e) { act = null; }
  if (!act) act = new Uint8Array(fs.readFileSync(path.join(__dirname, "..", "conciliacion", "data.enc")));
  const salt = act.slice(0, 16), key = await E.llave(pw, salt);
  try { await E.descifrar(key, act); } catch (e) { return "la contraseña del Ejecutivo no coincide"; }
  // v7: el maestro para descargar va aparte (pesa ~14 MB), cifrado con la misma llave: salt|iv|AES-GCM(xlsx sin hoja de precios)
  if (xln) {
    try {
      const xu8 = await maestroSinPrecios(maestro), iv = crypto.getRandomValues(new Uint8Array(12));
      const ct = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, xu8)), out = new Uint8Array(28 + ct.length);
      out.set(salt, 0); out.set(iv, 16); out.set(ct, 28);
      const r = await subir("ejecxl", xln, out, "ejecxl");
      if (r && r.ok !== false) { g.app.xl = { n: xln }; console.log("Maestro para descargar: " + xln + " (" + Math.round(out.length / 1024) + " KB)");
        try { const q = await api0("ejec_bajar", { f: "xl", i: 0 }); console.log("Maestro para descargar, el CRM lo sirve: " + (q && q.ok && q.n ? q.n + " partes" : "no (" + ((q && q.err) || "sin respuesta") + ")")); } catch (e) { console.log("Maestro para descargar, el CRM lo sirve: no (" + (e && e.message || e) + ")"); } }
      else console.log("Maestro para descargar: el CRM no lo guardó (" + ((r && r.err) || "sin respuesta") + ")");
    } catch (e) { console.log("Maestro para descargar: " + (e && e.message || e)); }
  }
  const plantilla = fs.readFileSync(path.join(__dirname, "..", "conciliacion", "plantilla.html"), "utf8");
  const html = E.armar(plantilla, g.app, g.sheets), enc = await E.cifrar(key, salt, html);
  await subir("ejecutivo", "ejecutivo.enc", enc, "ejecutivo");
  // 31-dic: el Ranking se guarda hasta que ya quedó el Ejecutivo, para que siempre digan lo mismo (antes iba hasta 3 min adelante)
  try { await api("rank_set", { data: E.ranking(g.app) }); console.log("Ranking: al día"); } catch (e) { console.log("Ranking: " + (e && e.message || e)); }
  // Fer 17-dic 00:54: cifras del Ejecutivo sin cifrar (solo números) para el chat Checklist, en el Drive privado de los RepVentas
  try {
    const c = await require(path.join(__dirname, "cifras.js")).cifras(html, g.app, E);
    // CRM 17-dic: va al mismo archivo que cifrasDe («Ejecutivo cifras (Checklist).json», op ejec_cifras), sumando calculado y pantalla
    const r = await api("ejec_cifras", { data: Object.assign(cifrasDe(g.app), { calculado: c.calculado, pantalla: c.pantalla }) });
    console.log("Cifras del Ejecutivo (con pantalla): " + (r && r.ok ? "guardadas" : "el CRM no las guardó (" + ((r && r.err) || "sin respuesta") + ")"));
  } catch (e) { console.log("Cifras del Ejecutivo: " + (e && e.message || e)); }
  return "al día";
}
// Solo conteos (sin nombres ni teléfonos): para revisar que lo en vivo tenga sentido.
function resumenVivo(v) {
  try {
    const dk = (d) => { if (/^\d{4}-\d{2}-\d{2}$/.test(String(d))) return String(d); const t = typeof d === "number" ? d : Date.parse(d); return isFinite(t) ? new Date(t).toLocaleDateString("en-CA", { timeZone: "America/Mexico_City" }) : "sin-fecha"; };
    const hist = (l) => { const m = {}; (l || []).forEach((x) => { const k = dk(x && x.d); m[k] = (m[k] || 0) + 1; }); return JSON.stringify(m); };
    const campos = (l) => Object.keys(Object.assign({}, ...(l || []).slice(0, 20)));
    console.log("Vivo llaves: " + Object.keys(v).join(","));
    ["quejas", "espl"].forEach((k) => { if (Array.isArray(v[k])) { const c = {}; v[k].forEach((x) => { const s = String(x.s == null ? "(vacío)" : x.s).slice(0, 30) || "(vacío)"; c[s] = (c[s] || 0) + 1; }); console.log("Vivo " + k + " sucursales: " + JSON.stringify(c)); } });
    ["aprob", "quejas"].forEach((k) => { if (Array.isArray(v[k])) console.log("Vivo " + k + ": " + v[k].length + " · campos " + campos(v[k]).join(",") + " · por día " + hist(v[k])); });
    if (Array.isArray(v.aprob)) { const f = {}; v.aprob.forEach((x) => { const k = (x && x.f) || "(vacío)"; f[k] = (f[k] || 0) + 1; }); console.log("Vivo aprob por f: " + JSON.stringify(f)); }
    if (v.leads) console.log("Vivo leads: " + JSON.stringify(v.leads));
    try { const c = {}; (Array.isArray(v.apc) ? v.apc : []).forEach((x) => { const d = String(x && x.d || "").slice(0, 10); if (d < "2026-12-14") return; const k = d + " " + ((x && x.m) || "(sin forma)"); c[k] = (c[k] || 0) + 1; }); console.log("Vivo apc por día y forma: " + JSON.stringify(c)); } catch (e) {}
    try { const c = {}; (Array.isArray(v.aprob) ? v.aprob : []).forEach((x) => { const d = String(x && x.d || "").slice(0, 10); if (d < "2026-12-14") return; const k = d + " " + ((x && x.f) || "(sin f)"); c[k] = (c[k] || 0) + 1; }); console.log("Vivo aprob por día y forma: " + JSON.stringify(c)); } catch (e) {}
    ["apc", "ldd", "vtd"].forEach((k) => { const x = v[k]; if (!x) return; if (Array.isArray(x)) console.log("Vivo " + k + " (lista " + x.length + ") por día " + hist(x)); else { const m = {}; Object.keys(x).sort().slice(-40).forEach((d) => { m[d] = Object.values(x[d] || {}).reduce((a, b) => a + (+b || 0), 0); }); console.log("Vivo " + k + " por día " + JSON.stringify(m)); } });
    try { const x = v.vtd || {}, m = {}; Object.keys(x).filter((d) => d >= "2026-11-28").sort().forEach((d) => { const n = (x[d] || {}).valle, o = (x[d] || {}).aodes; if (n || o) m[d] = (n || 0) + "/" + (o || 0); }); console.log("Revisión Valle/Off Road (SICAR motos por día): " + JSON.stringify(m) + " · llaves de un día " + JSON.stringify(Object.keys(x[Object.keys(x).sort().pop()] || {}))); } catch (e) { console.log("Revisión Valle SICAR: " + e.message); }
    if (Array.isArray(v.espl)) console.log("Vivo espl: " + v.espl.length + " · campos " + campos(v.espl).join(",") + " · por día " + hist(v.espl));
    else if (v.espl) console.log("Vivo espl (objeto): " + Object.keys(v.espl).join(","));
    if (Array.isArray(v.cat)) console.log("Vivo cat MH50: " + JSON.stringify(v.cat.filter((m) => /mh ?50/i.test(m && m.n)).map((m) => ({ n: m.n, c: m.c, t: m.t, i: String(m.i || "").slice(0, 60) }))));
    if (v.inv) Object.keys(v.inv).forEach((s) => { const l = (v.inv[s] || []).filter((r) => /mh ?50/i.test(JSON.stringify(r))); if (l.length) console.log("Vivo inv " + s + " MH50: " + JSON.stringify(l)); });
    if (v.pfo) console.log("Vivo pfo: " + Object.keys(v.pfo).length + " fotos corregidas");
    if (v.esp) console.log("Vivo esp: " + JSON.stringify(v.esp));
  } catch (e) { console.log("Resumen vivo: " + (e && e.message || e)); }
}
// v464: lo «en vivo» para el panel de Sergio sale de una sola op del CRM (ejec_vivo, con el mismo OIDC). Si aún no existe, el Ejecutivo sale sin eso y el panel dice «Se conecta pronto».
// Fer 31-dic: primero se pide, aparte, que el servidor lea las pláticas (tarda más de 4 min); si no alcanza, el Ejecutivo sale con lo último guardado, nunca vacío.
async function pideVivo(op, seg) {
  const r = await fetch(EX, { method: "POST", signal: AbortSignal.timeout(seg * 1000), headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify({ crm: 1, req: { op, oidc: await oidc() } }) });
  return JSON.parse(await r.text());
}
async function vivoCRM() {
  try { const c = await pideVivo("ejec_cli", 290); console.log("Lectura de pláticas: " + (c && c.ok ? (c.ya ? "ya estaba al día" : c.hizo ? "hecha" : "otra en curso") + (c.t ? ", de hace " + Math.round((Date.now() - c.t) / 6e4) + " min" : "") : (c && c.err) || "sin datos")); }
  catch (e) { console.log("Lectura de pláticas: no alcanzó (" + (e && e.message || e) + "); se usa lo último guardado"); }
  try {
    let j = null;
    for (let i = 0; i < 2 && !(j && j.ok && j.vivo); i++) { try { j = await pideVivo("ejec_vivo", 280); } catch (e) { console.log("Clientes en vivo, intento " + (i + 1) + ": " + (e && e.message || e)); } }
    if (j && j.ok && j.vivo && typeof j.vivo === "object") {
      if (!j.vivo.at) j.vivo.at = new Date().toISOString();
      if (!j.vivo.pfo) {   // v11: fotos corregidas de Info (doc torre/pfi), para que el inventario del Ejecutivo salga igual
        try { const q = await fetch(EX, { method: "POST", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify({ crm: 1, req: { op: "doc_get", path: "torre/pfi", oidc: await oidc() } }) });
          const d = JSON.parse(await q.text()); if (d && d.ok !== false && d.exists && d.data && typeof d.data === "object") j.vivo.pfo = d.data; else console.log("Fotos corregidas: no (" + ((d && d.err) || "sin datos") + ")"); } catch (e) { console.log("Fotos corregidas: no (" + (e && e.message || e) + ")"); }
      }
      try {   // v12 (Fer 15-dic): leads nuevos con el criterio de «Leer chats» (SNAP); lo del CRM manda, la copia en auto/lnd.json rellena días viejos
        const f = JSON.parse(fs.readFileSync(path.join(__dirname, "lnd.json"), "utf8")), m = {}; delete f._nota;
        Object.assign(m, f, j.vivo.lnd && typeof j.vivo.lnd === "object" ? j.vivo.lnd : {}); j.vivo.lnd = m;
        console.log("Leads Leer chats: " + Object.keys(m).sort().slice(-4).map((d) => d + "=" + Object.values(m[d]).reduce((a, b) => a + (+b || 0), 0)).join(" ") + (j.vivo.lnd === m && !f ? "" : ""));
      } catch (e) { console.log("Leads Leer chats: " + (e && e.message || e)); }
      try {   // v13 (Fer 15-dic): las quejas llevan el título y resumen que ya tiene el botón Quejas del CRM (hoja de quejas), por teléfono
        const q = await fetch(EX, { method: "POST", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify({ crm: 1, req: { op: "quejas_get", n: 300, oidc: await oidc() } }) });
        const d = JSON.parse(await q.text());
        if (d && d.ok && Array.isArray(d.rows)) {
          const H = (d.head || []).map((h) => String(h || "").trim()), ci = (re) => H.findIndex((h) => re.test(h));
          const cT = ci(/t[ií]tulo/i), cX = ci(/resumen|queja|motivo|mensaje|descrip|detalle|comentario/i), cC = ci(/cliente|nombre|tel/i), cS = ci(/sucursal|tienda|agencia/i), byTel = {};
          d.rows.forEach((r) => {
            const cel = cC >= 0 ? String(r[cC] || "") : r.map(String).join(" "), t = ((cel.match(/\d[\d\s\-]{8,}\d/) || [""])[0]).replace(/\D/g, "").slice(-10);
            if (t.length === 10) byTel[t] = { ti: cT >= 0 ? String(r[cT] || "").trim() : "", rs: cX >= 0 ? String(r[cX] || "").trim() : "", s: cS >= 0 ? String(r[cS] || "").trim() : "" };   // la última fila (más nueva) gana
          });
          let n = 0, ns = 0; (j.vivo.quejas || []).forEach((x) => { const k = String(x.t || "").replace(/\D/g, "").slice(-10), m = byTel[k]; if (m) { if (m.ti) { x.ti = m.ti; n++; } if (m.rs) x.rs = m.rs; if (!x.s && m.s) { x.s = m.s; ns++; } } });
          console.log("Quejas con título del CRM: " + n + " de " + (j.vivo.quejas || []).length + " (hoja: " + d.rows.length + " filas, título " + (cT >= 0 ? "sí" : "no") + ") · sucursal puesta: " + ns + " · siguen sin sucursal: " + (j.vivo.quejas || []).filter((x) => !x.s).length);
        } else console.log("Quejas del CRM: " + ((d && (d.err || d.error)) || "sin datos"));
      } catch (e) { console.log("Quejas del CRM: " + (e && e.message || e)); }
      try {   // v14 (Fer 15-dic): si una queja viene sin sucursal, tomarla del mismo teléfono en las otras listas del CRM (esperando, aprobados)
        const tel = (t) => String(t || "").replace(/\D/g, "").slice(-10), byT = {}, val = (x) => String(x && x.s || "").trim();
        ["espl", "apc", "aprob", "esp_l"].forEach((k) => (Array.isArray(j.vivo[k]) ? j.vivo[k] : []).forEach((x) => { const t = tel(x.t), sv = val(x); if (t && sv && !byT[t]) byT[t] = sv; }));
        let p = 0, q = 0; ["quejas", "espl"].forEach((k) => (Array.isArray(j.vivo[k]) ? j.vivo[k] : []).forEach((x) => { if (!val(x)) { q++; const sv = byT[tel(x.t)]; if (sv) { x.s = sv; p++; } } }));
        console.log("Sucursal por teléfono: puestas " + p + " de " + q + " sin sucursal");
      } catch (e) { console.log("Sucursal por teléfono: " + (e && e.message || e)); }
      if (Array.isArray(j.vivo.apc) && j.vivo.apc[0]) console.log("Vivo apc campos: " + Object.keys(j.vivo.apc[0]).join(","));
      resumenVivo(j.vivo); return j.vivo;
    }
    console.log("Clientes en vivo: " + ((j && j.err) || "sin datos"));
  } catch (e) { console.log("Clientes en vivo: " + (e && e.message || e)); }
  return null;
}
// v19 (Fer 17-dic, para el chat Checklist): los números que muestra el Ejecutivo, sin cifrar y sin datos de clientes.
// Van solo al Drive privado de Fer (op ejec_cifras del CRM); nunca al repo, a la página ni al log.
function cifrasDe(app) {
  const r2 = (x) => Math.round((+x || 0) * 100) / 100, M = app.last, v = app.vivo || {};
  const dk = (d) => { if (/^\d{4}-\d{2}-\d{2}$/.test(String(d))) return String(d); const t = typeof d === "number" ? d : Date.parse(d); return isFinite(t) ? new Date(t).toLocaleDateString("en-CA", { timeZone: "America/Mexico_City" }) : "sin-fecha"; };
  const porDia = (l) => { const o = {}; (Array.isArray(l) ? l : []).forEach((x) => { const d = dk(x && x.d), s = String((x && x.s) || "(sin sucursal)"); o[d] = o[d] || {}; o[d][s] = (o[d][s] || 0) + 1; }); return o; };
  const porSuc = (l) => { const o = {}; (Array.isArray(l) ? l : []).forEach((x) => { const s = String((x && x.s) || "(sin sucursal)"); o[s] = (o[s] || 0) + 1; }); return o; };
  const ult = (o, n) => { const r = {}; if (o && typeof o === "object" && !Array.isArray(o)) Object.keys(o).sort().slice(-n).forEach((k) => { r[k] = o[k]; }); return r; };
  const er = {}; Object.keys(app.pl || {}).forEach((k) => { const d = app.pl[k];
    er[k] = { nombre: d.name, mes_abierto: { unidades: d.u.r[M], ventas: r2(d.v.r[M]), costo: r2(d.c.r[M]), utilidad_bruta: r2(d.ub.r[M]), gastos: r2(d.g.r[M]), utilidad_despues_gastos: r2(d.ua.r[M]) },
      presupuesto_mes: { unidades: d.u.p[M], ventas: r2(d.v.p[M]), utilidad_bruta: r2(d.ub.p[M]) },
      por_mes: { unidades: d.u.r, ventas: d.v.r.map(r2), utilidad_bruta: d.ub.r.map(r2) } }; });
  let sinTram = null; const tr = v.vtr;
  if (Array.isArray(tr)) { const L = app.vsl || [], U = {}, ok = {}, F = (x) => String(x || "").replace(/[^0-9A-Z]/gi, "").toUpperCase().replace(/^[A-Z]+0*/, "");
    L.forEach((x, k) => { const vf = x.fa || x.fo; if (vf) { const i = tr.findIndex((t, j) => !U[j] && t.s === x.s && t.fo && F(t.fo) === F(vf)); if (i >= 0) { U[i] = 1; ok[k] = 1; } } });
    L.forEach((x, k) => { if (ok[k]) return; const i = tr.findIndex((t, j) => !U[j] && t.s === x.s && !t.fo && t.d === x.d); if (i >= 0) { U[i] = 1; ok[k] = 1; } });
    sinTram = L.filter((x, k) => !ok[k]).map((x) => ({ dia: x.d, sucursal: x.s, folio: x.fo, factura: x.fa || "", modelo: x.mod })); }
  const inv = {}; Object.keys(v.inv || {}).forEach((s) => { const l = v.inv[s] || []; inv[s] = { modelos: l.length, unidades: l.reduce((a, r) => a + (+(r && r[3]) || 0), 0) }; });
  const a = app.avance || {};
  return { generado: new Date().toISOString(), generado_mx: new Date().toLocaleString("es-MX", { timeZone: "America/Mexico_City" }), mes_abierto: M + 1,
    nota: "Números que usa el Ejecutivo (sin clientes). Utilidad y ventas por sucursal = estado de resultados del maestro con el mes abierto recalculado desde las hojas VTAS.",
    cuadre: app.cuadre || null, anio: app.anio || null, repventas: app.arch || null, gastos_banco: app.gas || null, motos_en_otro_mes: app.cqm || null, estado_resultados: er, ranking: E.ranking(app),
    avance: { fecha: a.fecha, habiles: a.habiles, transcurridos: a.trans, mes_total: a.mes_tot, acumulado_total: a.acu_tot },
    motos_repventas_por_dia: ult(app.vsd, 31), motos_sicar_por_dia_sin_traspasos: ult(v.vtd, 31),
    ventas_sin_tramitar_venta: sinTram, tramites_de_venta_por_dia: Array.isArray(tr) ? porDia(tr.map((t) => ({ d: t.d, s: t.s }))) : null,
    leads_nuevos_por_dia: ult(v.lnd, 31), leads_hoy_ayer: v.leads || null,
    aprobados_por_dia: porDia(Array.isArray(v.apc) ? v.apc : v.aprob), aprobados_por_dia_fuente: Array.isArray(v.apc) ? "apc (igual que el panel)" : "aprob", aprobados_por_dia_lista_aprob: porDia(v.aprob), aprobados_por_forma: (Array.isArray(v.aprob) ? v.aprob : []).reduce((o, x) => { const f = (x && x.f) || "(sin forma)"; o[f] = (o[f] || 0) + 1; return o; }, {}),
    quejas_abiertas_por_sucursal: porSuc(v.quejas), quejas_total: Array.isArray(v.quejas) ? v.quejas.length : null,
    esperando_respuesta_semana: v.esp || null, esperando_respuesta_lista_por_sucursal: porSuc(v.espl),
    inventario_sicar: inv };
}
const archDe = (fm, SUCS, fe, usaInc, info) => ({ at: new Date().toISOString(), maestro: fm, s: Object.fromEntries(SUCS.map((k) => [k, { f: fe(k) || "", inc: usaInc(k), fal: usaInc(k) ? Number(((info[k + "_inc"] || {}).extra || {}).faltan) || 1 : 0, que: usaInc(k) ? String(((info[k + "_inc"] || {}).extra || {}).que || "") : "" }])) });
async function api0(op, p) {   // ejec_bajar es público (va cifrado)
  const r = await fetch(EX, { method: "POST", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify({ crm: 1, req: Object.assign({ op }, p) }) });
  return JSON.parse(await r.text());
}
(async () => {
  const forzar = process.env.FORZAR === "true";
  if (process.env.SOLO_RANKING === "true") {   // solo vuelve a sacar el ranking del maestro que ya está en el CRM
    const m = await bajar("maestro"); if (!m) throw new Error("no se pudo bajar el maestro");
    const g = await E.generar(JSZip, m.u8); await api("rank_set", { data: E.ranking(g.app) });
    console.log("Ranking al día con " + m.nombre); return;
  }
  // v384: el Repventas «incompleto» (ventas del corte con algo vacío) también entra al maestro, como provisional, para que cuente en el ranking
  const PRUEBA = process.env.JUNTAR_PRUEBA === "true" || fs.existsSync(path.join(__dirname, "juntar.prueba"));   // prueba: junta y saca el ranking, pero no guarda nada
  const info = Object.assign({}, (await api("trep_info", { sucs: ["maestro"].concat(SUCS) })).info || {}, (await api("trep_info", { sucs: SUCS.map((k) => k + "_inc") })).info || {});
  const fm = info.maestro && info.maestro.fecha ? String(info.maestro.fecha) : "";
  const fDe = (k) => (info[k] && info[k].fecha ? String(info[k].fecha) : "");
  const usaInc = (k) => !!fDe(k + "_inc") && fDe(k + "_inc") > fDe(k);          // hay un incompleto más nuevo que el Repventas bueno
  const fe = (k) => (usaInc(k) ? fDe(k + "_inc") : fDe(k));
  const nuevos = SUCS.filter((k) => fe(k) && fe(k) > fm);
  if (!fm) throw new Error("no hay maestro en el CRM");
  const vivo = PRUEBA ? null : await vivoCRM();
  if (!nuevos.length && !forzar && !PRUEBA) {
    console.log("Sin Repventas nuevos desde el último maestro (" + fm + ").");
    if (!vivo) return;
    // v464: aunque no haya Repventas nuevos, el panel de Sergio se refresca con lo en vivo del CRM
    const m0 = await bajar("maestro"); if (!m0) throw new Error("no se pudo bajar el maestro");
    const ej0 = await ejecutivo(m0.u8, { vivo, arch: archDe(fm, SUCS, fe, usaInc, info), xln: m0.nombre, rvDe: SUCS.filter(fe).map((k) => [k, usaInc(k) ? k + "_inc" : k]) }); console.log("Ejecutivo (clientes en vivo): " + ej0);
    if (ej0 !== "al día") process.exitCode = 1;
    return;
  }
  console.log("Nuevos desde " + fm + ": " + (nuevos.join(", ") || "(forzado)"));
  const m = await bajar("maestro"); if (!m) throw new Error("no se pudo bajar el maestro");
  const arch = [];
  for (const k of SUCS) { if (!fe(k)) continue; const inc = usaInc(k), r = await bajar(inc ? k + "_inc" : k); if (r) arch.push({ buf: r.u8, nombre: r.nombre, inc }); if (inc) console.log(`  ${k}: entra el incompleto «${r ? r.nombre : "?"}»`); }
  const r = await M.juntar(JSZip, globalThis.XLSX, m.u8, arch, () => {});
  try { const q = await M.completarMaestro(JSZip, globalThis.XLSX, r.u8, arch); if (q.n) { const si = process.env.MAESTRO_LLENA === "1"; if (si) r.u8 = q.u8; console.log(`  maestro: ${q.n} celdas vacías ${si ? "llenadas" : "se llenarían (apagado)"}`); } } catch (e) { console.log("  maestro: no se completaron huecos (" + (e && e.message || e) + ")"); }   // v58
  for (const x of r.resumen) console.log("  " + (x.suc || x.archivo) + ": " + (x.error || `+${x.ventas} ventas, +${x.pagos} pagos` + (x.inc ? ` (provisional: ${x.prov} renglones)` : "") + (x.raros ? `, ${x.raros} con falta` : "")));
  // el maestro lleva el día del Repventas más atrasado (si Lerma va al 7 y los demás al 8, dice 7)
  const dias = SUCS.filter(fe).map(fe);   // el incompleto cuenta como subido ese día
  const nombre = M.nombreMaestro(M.diaMaestro(dias));
  console.log("Día de cada Repventas: " + SUCS.map((k) => k + " " + (fe(k) ? fe(k).slice(0, 10) + (usaInc(k) ? " (incompleto)" : "") : "—")).join(", "));
  if (PRUEBA) {
    const g0 = await E.generar(JSZip, r.u8, undefined, { vtd: vivo && vivo.vtd }), rk = E.ranking(g0.app);
    console.log("(prueba: no se guardó nada) Maestro se llamaría: " + nombre);
    console.log("Ranking de prueba: " + (rk && rk.rows ? rk.rows.map((x) => `${x.n} $${Math.round(x.rm)} u${x.ur}`).join(" · ") : "sin datos"));
    return;
  }
  const g = await subir("maestro", nombre, r.u8, "maestro");
  console.log("Maestro guardado: " + g.nombre + " " + g.fecha);
  const extra = { arch: archDe(g.fecha || nombre, SUCS, fe, usaInc, info), xln: g.nombre || nombre, rvDe: SUCS.filter(fe).map((k) => [k, usaInc(k) ? k + "_inc" : k]) }; if (vivo) extra.vivo = vivo;
  const ej = await ejecutivo(r.u8, extra); console.log("Ejecutivo: " + ej);
  if (ej !== "al día") process.exitCode = 1;   // GitHub avisa por correo cuando falla
})().catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
