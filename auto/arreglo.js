/* Arreglo de una sola vez (Fer 17-dic: «infiérelo como lo harían los RepVentas anteriores, ve el histórico»).
 * Santiago, dos renglones que se capturaron distinto a como se ha hecho siempre:
 *  - folio 925 (moto con Galgo): lo financiado quedó como «NOTA DE CREDITO» y la venta salió casi en cero.
 *    Histórico: anticipo + «GALGO ID …» con lo financiado, y la venta es el total de SICAR menos los vales.
 *  - folio 923 (ticket de SICAR pagado 100% con vales a otra sucursal): quedó como MOTOS con costo.
 *    Histórico (12 de 12 casos): TIPO «TRASPASO», sin venta y con costo 0; en Pagos un renglón «TRASPASO» sin monto.
 * Se corrige en el maestro y en el Repventas de Santiago. Antes guarda un respaldo cifrado; además, cada guardado
 * es un archivo nuevo en Drive (el anterior se queda). No mueve renglones ni toca fórmulas compartidas.
 * En el log solo salen hojas, números de renglón y conteos (nada de clientes). */
"use strict";
process.env.TZ = "America/Mexico_City";
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const JSZip = require("jszip");
const EX = process.env.CRM_EX || "https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec";
const PARTE = 1500000, APLICAR = process.env.ARREGLO === "aplicar";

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
const cerca = (a, b) => typeof a === "number" && Math.abs(a - b) < 0.01;
const vacio = (x) => x === null || x === undefined || String(x).trim() === "";
const esc = (t) => String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const SUCURSAL = /^(novamotos.*|(sucursal )?(lerma|tenancingo|santiago( tianguistenco)?|valle( de bravo)?|atlacomulco|almoloya( de juarez)?|aodes))$/;
// cambia una celda que ya existe en el renglón: { n: número } | { t: texto } | { v: true } (vacía). Conserva el estilo.
function poner(fila, colL, que) {
  let hecho = 0;
  const out = fila.replace(/<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g, (todo, a) => {
    if (col(a) !== colL) return todo;
    hecho++;
    const a2 = a.replace(/\s+t="[^"]*"/, "").replace(/\s+$/, "");
    if (que.v) return `<c${a2}/>`;
    if (que.t !== undefined) return `<c${a2} t="inlineStr"><is><t xml:space="preserve">${esc(que.t)}</t></is></c>`;
    return `<c${a2}><v>${que.n}</v></c>`;
  });
  if (hecho !== 1) throw new Error("celda " + colL + " x" + hecho);
  return out;
}
// las fórmulas del renglón se quedan sin su valor guardado: Excel las vuelve a calcular
function sinGuardado(fila) {
  return fila.replace(/<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g, (todo, a, inn) => {
    const fm = /<f\b[^>]*?(?:\/>|>[\s\S]*?<\/f>)/.exec(inn || ""); if (!fm) return todo;
    return `<c${a.replace(/\s+t="[^"]*"/, "")}>${fm[0]}</c>`;
  });
}
// 18-dic: reparar lo que rompió la versión anterior de sinGuardado. Una celda vacía <c …/> se tragó a las que seguían hasta el
// siguiente </c>: quedó «<c r="R1035" …/><f>…</f></c>». Las tragadas eran vacías (si tuvieran valor, su </c> habría cortado antes)
// y la última traía esa fórmula. Se vuelven a poner con el estilo de la misma columna de un renglón vecino.
const numCol = (L) => [...L].reduce((n, ch) => n * 26 + ch.charCodeAt(0) - 64, 0);
const letCol = (n) => { let s = ""; while (n > 0) { const r = (n - 1) % 26; s = String.fromCharCode(65 + r) + s; n = Math.floor((n - 1) / 26); } return s; };
function repararHoja(xml, etiqueta) {
  const malas = /<c\b[^>]*\/><f\b/;
  if (!malas.test(xml)) { console.log(etiqueta + ": sin celdas rotas"); return null; }
  const filas = []; const re = /<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g; let m;
  while ((m = re.exec(xml))) filas.push({ i: m.index, x: m[0], r: +at(m[0], "r") });
  const estilo = (k, L) => { for (const d of [1, -1, 2, -2, 3, -3]) { const f = filas[k + d]; if (!f) continue; const c = new RegExp(`<c r="${L}${f.r}"([^>]*?)(?:\/>|>)`).exec(f.x); if (c) { const s = at(c[1], "s"); return s ? ` s="${s}"` : ""; } } return ""; };
  const cambios = []; let total = 0;
  filas.forEach((f, k) => {
    if (!malas.test(f.x)) return;
    const n = f.x.replace(/(<c r="([A-Z]+)(\d+)"[^>]*\/>)(<f\b[^>]*?(?:\/>|>[^<]*<\/f>))<\/c>(?=(<c r="([A-Z]+)\d+")|<\/row>)/g, (todo, c0, L0, R, fm, sig, Lsig) => {
      const desde = numCol(L0) + 1, hasta = Lsig ? numCol(Lsig) - 1 : desde;
      if (hasta < desde) throw new Error(`${etiqueta}: renglón ${R} sin hueco después de ${L0}`);
      let out = c0;
      for (let c = desde; c < hasta; c++) out += `<c r="${letCol(c)}${R}"${estilo(k, letCol(c))}/>`;
      out += `<c r="${letCol(hasta)}${R}"${estilo(k, letCol(hasta))}>${fm}</c>`; total++;
      console.log(`${etiqueta}: renglón ${R}: se reponen ${letCol(desde)}${hasta > desde ? "–" + letCol(hasta) : ""} (la fórmula va en ${letCol(hasta)})`);
      return out;
    });
    if (malas.test(n)) throw new Error(`${etiqueta}: renglón ${f.r} sigue roto`);
    cambios.push([f, n]);
  });
  let out = xml;
  for (const [f, x] of cambios.sort((p, q) => q[0].i - p[0].i)) out = out.slice(0, f.i) + x + out.slice(f.i + f.x.length);
  try { const D = new (new (require("jsdom").JSDOM)("")).window.DOMParser(); if (out.length < 8e6 && D.parseFromString(out, "application/xml").getElementsByTagName("parsererror").length) throw new Error(etiqueta + ": sigue mal formado, no se guarda"); }
  catch (e) { if (/no se guarda/.test(e.message)) throw e; console.log(etiqueta + ": no se pudo revisar con jsdom"); }
  console.log(`${etiqueta}: ${total} celdas reparadas en ${cambios.length} renglones`);
  return out;
}
function vaciar(fila) {
  return fila.replace(/<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g, (todo, a, inn) => {
    const fm = /<f\b[^>]*?(?:\/>|>[\s\S]*?<\/f>)/.exec(inn || ""), a2 = a.replace(/\s+t="[^"]*"/, "").replace(/\s+$/, "");
    return fm ? `<c${a2}>${fm[0]}</c>` : `<c${a2}/>`;
  });
}
// regresa el xml nuevo de la hoja, o null si no hay nada que cambiar (o algo no coincide: entonces no se toca)
function arreglarHoja(xml, ss, etiqueta) {
  const filas = []; const re = /<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g; let m;
  while ((m = re.exec(xml))) filas.push({ i: m.index, x: m[0] });
  let enc = null;
  for (const f of filas.slice(0, 25)) {
    const cs = celdas(f.x), h = {}; for (const c of cs) h[col(c.a)] = norm(valor(c, ss));
    const vs = Object.values(h);
    if (vs.includes("folio") || (vs.includes("cobrado") && vs.includes("tipo pago"))) { enc = h; break; }
  }
  if (!enc) return null;
  const orden = (a, b) => a.length - b.length || (a < b ? -1 : 1), cols = Object.keys(enc).sort(orden), de = (n) => cols.find((k) => enc[k] === n);
  const leer = (f) => { const v = {}; for (const c of celdas(f.x)) v[col(c.a)] = valor(c, ss); return v; };
  const uno = (que, prueba) => { const h = filas.filter((f) => prueba(leer(f))); console.log(`${etiqueta}: ${que}: ${h.length}${h.length ? " (renglón " + h.map((f) => at(f.x, "r")).join(",") + ")" : ""}`); return h.length === 1 ? h[0] : null; };
  const cambios = [];   // [fila, xml nuevo]
  if (Object.values(enc).includes("folio")) {
    const F = de("folio"), T = de("tipo"), J = de("cliente"), iva = cols.filter((k) => enc[k] === "con iva"), N = iva[0], Q = iva[1];
    if (!F || !T || !N || !Q) { console.log(etiqueta + ": le faltan columnas"); return null; }
    const a = uno("venta 925 por corregir", (v) => Number(v[F]) === 925 && /^moto/.test(norm(v[T])) && cerca(v[N], 5981));
    if (a) cambios.push([a, sinGuardado(poner(a.x, N, { n: 39900 }))]);
    const b = uno("traspaso 923 capturado como moto", (v) => Number(v[F]) === 923 && /^moto/.test(norm(v[T])) && (vacio(v[N]) || v[N] === 0) && cerca(v[Q], 22827.87) && (!J || SUCURSAL.test(norm(v[J]))));
    if (b) cambios.push([b, sinGuardado(poner(poner(b.x, T, { t: "TRASPASO" }), Q, { n: 0 }))]);
  } else {
    const D = de("cobrado"), E = de("tipo pago"), C = de("concepto"), H = de("operacion de venta"), L = de("valor de venta"), O = de("fact");
    if (!D || !E || !C || !H || !L || !O) { console.log(etiqueta + ": le faltan columnas"); return null; }
    const nc = uno("pago 925 «nota de crédito»", (v) => Number(v[H]) === 925 && norm(v[E]) === "nota de credito" && cerca(v[D], 33919) && cerca(v[L], 39900));
    const ga = uno("pago 925 Galgo en cero", (v) => Number(v[H]) === 925 && /^galgo id \d+$/.test(norm(v[E])) && (v[D] === 0 || vacio(v[D])) && cerca(v[L], 39900));
    if (nc && ga) { cambios.push([nc, poner(poner(nc.x, D, { n: 33915 }), E, { t: String(leer(ga)[E]).trim() })]); cambios.push([ga, vaciar(ga.x)]); }
    const t1 = uno("pago 923 en cero", (v) => Number(v[H]) === 923 && (v[D] === 0 || vacio(v[D])) && cerca(v[L], 22827.87) && norm(v[E]) !== "traspaso");
    const t2 = uno("pago 923 «nota de crédito»", (v) => Number(v[H]) === 923 && norm(v[E]) === "nota de credito" && cerca(v[D], 22827.87) && cerca(v[L], 22827.87));
    if (t1 && t2) {
      let x = t1.x; for (const [c, q] of [[D, { v: true }], [E, { t: "TRASPASO" }], [C, { t: "TRASPASO" }], [L, { v: true }], [O, { t: "TRASPASO" }]]) x = poner(x, c, q);
      cambios.push([t1, x]); cambios.push([t2, vaciar(t2.x)]);
    }
  }
  if (!cambios.length) return null;
  let out = xml;
  for (const [f, x] of cambios.sort((p, q) => q[0].i - p[0].i)) out = out.slice(0, f.i) + x + out.slice(f.i + f.x.length);   // de abajo hacia arriba: no se mueven las posiciones
  console.log(`${etiqueta}: ${cambios.length} renglones por cambiar`);
  return out;
}
async function arreglarLibro(u8, prueba, etiqueta, fn) {
  const zip = await JSZip.loadAsync(u8);
  const wb = await zip.file("xl/workbook.xml").async("string"), rels = await zip.file("xl/_rels/workbook.xml.rels").async("string");
  const ss = zip.file("xl/sharedStrings.xml") ? compartidos(await zip.file("xl/sharedStrings.xml").async("string")) : [];
  const hojas = [...wb.matchAll(/<sheet\b[^>]*>/g)].map((m) => ({ n: dec(at(m[0], "name")), id: at(m[0], "r:id") })).filter((h) => prueba(h.n));
  let cambios = 0;
  for (const h of hojas) {
    const t = at(new RegExp(`<Relationship\\b[^>]*\\bId="${h.id}"[^>]*>`).exec(rels)[0], "Target"), p = t.startsWith("/") ? t.slice(1) : "xl/" + t.replace(/^\.\.\//, "");
    const xml = await zip.file(p).async("string"), nuevo = fn ? fn(xml, etiqueta + " · " + h.n, ss) : arreglarHoja(xml, ss, etiqueta + " · " + h.n);
    if (nuevo) { zip.file(p, nuevo); cambios++; }
  }
  if (!cambios) return null;
  if (zip.file("xl/calcChain.xml")) {
    zip.remove("xl/calcChain.xml");
    zip.file("xl/_rels/workbook.xml.rels", rels.replace(/<Relationship\b[^>]*calcChain[^>]*\/>/, ""));
    const ct = await zip.file("[Content_Types].xml").async("string"); zip.file("[Content_Types].xml", ct.replace(/<Override\b[^>]*calcChain[^>]*\/>/, ""));
  }
  if (!/<calcPr\b[^>]*fullCalcOnLoad/.test(wb)) zip.file("xl/workbook.xml", /<calcPr\b/.test(wb) ? wb.replace(/<calcPr\b/, '<calcPr fullCalcOnLoad="1"') : wb.replace("</workbook>", '<calcPr fullCalcOnLoad="1"/></workbook>'));
  return new Uint8Array(await zip.generateAsync({ type: "uint8array", compression: "DEFLATE" }));
}
const H7 = { arreglarLibro, celdas, valor, col, poner, sinGuardado, norm, at, bajar, subir, respaldo, api };
if (require.main !== module) module.exports = H7;
else if (/^c7_/.test(process.env.ARREGLO || "")) require("./arreglo7.js")(H7, process.env.ARREGLO).catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
else if (/^fechas2?_/.test(process.env.ARREGLO || "")) require("./arreglo_fechas.js")(H7, process.env.ARREGLO).catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
else if (process.env.ARREGLO === "diag") (async () => {   // solo lectura: forma de las hojas de Santiago en el maestro. Al log solo van conteos y forma (ni montos, ni textos, ni clientes)
  const r = await bajar("maestro"); if (!r) { console.log("maestro: no se pudo bajar"); return; }
  const zip = await JSZip.loadAsync(r.u8);
  const wb = await zip.file("xl/workbook.xml").async("string"), rels = await zip.file("xl/_rels/workbook.xml.rels").async("string");
  console.log("calcPr: " + ((/<calcPr\b[^>]*>/.exec(wb) || ["(no hay)"])[0]) + " · calcChain: " + (zip.file("xl/calcChain.xml") ? "sí" : "no"));
  let DOMP = null; try { DOMP = new (new (require("jsdom").JSDOM)("")).window.DOMParser(); } catch (e) { console.log("sin jsdom: no se revisa que el XML esté bien formado"); }
  for (const nom of ["SAN VTAS", "SAN Pagos", "TEN VTAS", "Alm VTAS"]) {
    const m = [...wb.matchAll(/<sheet\b[^>]*>/g)].find((x) => dec(at(x[0], "name")).trim() === nom); if (!m) { console.log(nom + ": no está"); continue; }
    const t = at(new RegExp(`<Relationship\\b[^>]*\\bId="${at(m[0], "r:id")}"[^>]*>`).exec(rels)[0], "Target"), p = t.startsWith("/") ? t.slice(1) : "xl/" + t.replace(/^\.\.\//, "");
    const xml = await zip.file(p).async("string");
    const filas = xml.match(/<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g) || [];
    const af = (/<autoFilter\b[\s\S]*?(?:<\/autoFilter>|\/>)/.exec(xml) || [""])[0];
    let bien = "sin revisar";
    if (DOMP && xml.length < 8e6) { const d = DOMP.parseFromString(xml, "application/xml"), e = d.getElementsByTagName("parsererror")[0]; bien = e ? "MAL FORMADO" : "bien formado"; }
    const oculta = (f) => /^<row\b[^>]*\bhidden="1"/.test(f), nums = filas.map((f) => +at(f, "r")), rep = nums.filter((n, i) => i && n <= nums[i - 1]).length;
    console.log(`${nom}: XML ${bien} · renglones ${filas.length} (ocultos ${filas.filter(oculta).length}, fuera de orden o repetidos ${rep}) · ${(/<sheetPr\b[^>]*>/.exec(xml) || [""])[0]} · ${(/<dimension\b[^>]*>/.exec(xml) || [""])[0]}`);
    console.log(`${nom}: filtro ${af.replace(/xr:uid="[^"]*"/, "").slice(0, 240)}`);
    if (!/VTAS/.test(nom)) continue;
    const mesDe = (f) => { const c = celdas(f).find((x) => col(x.a) === "C"), v = c && !at(c.a, "t") ? /<v>([^<]*)<\/v>/.exec(c.in) : null, n = v ? +v[1] : NaN; return n > 30000 ? new Date(Date.UTC(1899, 11, 30) + Math.round(n) * 864e5).toISOString().slice(0, 7) : "otro"; };
    const mv = {}, mo = {}; for (const f of filas) { if (+at(f, "r") < 7 || !/<c r="F\d+"[^>]*>[\s\S]*?<v>/.test(f)) continue; const k = mesDe(f); if (oculta(f)) mo[k] = (mo[k] || 0) + 1; else mv[k] = (mv[k] || 0) + 1; }
    const ult = (o) => Object.keys(o).sort().slice(-3).map((k) => k + ":" + o[k]).join(" ");
    console.log(`${nom}: renglones con folio a la vista por mes [${ult(mv)}] · ocultos por mes [${ult(mo)}] · fórmula del total: ${(((/<c r="N4"[^>]*>[\s\S]*?<\/c>/.exec(xml) || [""])[0]).match(/<f\b[^>]*>[^<]*<\/f>/) || ["(sin fórmula)"])[0]} · con valor guardado: ${/<c r="N4"[^>]*>[\s\S]*?<v>/.test((/<c r="N4"[^>]*>[\s\S]*?<\/c>/.exec(xml) || [""])[0]) ? "sí" : "no"}`);
    if (nom !== "SAN VTAS") continue;
    for (const f of filas) { const cs = celdas(f), c = cs.find((x) => col(x.a) === "F"), v = c ? /<v>([^<]*)<\/v>/.exec(c.in) : null, fo = v && !at(c.a, "t") ? +v[1] : NaN; if (!(fo >= 922 && fo <= 926) || !(+at(f, "r") > 900)) continue;
      console.log(`  renglón ${at(f, "r")} folio ${fo}: ${/<row\b[^>]*>/.exec(f)[0]} ` + cs.map((x) => col(x.a) + (at(x.a, "t") ? ":" + at(x.a, "t") : "") + (/<f\b/.test(x.in) ? "f" : "") + (/<v>/.test(x.in) ? "v" : "") + (x.in ? "" : "-")).join(" ")); }
  }
})().catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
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
  /* 26-dic (Fer: «puedes corregir renglones pero no agregar»): facturas y tipo mal capturados A MANO (los 8 ya venían así en los Excel subidos el 7, 9 y 14-dic;
   * ninguno lo puso el robot). Solo se cambia la celda mala y solo si folio, código de la moto y valor viejo coinciden. No se tocan fechas (se respeta el mes en
   * que lo registraron: ALM-258 y SAN-527 se quedan donde están), importes, ni se agregan renglones. */
  console.log("Corrección 26-dic: facturas y tipo capturados a mano · modo " + (APLICAR ? "APLICAR" : "solo revisar"));
  const V = "v", P = "p";   // hoja de ventas / hoja de pagos
  const REGLAS = {
    lerma: [[V, 985, /^2523pathcross300/, "fact", ["ler-465", "ler-"], "LER-466"], [V, 986, /^4171mh125/, "fact", "ler-466", "LER-465"]],
    valle: [[V, 458, /^0585mh250/, "fact", "", "VALL-285"], [V, 459, /^1827kb300/, "fact", "", "VALL-286"], [P, 458, /^0585mh250/, "fact", "", "VALL-285", 3],
      [P, 456, /^1827kb300/, "fact", "", "VALL-286"], [P, 456, /^1827kb300/, "operacion de venta", 456, 459],
      // folio 465: casco cobrado en efectivo en SICAR ($1,448) y en el Excel de la agencia del 24-dic; en el reporte lo capturaron como regalo
      [V, 465, /^7502317473476/, "tipo", "regalo", "ACCESORIO"], [P, 465, /^7502317473476/, "cobrado", 0, 1448], [P, 465, /^7502317473476/, "tipo pago", "regalo", "EFECTIVO"], [P, 465, /^7502317473476/, "operacion", "regalo", "CONTADO"], [P, 465, /^7502317473476/, "valor de venta", 0, 1448]],
    santiago: [[V, 895, /^3879raven300/, "fact", "san-525", "SAN-527"], [V, 920, /^2395zs250r/, "fact", "san-940", "SAN-540"], [V, 920, /^2395zs250r/, "codigo", "2395zs250rnegro/verde", "1650ZS250RNEGRO/VERDE"], [P, 920, /^2395zs250r/, "serie", "2395zs250rnegro/verde", "1650ZS250RNEGRO/VERDE"]],
    tenancingo: [[V, 1225, /^6365jin150/, "tipo", "pendiente", "MOTOS"], [V, null, /^/, "folio", "", 1220, 1, (v, de, et) => /^maestro/.test(et) && Number(v[de("fecha")]) === 46361 && /^moto/.test(norm(v[de("tipo")])) && cerca(v[de("con iva")], 32000) && /^kb ?250 blanco/.test(norm(v[de("articulo")]))]],   // el maestro traía TEN-717 sin folio: el Ejecutivo la dejaba fuera
  };
  // Pagos duplicados (Fer 26-dic: «si hay algo duplicado corrígelo, pero que sea una corrección real»). El renglón no se borra: queda en 0, como CANCELADO y con la nota de cuál es el bueno.
  // Todos comprobados: ese ticket ya no existe en SICAR y el mismo dinero está en el ticket que lo sustituyó.
  const doble = (folio, cod, montos, tipos, nota, ademas) => montos.flatMap(([m, veces]) => {
    const bueno = Number(/T-(\d+)/.exec(nota)[1]);
    // candado: el cobro bueno tiene que estar en la misma hoja, con el mismo monto y las mismas veces; si no, no se toca
    const de1 = (v, de, et, todas) => Math.abs(Number(v[de("cobrado")]) - m) < .01 && (!ademas || ademas(v, de)) && ((B) => B.filter((x) => Math.abs(x - m) < .01).length >= (veces || 1) || Math.abs(B.reduce((x, y) => x + y, 0) - m) < .01)(todas.filter((w) => Number(w[de("operacion de venta")]) === bueno).map((w) => Number(w[de("cobrado")]) || 0));   // o el bueno está en partes que suman lo mismo (LER 967: 4,500 + 40,500)
    return [[P, folio, cod, "tipo pago", tipos, "CANCELADO", veces || 1, de1], [P, folio, cod, "concepto", null, nota, veces || 1, de1], [P, folio, cod, "cobrado", m, 0, veces || 1, de1]];
  });
  const mas = { lerma: doble(966, /^0747krathos/, [[45000]], ["otro"], "DUPLICADO, ES EL T-967"),
    atlacomulco: [...doble(654, /^laegazcn7/, [[31500], [900], [9600]], ["cancelado"], "DUPLICADO, ES EL T-666"), ...doble(656, /^laegazcn7/, [[31500], [900], [9600]], ["cancelado"], "DUPLICADO, ES EL T-667")],
    aodes: doble(76, /^0543pathcross/, [[40000], [49900], [50000], [20000, 3]], ["transferencia", "mercado pago"], "DUPLICADO, ES EL T-78"),
    almoloya: [...doble(405, /^symss4107t1001114/, [[17950], [31950]], ["efectivo", "galgo"], "DUPLICADO, ES EL T-406"), ...doble(390, /^symss4108t1000408/, [[49900]], ["atrato"], "DUPLICADO, ES EL T-391")],
    valle: doble(null, /^/, [[60500]], ["mercado pago"], "DUPLICADO, ES EL T-461", (v, de) => Number(v[de("fecha pago")]) === 46361 && /^mh 250 rojo/.test(norm(v[de("unidad vendida")]))) };
  for (const k in mas) (REGLAS[k] = REGLAS[k] || []).push(...mas[k]);
  // Segunda vuelta 26-dic (Fer: «Sergio es la versión correcta, nos tenemos que adecuar a él»). Los importes no van aquí: se leen de «VentasDatos» del CRM
  const VD = (await api("gar_asig", { suc: "valle" })).l || [], pv = (fo) => { const x = VD.find((z) => z.pc && Number(z.folio) === fo && Number(z.precio) > 0); return x ? Number(x.precio) : null; };
  const num = (v, k) => Number(v[k]), enV = (v, de) => /^valle/.test(norm(v[de("suc")])), Va = REGLAS.valle;
  // VALL-288 (461): va en $60,500 como en SICAR y en el Proyecto (antes se le quitaba la comisión de meses sin intereses)
  Va.push([V, 461, /^1039mh250/, "con iva", null, 60500, 1, (v, de) => enV(v, de) && num(v, de("con iva")) > 52000 && num(v, de("con iva")) < 60499]);
  if (pv(470)) { const dif = (v, de) => Math.round((pv(470) - num(v, de("con iva"))) * 100) / 100;
    Va.push([V, 470, /^1110mh250/, "con iva", null, pv(470), 1, (v, de) => enV(v, de) && dif(v, de) > 0 && dif(v, de) <= 200]);
    // en pagos: la nota de crédito es el total de SICAR menos la venta, y lo de la financiera es lo que falta
    Va.push([P, 470, /^1110mh250/, "cobrado", null, (T) => T.total - pv(470), 1, (v, de) => norm(v[de("tipo pago")]) === "nota de credito"], [P, 470, /^1110mh250/, "cobrado", null, (T) => pv(470) - T.efectivo, 1, (v, de) => norm(v[de("tipo pago")]) === "galgo"]); }
  for (const fo of [455, 456, 457, 468, 477, 478]) Va.push([V, fo, /^/, "costo", null, 0, 1, (v, de) => enV(v, de) && /^serv/.test(norm(v[de("tipo")])) && num(v, de("costo")) > 0]);
  // Almoloya 405 (ALM-257): duplicada, se rehizo como 406 (ALM-258) con el mismo cliente y chasis; en el Proyecto está cancelada en 0 y en SICAR ya no existe
  const C405 = /^symss4107t1001114/, e257 = (v, de) => norm(v[de("fact")]).replace(/ /g, "") === "alm-257";
  (REGLAS.almoloya = REGLAS.almoloya || []).push([V, 405, C405, "con iva", null, 0, 1, e257], [V, 405, C405, "costo", null, 0, 1, e257], [V, 405, C405, "tipo", null, "CANCELADO", 1, e257]);
  // Tenancingo 1248 (TEN-734): cancelada en SICAR después de armado el reporte y la moto ya volvió al inventario (comprobado 1-ene)
  const C1248 = /^0878mh180/, e734 = (v, de) => norm(v[de("fact")]).replace(/[ -]/g, "") === "ten734";
  (REGLAS.tenancingo = REGLAS.tenancingo || []).push([V, 1248, C1248, "con iva", null, 0, 1, e734], [V, 1248, C1248, "costo", null, 0, 1, e734], [V, 1248, C1248, "tipo", null, "CANCELACION", 1, e734],
    [P, 1248, C1248, "cobrado", null, 0, 3, e734], [P, 1248, C1248, "concepto", null, "CANCELADA EN SICAR", 3, e734], [P, 1248, C1248, "tipo pago", null, "CANCELADO", 3, e734]);
  // Almoloya 426: la factura se canceló en SICAR y se volvió a hacer con otra unidad (es el 427); estaba contada dos veces
  const enA = (v, de) => /^alm/.test(norm(v[de("fact")]).replace(/ /g, "")), C426 = /^1415mh125/;
  (REGLAS.almoloya = REGLAS.almoloya || []).push([V, 426, C426, "con iva", null, 0, 1, enA], [V, 426, C426, "costo", null, 0, 1, enA], [V, 426, C426, "tipo", null, "CANCELACION", 1, enA],
    [P, 426, C426, "cobrado", null, 0, 1, enA], [P, 426, C426, "tipo pago", null, "CANCELADO", 1, enA], [P, 426, C426, "concepto", null, "SE REFACTURO, ES EL T-427", 1, enA]);
  // Servicios de diciembre en costo 0 también en Tenancingo y Aodes (Fer 26-dic), igual que en el Proyecto
  const serv = (re) => (v, de) => re.test(norm(v[de("suc")])) && /^serv/.test(norm(v[de("tipo")])) && Number(v[de("fecha")]) >= 46357 && Number(v[de("costo")]) > 0;
  for (const [s, re, L] of [["tenancingo", /tenancingo/, [1236, 1237, 1247, 1249]], ["aodes", /aodes/, [86, 92]]]) for (const fo of L) (REGLAS[s] = REGLAS[s] || []).push([V, fo, /^/, "costo", null, 0, 1, serv(re)]);
  const corrige = (reglas, tot) => (xml, et, ss) => {
    const filas = []; const re = /<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g; let m; while ((m = re.exec(xml))) filas.push({ i: m.index, x: m[0], r: +at(m[0], "r") });
    let enc = null; for (const f of filas.slice(0, 25)) { const h = {}; for (const c of celdas(f.x)) h[col(c.a)] = norm(valor(c, ss)); const vs = Object.values(h); if (vs.includes("fact") && (vs.includes("folio") || vs.includes("cobrado"))) { enc = h; break; } }
    if (!enc) return null;
    const de = (n) => n === "costo" ? Object.keys(enc).sort((a, b) => numCol(a) - numCol(b)).filter((k) => enc[k] === "con iva")[1] : Object.keys(enc).sort((a, b) => numCol(a) - numCol(b)).find((k) => enc[k] === n), hoja = de("folio") ? V : P, F = hoja === V ? de("folio") : de("operacion de venta"), C = hoja === V ? de("codigo") : de("serie");
    if (!F || !C) return null;
    const cambios = new Map(), todas = hoja === P ? filas.map((f) => { const v = {}; for (const c of celdas(f.x)) v[col(c.a)] = valor(c, ss); return v; }) : [];
    for (const [h, folio, cod, campo, viejo, nuevo0, veces, ademas] of reglas) {
      if (h !== hoja) continue; const K = de(campo); if (!K) { console.log(`${et}: sin columna ${campo}`); continue; }
      let nuevo = nuevo0;
      if (typeof nuevo0 === "function") {   // importe que sale de los otros pagos del mismo ticket
        const mios = todas.filter((v) => Number(v[F]) === folio && cod.test(norm(v[C]).replace(/ /g, ""))), T = { total: Number(mios[0] && mios[0][de("valor de venta")]), efectivo: mios.filter((v) => norm(v[de("tipo pago")]) === "efectivo").reduce((a, v) => a + Number(v[de("cobrado")]), 0) };
        nuevo = Math.round(nuevo0(T) * 100) / 100; if (mios.length !== 3 || !(nuevo > 0)) continue;
      }
      const hay = filas.filter((f) => { const v = {}; for (const c of celdas(f.x)) v[col(c.a)] = valor(c, ss); return (folio === null ? vacio(v[F]) && !!ademas(v, de, et, todas) : Number(v[F]) === folio && (!ademas || ademas(v, de, et, todas))) && cod.test(norm(v[C]).replace(/ /g, "")) && (viejo === null ? norm(v[K]) !== norm(nuevo) : viejo === "" ? vacio(v[K]) : [].concat(viejo).map(String).includes(norm(v[K]))); });
      if (!hay.length && folio === null) { if (/TEN/i.test(et)) for (const f of filas) { const v = {}; for (const c of celdas(f.x)) v[col(c.a)] = valor(c, ss); if (/^ten-*717$/.test(norm(v[de("fact")]).replace(/ /g, "")) || (vacio(v[F]) && /^moto/.test(norm(v[de("tipo")])) && Number(v[de("fecha")]) > 46356)) console.log(`${et}: renglón ${f.r}: fact «${v[de("fact")] ?? ""}» folio «${v[F] ?? ""}» fecha ${v[de("fecha")]} código «${v[C] ?? ""}» artículo «${v[de("articulo")] ?? ""}» importe 32000: ${cerca(v[de("con iva")], 32000) ? "sí" : "no"}`); } continue; }
      if (!hay.length) {   // ¿ya estaba bien, o el renglón es distinto?
        for (const f of filas) { const v = {}; for (const c of celdas(f.x)) v[col(c.a)] = valor(c, ss); if (Number(v[F]) === folio && (cod.test(norm(v[C]).replace(/ /g, "")) || /^(ler-46[56]|vall-28[56])$/.test(norm(v[de("fact")])))) console.log(`${et}: folio ${folio} no cambia: ${campo} dice «${campo === "fact" || campo === "tipo" ? String(v[K] ?? "")   : "(importe)"}» · mismo código: ${cod.test(norm(v[C]).replace(/ /g, "")) ? "sí" : "no"} (renglón ${f.r})`); }
        continue;
      }
      const ok = hay.length === (veces || 1) || (veces === 3 && hay.length === 2 && /^maestro/.test(et)); console.log(`${et}: folio ${folio} ${campo} → ${typeof nuevo === "number" && !["operacion de venta", "folio"].includes(campo) ? "(importe)" : nuevo}: ${hay.length} (renglón ${hay.map((f) => f.r).join(",") || "ninguno"})${ok ? "" : " · NO se toca"}`); if (!ok) continue;
      for (const f of hay) {
        let x = cambios.get(f) || f.x; const q = typeof nuevo === "number" ? { n: nuevo } : { t: nuevo };
        if (new RegExp(`<c\\b[^>]*\\br="${K}${f.r}"`).test(x)) x = poner(x, K, q);
        else {   // la celda no existe en el renglón: se pone en su lugar, con el estilo del renglón de arriba
          const ar = filas.find((g) => g.r === f.r - 1), es = ar && new RegExp(`<c\\b[^>]*\\br="${K}${f.r - 1}"[^>]*>`).exec(ar.x), st = es ? at(es[0], "s") : null;
          const nueva = `<c r="${K}${f.r}"${st ? ` s="${st}"` : ""} t="inlineStr"><is><t xml:space="preserve">${esc(nuevo)}</t></is></c>`, sig = celdas(x).find((c) => numCol(col(c.a)) > numCol(K));
          x = sig ? x.replace(sig.todo, nueva + sig.todo) : x.replace("</row>", nueva + "</row>");
        }
        if (hoja === V && (campo === "con iva" || campo === "costo")) x = sinGuardado(x);
        cambios.set(f, x); tot.n++;
      }
    }
    if (/^maestro/.test(et)) {   // v57: el «REVISAR» suelto junto al vendedor no decía nada; solo se quita ese texto exacto de la columna A
      let q = 0; for (const f of filas) { const x0 = cambios.get(f) || f.x, a = celdas(x0).find((c) => col(c.a) === "A"); if (a && String(valor(a, ss) ?? "").trim() === "REVISAR") { cambios.set(f, poner(x0, "A", { v: true })); q++; } }
      if (q) { console.log(`${et}: ${q} «REVISAR» sin motivo por quitar`); tot.n += q; }
    }
    if (!cambios.size) return null;
    let out = xml; for (const [f, x] of [...cambios].sort((p, q) => q[0].i - p[0].i)) out = out.slice(0, f.i) + x + out.slice(f.i + f.x.length);
    return out;
  };
  const sucs = Object.keys(REGLAS), claves = ["maestro", ...sucs, ...sucs.map((s) => s + "_inc")];
  const info = (await api("trep_info", { sucs: claves })).info || {};
  for (const k of claves) {
    if (!info[k]) { console.log(k + ": no hay archivo"); continue; }
    const r = await bajar(k); if (!r) { console.log(k + ": no se pudo bajar"); continue; }
    const tot = { n: 0 }, reglas = k === "maestro" ? sucs.flatMap((s) => REGLAS[s]) : REGLAS[k.replace("_inc", "")];
    const out = await arreglarLibro(r.u8, () => true, k, corrige(reglas, tot));
    if (!out) { console.log(k + ": sin cambio"); continue; }
    respaldo(k + "__" + r.nombre, r.u8);
    // comprobación: se vuelve a abrir lo que se va a guardar y ya no debe quedar nada por corregir
    if (await arreglarLibro(out, () => true, k + " (comprobación)", corrige(reglas, { n: 0 }))) throw new Error(k + ": quedó algo sin corregir, no se guarda");
    if (!APLICAR) { console.log(`${k}: ${tot.n} celdas listas para cambiar (no se guardó)`); continue; }
    const g = await subir(k, r.nombre, out, info[k].tipo || (k === "maestro" ? "maestro" : "generado"), info[k].extra);
    console.log(`${k}: ${tot.n} celdas · guardado ${g && (g.nombre || g.ok) ? "ok" : JSON.stringify(g).slice(0, 80)}`);
  }
})().catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
