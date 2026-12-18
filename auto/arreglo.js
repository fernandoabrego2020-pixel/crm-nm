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
    const xml = await zip.file(p).async("string"), nuevo = fn ? fn(xml, etiqueta + " · " + h.n) : arreglarHoja(xml, ss, etiqueta + " · " + h.n);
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
if (require.main !== module) module.exports = { arreglarLibro };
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
  console.log("Reparación 18-dic: celdas que rompió el arreglo de Santiago 925 y 923 · modo " + (APLICAR ? "APLICAR" : "solo revisar"));
  const info = (await api("trep_info", { sucs: ["maestro", "santiago", "santiago_inc"] })).info || {};
  for (const [k, prueba, tipo] of [
    ["maestro", (n) => /^san\b/i.test(n.trim()) && /vta|pago/i.test(n), "maestro"],
    ["santiago", () => true, "generado"],
    ["santiago_inc", () => true, "generado"]]) {
    if (!info[k]) { console.log(k + ": no hay archivo"); continue; }
    const r = await bajar(k); if (!r) { console.log(k + ": no se pudo bajar"); continue; }
    respaldo(k + "__" + r.nombre, r.u8);
    const out = await arreglarLibro(r.u8, prueba, k, repararHoja);
    if (!out) { console.log(k + ": sin cambio"); continue; }
    if (!APLICAR) { console.log(k + ": listo para cambiar (no se guardó)"); continue; }
    const g = await subir(k, r.nombre, out, info[k].tipo || tipo, info[k].extra);
    console.log(k + ": guardado " + (g && (g.nombre || g.ok) ? "ok" : JSON.stringify(g).slice(0, 80)));
  }
})().catch((e) => { console.error("ERROR: " + (e && e.message || e)); process.exit(1); });
