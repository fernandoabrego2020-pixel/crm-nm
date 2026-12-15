/* Arreglo de una sola vez (Fer 15-dic): quita del maestro y del Repventas de Valle el renglón
 * MH 250 del 5-dic sin folio que no existe en SICAR. Antes guarda un respaldo cifrado (solo Claude lo abre).
 * Solo vacía los valores de ese renglón; no mueve renglones ni toca fórmulas compartidas.
 * En el log solo salen hojas, números de renglón y conteos (nada de clientes ni montos). */
"use strict";
process.env.TZ = "America/Mexico_City";
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const JSZip = require("jszip");
const EX = process.env.CRM_EX || "https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec";
const PARTE = 1500000, APLICAR = process.env.ARREGLO === "aplicar";
const FECHA = (Date.UTC(2026, 11, 5) - Date.UTC(1899, 11, 30)) / 864e5, MONTO = 60500;

let OIDC = "", OIDC_T = 0;
async function oidc() {
  if (OIDC && Date.now() - OIDC_T < 4 * 60e3) return OIDC;
  const u = process.env.ACTIONS_ID_TOKEN_REQUEST_URL, t = process.env.ACTIONS_ID_TOKEN_REQUEST_TOKEN;
  const r = await fetch(u + "&audience=crm-novamotos", { headers: { Authorization: "Bearer " + t } });
  OIDC = (await r.json()).value; OIDC_T = Date.now(); return OIDC;
}
async function api(op, p) {
  for (let intento = 1; ; intento++) {
    try {
      const r = await fetch(EX, { method: "POST", headers: { "Content-Type": "text/plain;charset=utf-8" }, body: JSON.stringify({ crm: 1, req: Object.assign({ op, oidc: await oidc() }, p) }) });
      const j = JSON.parse(await r.text()); if (j && j.err) throw new Error(op + ": " + j.err); return j;
    } catch (e) { if (intento >= 3) throw e; await new Promise((ok) => setTimeout(ok, 4000 * intento)); }
  }
}
async function bajar(suc) {
  const tam = 6000000, p0 = await api("trep_bajar", { suc, i: 0, tam }); if (!p0 || !p0.n) return null;
  let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await api("trep_bajar", { suc, i, tam })).parte;
  return { nombre: p0.nombre, u8: new Uint8Array(Buffer.from(b, "base64")) };
}
async function subir(suc, nombre, u8, tipo, extra) {
  const b64 = Buffer.from(u8).toString("base64"), id = "arr" + Date.now().toString(36), n = Math.ceil(b64.length / PARTE), fids = [];
  for (let i = 0; i < n; i++) fids.push((await api("trep_parte", { suc, id, i, n, parte: b64.slice(i * PARTE, (i + 1) * PARTE) })).fid);
  const p = { suc, id, n, nombre, tipo, fids }; if (extra) p.extra = extra;
  return api("trep_guardar", p);
}
function respaldo(nombre, u8) {   // AES-GCM con llave al azar, la llave envuelta con la llave pública de Claude
  const k = crypto.randomBytes(32), iv = crypto.randomBytes(12), c = crypto.createCipheriv("aes-256-gcm", k, iv);
  const enc = Buffer.concat([c.update(Buffer.from(u8)), c.final(), c.getAuthTag()]);
  const pub = fs.readFileSync(path.join(__dirname, "respaldo.pub.pem"));
  const ek = crypto.publicEncrypt({ key: pub, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: "sha256" }, k);
  fs.mkdirSync("respaldo", { recursive: true });
  fs.writeFileSync(path.join("respaldo", nombre + ".enc"), Buffer.concat([Buffer.from([ek.length >> 8, ek.length & 255]), ek, iv, enc]));
}
const dec = (s) => s.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, "&");
const norm = (s) => String(s ?? "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/\s+/g, " ").trim();
const at = (s, n) => { const m = new RegExp("\\b" + n + '="([^"]*)"').exec(s); return m ? m[1] : null; };
function compartidos(xml) { return (xml.match(/<si>[\s\S]*?<\/si>/g) || []).map((si) => dec((si.match(/<t(?:\s[^>]*)?>[^<]*<\/t>/g) || []).map((t) => t.replace(/<[^>]+>/g, "")).join(""))); }
function celdas(fila) { const r = [], re = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g; let m; while ((m = re.exec(fila))) r.push({ todo: m[0], a: m[1], in: m[2] || "" }); return r; }
function valor(c, ss) {
  const t = at(c.a, "t"), v = /<v>([^<]*)<\/v>/.exec(c.in);
  if (t === "s" && v) return ss[Number(v[1])];
  if (t === "inlineStr") return dec((c.in.match(/<t(?:\s[^>]*)?>[^<]*<\/t>/g) || []).map((x) => x.replace(/<[^>]+>/g, "")).join(""));
  if (t === "str" || t === "e") return v ? dec(v[1]) : null;
  return v ? Number(v[1]) : null;
}
const col = (a) => /\br="([A-Z]+)\d+"/.exec(a)[1];
// busca en una hoja el renglón: fecha 5-dic-2026, folio vacío, MH 250, un monto de 60,500; regresa el xml nuevo o null
function arreglarHoja(xml, ss, etiqueta) {
  const filas = []; const re = /<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g; let m;
  while ((m = re.exec(xml))) filas.push({ i: m.index, x: m[0] });
  let enc = null;
  for (const f of filas.slice(0, 25)) {
    const cs = celdas(f.x), h = {}; for (const c of cs) h[col(c.a)] = norm(valor(c, ss));
    if (Object.values(h).includes("folio")) { enc = h; break; }
  }
  if (!enc) { console.log(etiqueta + ": sin encabezado"); return null; }
  const cF = Object.keys(enc).find((k) => enc[k] === "fecha"), cFo = Object.keys(enc).find((k) => enc[k] === "folio");
  const hits = [];
  for (const f of filas) {
    const cs = celdas(f.x), v = {}; for (const c of cs) v[col(c.a)] = valor(c, ss);
    const fe = v[cF]; if (!(typeof fe === "number" && Math.floor(fe) === FECHA)) continue;
    if (v[cFo] !== null && v[cFo] !== undefined && String(v[cFo]).trim() !== "") continue;
    const vals = Object.values(v);
    if (!vals.some((x) => typeof x === "string" && /mh\s*-?\s*250/i.test(x))) continue;
    if (!vals.some((x) => typeof x === "number" && Math.abs(x - MONTO) < 1)) continue;
    hits.push(f);
  }
  console.log(etiqueta + ": renglones que coinciden " + hits.length + (hits.length ? " (renglón " + hits.map((f) => at(f.x, "r")).join(",") + ")" : ""));
  if (hits.length !== 1) return null;
  const f = hits[0];
  const nueva = f.x.replace(/<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g, (todo, a, inn) => {
    inn = inn || "";
    const fm = /<f\b[^>]*?(?:\/>|>[\s\S]*?<\/f>)/.exec(inn);
    const a2 = a.replace(/\s+t="[^"]*"/, "");
    if (fm) return `<c${a2}>${fm[0]}</c>`;   // la fórmula se queda (sin valor guardado); Excel la recalcula
    return `<c${a2}/>`;
  });
  return xml.slice(0, f.i) + nueva + xml.slice(f.i + f.x.length);
}
async function arreglarLibro(u8, prueba, etiqueta) {
  const zip = await JSZip.loadAsync(u8);
  const wb = await zip.file("xl/workbook.xml").async("string"), rels = await zip.file("xl/_rels/workbook.xml.rels").async("string");
  const ss = zip.file("xl/sharedStrings.xml") ? compartidos(await zip.file("xl/sharedStrings.xml").async("string")) : [];
  const hojas = [...wb.matchAll(/<sheet\b[^>]*>/g)].map((m) => ({ n: dec(at(m[0], "name")), id: at(m[0], "r:id") })).filter((h) => prueba(h.n));
  let cambios = 0;
  for (const h of hojas) {
    const t = at(new RegExp(`<Relationship\\b[^>]*\\bId="${h.id}"[^>]*>`).exec(rels)[0], "Target"), p = t.startsWith("/") ? t.slice(1) : "xl/" + t.replace(/^\.\.\//, "");
    const xml = await zip.file(p).async("string"), nuevo = arreglarHoja(xml, ss, etiqueta + " · " + h.n);
    if (nuevo) { zip.file(p, nuevo); cambios++; }
  }
  if (!cambios) return null;
  if (zip.file("xl/calcChain.xml")) {
    zip.remove("xl/calcChain.xml");
    zip.file("xl/_rels/workbook.xml.rels", rels.replace(/<Relationship\b[^>]*calcChain[^>]*\/>/, ""));
    const ct = await zip.file("[Content_Types].xml").async("string"); zip.file("[Content_Types].xml", ct.replace(/<Override\b[^>]*calcChain[^>]*\/>/, ""));
  }
  return new Uint8Array(await zip.generateAsync({ type: "uint8array", compression: "DEFLATE" }));
}
if (require.main !== module) module.exports = { arreglarLibro };
else if (process.env.ARREGLO === "asis") (async () => {   // revisar si quedó la asistencia de hoy de Fer (solo nombres, horas y tipo)
  for (const p of [{ dias: 1 }, { dias: 1, k: "fer" }]) {
    let r; try { r = await api("asis_get", p); } catch (e) { console.log("asis_get " + JSON.stringify(p) + ": " + (e && e.message || e)); continue; }
    const brief = (o, d) => Array.isArray(o) ? "[" + o.length + "]" + (o[0] !== undefined && d < 2 ? " ej: " + brief(o[0], d + 1) : "") : o && typeof o === "object" ? "{" + Object.keys(o).slice(0, 25).map((k) => k + (d < 2 ? ":" + brief(o[k], d + 1) : "")).join(",") + "}" : typeof o;
    console.log("asis_get " + JSON.stringify(p) + " forma: " + brief(r, 0).slice(0, 1500));
    const all = JSON.stringify(r || {}); const re = /"(?:n|nom|nombre|u|user|usuario|quien)":"(fer[^"]*)"/gi; let m, c = 0;
    while ((m = re.exec(all)) && c < 10) { const seg = all.slice(Math.max(0, m.index - 150), m.index + 200).replace(/"img":"[^"]{0,99999}"/g, '"img":"…"'); console.log("  Fer: " + seg.replace(/\d{10}/g, "##########").replace(/"(la|lo)":-?[\d.]+/g, '"$1":#')); c++; }
    console.log("  coincidencias Fer: " + c);
  }
})().catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
else (async () => {
  console.log("Arreglo Valle 5-dic · modo " + (APLICAR ? "APLICAR" : "solo revisar"));
  const info = (await api("trep_info", { sucs: ["maestro", "valle", "valle_inc"] })).info || {};
  for (const [k, prueba, tipo] of [
    ["maestro", (n) => /^vbr\b/i.test(n.trim()) && /vta/i.test(n), "maestro"],
    ["valle", (n) => /vta|venta/i.test(n) && !/pago/i.test(n), "generado"],
    ["valle_inc", (n) => /vta|venta/i.test(n) && !/pago/i.test(n), "generado"]]) {
    if (!info[k]) { console.log(k + ": no hay archivo"); continue; }
    const r = await bajar(k); if (!r) { console.log(k + ": no se pudo bajar"); continue; }
    respaldo(k + "__" + r.nombre, r.u8);
    const out = await arreglarLibro(r.u8, prueba, k);
    if (!out) { console.log(k + ": sin cambio"); continue; }
    if (!APLICAR) { console.log(k + ": listo para cambiar (no se guardó)"); continue; }
    const g = await subir(k, r.nombre, out, info[k].tipo || tipo, info[k].extra);
    console.log(k + ": guardado " + (g && (g.nombre || g.ok) ? "ok" : JSON.stringify(g).slice(0, 80)));
  }
})().catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
