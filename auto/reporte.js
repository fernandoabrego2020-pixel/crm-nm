/* Reporte automático con los cortes de SICAR (GitHub Actions, sin abrir el CRM).
 * La compu de la sucursal sube a Drive («SICAR automatico/<suc>») los dos reportes de SICAR y al final un estado.json.
 * Aquí: si hay un corte nuevo, se baja el Repventas de la sucursal, se arma igual que en Tramitar reporte y:
 *  - si no le falta nada → se guarda como el Repventas normal (y se borra el incompleto, si había);
 *  - si le falta algo   → se guarda APARTE como «<suc>_inc» (nunca reemplaza al bueno) para que Fer lo complete con Generar.
 * Corre antes de juntar.js en el mismo workflow (el CRM solo confía en juntar.yml de main).
 * SICAR_PRUEBA=true usa los archivos «… prueba …» y no guarda nada (solo dice qué haría). */
"use strict";
process.env.TZ = "America/Mexico_City";   // fechas en hora de México aunque GitHub corra en UTC
const path = require("path");
globalThis.XLSX = require("xlsx");
const JSZip = require("jszip");
require(path.join(__dirname, "..", "trep.js"));
const M = globalThis.TREPM;
const EX = process.env.CRM_EX || "https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec";
const NOMBRES = { santiago: "Santiago", lerma: "Lerma", atlacomulco: "Atlacomulco", tenancingo: "Tenancingo", almoloya: "Almoloya", valle: "Valle de Bravo", aodes: "Aodes" };
const SUCS = String(process.env.SICAR_SUCS || "santiago").split(",").map((s) => s.trim()).filter((s) => NOMBRES[s]);
const PRUEBA = process.env.SICAR_PRUEBA === "true", SOLO = !!process.env.SOLO_SUC, FORZAR = process.env.FORZAR === "true" || SOLO;   // SOLO: la compu de una agencia acaba de contestar los cuadros de una venta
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
async function bajarRep(suc) {
  const tam = 6000000, p0 = await api("trep_bajar", { suc, i: 0, tam }); if (!p0 || !p0.n) return null;
  let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await api("trep_bajar", { suc, i, tam })).parte;
  return { nombre: p0.nombre, u8: new Uint8Array(Buffer.from(b, "base64")) };
}
async function bajarSicar(suc, fid) {
  if (!fid) return null;
  const p0 = await api("sicar_bajar", { suc, fid, i: 0 }); let b = p0.parte;
  for (let i = 1; i < p0.n; i++) b += (await api("sicar_bajar", { suc, fid, i })).parte;
  return new Uint8Array(Buffer.from(b, "base64"));
}
async function subir(suc, nombre, u8, extra) {
  const b64 = Buffer.from(u8).toString("base64"), id = "sic" + Date.now().toString(36), n = Math.ceil(b64.length / PARTE), fids = [];
  for (let i = 0; i < n; i++) fids.push((await api("trep_parte", { suc, id, i, n, parte: b64.slice(i * PARTE, (i + 1) * PARTE) })).fid);
  return api("trep_guardar", { suc, id, n, nombre, tipo: "generado", fids, extra });
}

// el Repventas lleva el día de la última revisión buena aunque no haya ventas nuevas (así el maestro sabe hasta qué día va cada sucursal).
// Solo con un corte de hoy, y nunca si hay un incompleto esperando (esas ventas todavía no están en el Repventas).
const deHoy = (c) => { const d = M.diaDe(c.corte); return !!d && d.getTime() === M.hoyMx().getTime(); };
async function alDia(suc, rep) {
  if (PRUEBA) return;
  const inf = (await api("trep_info", { sucs: [suc, suc + "_inc"] })).info || {};
  if (inf[suc + "_inc"]) return;
  const d = inf[suc] && M.diaDe(inf[suc].fecha); if (d && d.getTime() === M.hoyMx().getTime()) return;   // ya es de hoy
  const r = rep || await bajarRep(suc); if (!r) return;
  const hoyN = M.nombreRep(NOMBRES[suc]); await subir(suc, hoyN, r.u8); console.log(`${suc}: Repventas al día → ${hoyN}`);
}

// v34: precios de Info del CRM, para detectar la moto financiada a la que le falta la nota de crédito en SICAR (null = no se pudieron traer)
let PRECIOS;
async function precios() {
  if (PRECIOS !== undefined) return PRECIOS;
  try { const r = await api("nc_precios", {}); PRECIOS = r && r.m && r.m.length ? r.m : null; } catch (e) { PRECIOS = null; console.log(`sin precios del CRM (${e && e.message || e}): solo se detectan notas por vale`); }
  return PRECIOS;
}
// lista anterior de la sucursal (null = no se pudo leer: en ese caso el aviso no se toca)
// v42: vendedor y origen por serie, del mensaje de garantía
async function asigDe(suc) { try { const r = await api("gar_asig", { suc }); return r && r.ok ? r.l : []; } catch (e) { return []; } }
async function ncPrevias(suc) {
  try { const r = await api("nc_get", {}); return (r && r.ok && r.nc && r.nc[suc] && r.nc[suc].l) || (r && r.ok ? [] : null); } catch (e) { console.log(`${suc}: no se leyó el aviso de notas de crédito (${e && e.message || e})`); return null; }
}
// la lista de notas de crédito que faltan se rehace en cada corte (si ya la metieron en SICAR, sale sola de la lista)
async function avisarNc(suc, corte, r) {
  if (!r || !Array.isArray(r.ncf)) return;
  console.log(`${suc}: ${r.ncf.length ? "faltan " + r.ncf.length + " notas de crédito en SICAR (el detalle va al CRM, no al log público)" : "ninguna nota de crédito pendiente en SICAR"}`);
  if (PRUEBA) return;
  try { await api("nc_set", { suc, lista: r.ncf, corte }); } catch (e) { console.log(`${suc}: no se guardó el aviso de notas de crédito (${e && e.message || e})`); }
}

async function unaSucursal(suc) {
  const c = await api("sicar_auto", { suc, prueba: PRUEBA ? 1 : 0 });
  if (!c || c.nada) return console.log(`${suc}: sin cortes de SICAR`);
  if (c.salto) console.log(`${suc}: el corte ${c.salto.corte} vino con error (${c.salto.motivo || "sin motivo"}); se usa el ${c.corte}`);
  if (c.estado && c.estado.estado === "error") return console.log(`${suc}: el corte ${c.corte} vino con error (${c.estado.motivo || "sin motivo"})`);
  if (c.hecho && !FORZAR && !PRUEBA) { console.log(`${suc}: el corte ${c.corte} ya estaba armado`); if (deHoy(c)) await alDia(suc); return; }
  if (!c.ven) return console.log(`${suc}: el corte ${c.corte} no trae «Utilidades por ventas» todavía`);
  const rep = await bajarRep(suc); if (!rep) throw new Error(`${suc}: no hay Repventas en el CRM`);
  const asg = await asigDe(suc); let lleno = 0;   // v58
  try {
    const q = await M.completar(JSZip, globalThis.XLSX, rep.u8, asg);
    if (q.n) { rep.u8 = q.u8; lleno = q.n; console.log(`${suc}: ${q.n} celdas vacías llenadas en renglones ya escritos`); }
    if (!PRUEBA && process.env.RVP === "1") await api("rvp_set", { suc, l: q.pide.map((x) => ({ folio: x.folio, fact: x.fact, fecha: x.fecha.toISOString().slice(0, 10), art: x.art.slice(0, 40), falta: x.falta })) }).catch((e) => console.log(`${suc}: Pendientes aún no recibe huecos (${e && e.message || e})`));
  } catch (e) { console.log(`${suc}: no se completaron huecos (${e && e.message || e}); el reporte sigue igual que antes`); }
  const ven = await bajarSicar(suc, c.ven), ing = await bajarSicar(suc, c.ing);
  const r = await M.autoArmar(JSZip, globalThis.XLSX, rep.u8, ven, ing, NOMBRES[suc], await precios(), await ncPrevias(suc), asg);
  await avisarNc(suc, c.corte, r);
  if (r.ncAplicadas) console.log(`${suc}: ${r.ncAplicadas} ventas nuevas con la nota de crédito aplicada sola`);
  const marcar = async () => { if (!PRUEBA) await api("sicar_hecho", { suc, corte: c.corte }); };
  if (r.error) { console.log(`${suc}: no se armó (${r.error})`); await marcar(); process.exitCode = 1; return; }
  if (lleno && !r.completo && !PRUEBA) await subir(suc, rep.nombre, rep.u8);   // v58: si salió completo, el nuevo ya lleva lo llenado; el incompleto se sube después de este para que siga siendo el más nuevo
  if (r.nada) {
    console.log(`${suc}: corte ${c.corte} sin ventas nuevas después del folio ${r.maxFolio}`);
    if (!PRUEBA) { const inf = ((await api("trep_info", { sucs: [suc + "_inc"] })).info || {})[suc + "_inc"]; if (inf && inf.extra && inf.extra.ult && inf.extra.ult <= r.maxFolio) { await api("trep_borrar", { suc: suc + "_inc" }); console.log(`${suc}: se borró el incompleto (ya está en el Repventas)`); } }
    if (deHoy(c)) await alDia(suc, rep);
    return marcar();
  }
  const txt = r.faltan.map((x) => `${x.folio} ${x.cat.toLowerCase()}: ${x.f.join(", ")}`).join(" · ");
  if (r.completo) {
    console.log(`${suc}: completo (${r.movs} movimientos, folios ${r.primerFolio}-${r.ultFolio}) → ${r.nombre}`);
    if (!PRUEBA) { await subir(suc, r.nombre, r.u8, { ult: r.ultFolio }); await api("trep_borrar", { suc: suc + "_inc" }); }
  } else {
    const nombre = r.nombre.replace(/\.xlsx$/i, " INCOMPLETO.xlsx");
    console.log(`${suc}: incompleto (${r.faltan.length} de ${r.movs} con algo vacío; folios ${r.primerFolio}-${r.ultFolio}) → ${nombre}\n  ${txt}`);
    if (!PRUEBA) await subir(suc + "_inc", nombre, r.u8, { ven: c.ven, ing: c.ing, corte: c.corte, faltan: r.faltan.length, que: r.faltan.slice(0, 6).map((x) => `${x.folio} ${x.f.join("+")}`).join(", "), ult: r.ultFolio, de: r.primerFolio });
  }
  if (PRUEBA) console.log("(prueba: no se guardó nada)");
  return marcar();
}

(async () => {
  for (const s of SUCS) { try { await unaSucursal(s); } catch (e) { console.error(`${s}: ERROR ${e && e.message || e}`); process.exitCode = 1; } }
})();
