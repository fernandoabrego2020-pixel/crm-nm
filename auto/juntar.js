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
async function ejecutivo(maestro, extra) {
  const g = await E.generar(JSZip, maestro);
  if (extra) Object.assign(g.app, extra);   // v464: clientes en vivo (quejas, corte 7 pm, leads, aprobados, inventario) y fechas de los Repventas
  try { await api("rank_set", { data: E.ranking(g.app) }); console.log("Ranking: al día"); } catch (e) { console.log("Ranking: " + (e && e.message || e)); }
  const pw = process.env.EJECUTIVO_CLAVE;
  if (!pw) return "sin contraseña del Ejecutivo (secreto EJECUTIVO_CLAVE)";
  let act = null;
  try { const p0 = await api0("ejec_bajar", { i: 0 }); if (p0 && p0.ok && p0.n) { let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await api0("ejec_bajar", { i })).parte; act = new Uint8Array(Buffer.from(b, "base64")); } } catch (e) { act = null; }
  if (!act) act = new Uint8Array(fs.readFileSync(path.join(__dirname, "..", "conciliacion", "data.enc")));
  const salt = act.slice(0, 16), key = await E.llave(pw, salt);
  try { await E.descifrar(key, act); } catch (e) { return "la contraseña del Ejecutivo no coincide"; }
  const plantilla = fs.readFileSync(path.join(__dirname, "..", "conciliacion", "plantilla.html"), "utf8");
  const enc = await E.cifrar(key, salt, E.armar(plantilla, g.app, g.sheets));
  await subir("ejecutivo", "ejecutivo.enc", enc, "ejecutivo");
  return "al día";
}
// Solo conteos (sin nombres ni teléfonos): para revisar que lo en vivo tenga sentido.
function resumenVivo(v) {
  try {
    const dk = (d) => { const t = typeof d === "number" ? d : Date.parse(d); return isFinite(t) ? new Date(t).toLocaleDateString("en-CA", { timeZone: "America/Mexico_City" }) : "sin-fecha"; };
    const hist = (l) => { const m = {}; (l || []).forEach((x) => { const k = dk(x && x.d); m[k] = (m[k] || 0) + 1; }); return JSON.stringify(m); };
    const campos = (l) => Object.keys(Object.assign({}, ...(l || []).slice(0, 20)));
    console.log("Vivo llaves: " + Object.keys(v).join(","));
    ["aprob", "quejas"].forEach((k) => { if (Array.isArray(v[k])) console.log("Vivo " + k + ": " + v[k].length + " · campos " + campos(v[k]).join(",") + " · por día " + hist(v[k])); });
    if (Array.isArray(v.aprob)) { const f = {}; v.aprob.forEach((x) => { const k = (x && x.f) || "(vacío)"; f[k] = (f[k] || 0) + 1; }); console.log("Vivo aprob por f: " + JSON.stringify(f)); }
    if (v.leads) console.log("Vivo leads: " + JSON.stringify(v.leads));
  } catch (e) { console.log("Resumen vivo: " + (e && e.message || e)); }
}
// v464: lo «en vivo» para el panel de Sergio sale de una sola op del CRM (ejec_vivo, con el mismo OIDC). Si aún no existe, el Ejecutivo sale sin eso y el panel dice «Se conecta pronto».
async function vivoCRM() {
  try {
    const r = await fetch(EX, { method: "POST", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify({ crm: 1, req: { op: "ejec_vivo", oidc: await oidc() } }) });
    const j = JSON.parse(await r.text());
    if (j && j.ok && j.vivo && typeof j.vivo === "object") { if (!j.vivo.at) j.vivo.at = new Date().toISOString(); resumenVivo(j.vivo); return j.vivo; }
    console.log("Clientes en vivo: " + ((j && j.err) || "sin datos"));
  } catch (e) { console.log("Clientes en vivo: " + (e && e.message || e)); }
  return null;
}
const archDe = (fm, SUCS, fe, usaInc) => ({ at: new Date().toISOString(), maestro: fm, s: Object.fromEntries(SUCS.map((k) => [k, { f: fe(k) || "", inc: usaInc(k) }])) });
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
    const ej0 = await ejecutivo(m0.u8, { vivo, arch: archDe(fm, SUCS, fe, usaInc) }); console.log("Ejecutivo (clientes en vivo): " + ej0);
    if (ej0 !== "al día") process.exitCode = 1;
    return;
  }
  console.log("Nuevos desde " + fm + ": " + (nuevos.join(", ") || "(forzado)"));
  const m = await bajar("maestro"); if (!m) throw new Error("no se pudo bajar el maestro");
  const arch = [];
  for (const k of SUCS) { if (!fe(k)) continue; const inc = usaInc(k), r = await bajar(inc ? k + "_inc" : k); if (r) arch.push({ buf: r.u8, nombre: r.nombre, inc }); if (inc) console.log(`  ${k}: entra el incompleto «${r ? r.nombre : "?"}»`); }
  const r = await M.juntar(JSZip, globalThis.XLSX, m.u8, arch, () => {});
  for (const x of r.resumen) console.log("  " + (x.suc || x.archivo) + ": " + (x.error || `+${x.ventas} ventas, +${x.pagos} pagos` + (x.inc ? ` (provisional: ${x.prov} renglones)` : "") + (x.raros ? `, ${x.raros} con falta` : "")));
  // el maestro lleva el día del Repventas más atrasado (si Lerma va al 7 y los demás al 8, dice 7)
  const dias = SUCS.filter(fe).map(fe);   // el incompleto cuenta como subido ese día
  const nombre = M.nombreMaestro(M.diaMaestro(dias));
  console.log("Día de cada Repventas: " + SUCS.map((k) => k + " " + (fe(k) ? fe(k).slice(0, 10) + (usaInc(k) ? " (incompleto)" : "") : "—")).join(", "));
  if (PRUEBA) {
    const g0 = await E.generar(JSZip, r.u8), rk = E.ranking(g0.app);
    console.log("(prueba: no se guardó nada) Maestro se llamaría: " + nombre);
    console.log("Ranking de prueba: " + (rk && rk.rows ? rk.rows.map((x) => `${x.n} $${Math.round(x.rm)} u${x.ur}`).join(" · ") : "sin datos"));
    return;
  }
  const g = await subir("maestro", nombre, r.u8, "maestro");
  console.log("Maestro guardado: " + g.nombre + " " + g.fecha);
  const extra = { arch: archDe(g.fecha || nombre, SUCS, fe, usaInc) }; if (vivo) extra.vivo = vivo;
  const ej = await ejecutivo(r.u8, extra); console.log("Ejecutivo: " + ej);
  if (ej !== "al día") process.exitCode = 1;   // GitHub avisa por correo cuando falla
})().catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
