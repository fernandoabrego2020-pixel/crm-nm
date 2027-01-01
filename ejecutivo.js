/* Ejecutivo Novamotos: arma los datos del tablero (conciliacion/) desde el libro maestro.
 * EJEC.generar(JSZip, maestroU8)  -> { app, sheets }   (mismo formato que usa conciliacion/plantilla.html)
 * EJEC.armar(plantilla, app, sheets) -> html
 * EJEC.llave(pw, salt) / EJEC.cifrar(llave, salt, html) -> Uint8Array (formato de data.enc: salt|iv|AES-GCM(gzip(html)))
 * El maestro pesa ~20 MB (una hoja tiene un millón de renglones vacíos): se lee el XML directo, sin SheetJS.
 * Meses cerrados: se toman los números escritos en cada estado de resultados.
 * Mes abierto (celda con fórmula, o en cero con ventas): se calcula desde las hojas VTAS, como hace EDO RES. */
(function (root) {
  "use strict";

  /* ---------------- lector ligero de xlsx ---------------- */
  const decodeXml = (s) => s.replace(/&(lt|gt|amp|quot|apos|#\d+|#x[0-9a-f]+);/gi, (m, e) => ({ lt: "<", gt: ">", amp: "&", quot: '"', apos: "'" }[e.toLowerCase()] || (e[1] === "x" || e[1] === "X" ? String.fromCodePoint(parseInt(e.slice(2), 16)) : String.fromCodePoint(+e.slice(1)))));
  const attr = (s, n) => { const m = new RegExp("(?:^|\\s)" + n + '="([^"]*)"').exec(s); return m ? decodeXml(m[1]) : null; };
  const colNum = (L) => { let n = 0; for (const ch of L) n = n * 26 + ch.charCodeAt(0) - 64; return n - 1; };
  const textos = (frag) => decodeXml((frag.match(/<t(?:\s[^>]*)?>[^<]*<\/t>/g) || []).map((t) => t.replace(/<[^>]+>/g, "")).join(""));
  const BUILTIN = { 0: "General", 1: "0", 2: "0.00", 3: "#,##0", 4: "#,##0.00", 9: "0%", 10: "0.00%", 11: "0.00E+00", 12: "# ?/?", 13: "# ??/??", 14: "mm-dd-yy", 15: "d-mmm-yy", 16: "d-mmm", 17: "mmm-yy", 18: "h:mm AM/PM", 19: "h:mm:ss AM/PM", 20: "h:mm", 21: "h:mm:ss", 22: "m/d/yy h:mm", 37: "#,##0 ;(#,##0)", 38: "#,##0 ;[Red](#,##0)", 39: "#,##0.00;(#,##0.00)", 40: "#,##0.00;[Red](#,##0.00)", 41: '_(* #,##0_);_(* \\(#,##0\\);_(* "-"_);_(@_)', 42: '_("$"* #,##0_);_("$"* \\(#,##0\\);_("$"* "-"_);_(@_)', 43: '_(* #,##0.00_);_(* \\(#,##0.00\\);_(* "-"??_);_(@_)', 44: '_("$"* #,##0.00_)_("$"* \\(#,##0.00\\)_("$"* "-"??_)_(@_)', 45: "mm:ss", 46: "[h]:mm:ss", 47: "mmss.0", 48: "##0.0E+0", 49: "@" };
  const esFecha = (code) => { if (!code || code === "General" || code === "@") return false; const s = code.replace(/"[^"]*"/g, "").replace(/\[[^\]]*\]/g, "").replace(/\\./g, ""); return /[dmyhs]/i.test(s); };
  const serial2iso = (n) => { const d = new Date(Date.UTC(1899, 11, 30) + Math.round(n * 86400000)); return d.toISOString().slice(0, 10); };

  async function abrir(JSZip, u8) {
    const zip = await JSZip.loadAsync(u8);
    const wb = await zip.file("xl/workbook.xml").async("string"), rels = await zip.file("xl/_rels/workbook.xml.rels").async("string");
    const ss = zip.file("xl/sharedStrings.xml") ? ((await zip.file("xl/sharedStrings.xml").async("string")).match(/<si>[\s\S]*?<\/si>/g) || []).map(textos) : [];
    const hojas = {};
    for (const m of wb.matchAll(/<sheet\b[^>]*>/g)) {
      const id = attr(m[0], "r:id"), t = attr(new RegExp(`<Relationship\\b[^>]*\\bId="${id}"[^>]*>`).exec(rels)[0], "Target");
      hojas[attr(m[0], "name")] = t.startsWith("/") ? t.slice(1) : "xl/" + t.replace(/^\.\.\//, "");
    }
    // estilos: formato de número, negrita y relleno de cada estilo de celda
    const st = zip.file("xl/styles.xml") ? await zip.file("xl/styles.xml").async("string") : "";
    const fmts = {}; for (const m of st.matchAll(/<numFmt\b[^>]*>/g)) fmts[attr(m[0], "numFmtId")] = attr(m[0], "formatCode");
    const bloque = (n) => { const m = new RegExp(`<${n}\\b[^>]*>([\\s\\S]*?)</${n}>`).exec(st); return m ? m[1] : ""; };
    const fonts = (bloque("fonts").match(/<font\b[\s\S]*?<\/font>|<font\b[^>]*\/>/g) || []).map((f) => /<b\/>|<b\s+val="(1|true)"\s*\/>/.test(f));
    const fills = (bloque("fills").match(/<fill\b[\s\S]*?<\/fill>|<fill\b[^>]*\/>/g) || []).map((f) => { if (!/patternType="solid"/.test(f)) return null; const c = /<fgColor\b[^>]*\brgb="([^"]+)"/.exec(f); return c ? c[1] : null; });
    const xfs = (bloque("cellXfs").match(/<xf\b[^>]*\/?>/g) || []).map((x) => { const nf = attr(x, "numFmtId") || "0"; return { fmt: fmts[nf] || BUILTIN[nf] || "General", b: fonts[+(attr(x, "fontId") || 0)] ? 1 : 0, fill: fills[+(attr(x, "fillId") || 0)] || null }; });
    // v12 (Fer 15-dic): para ver el RepVentas igual que en Excel: color y tamaño de letra, cursiva, bordes, alineación y colores del tema
    const tema = [];
    try { const th = zip.file("xl/theme/theme1.xml") ? await zip.file("xl/theme/theme1.xml").async("string") : ""; const cs = /<a:clrScheme\b[\s\S]*?<\/a:clrScheme>/.exec(th);
      if (cs) for (const n of ["lt1", "dk1", "lt2", "dk2", "accent1", "accent2", "accent3", "accent4", "accent5", "accent6", "hlink", "folHlink"]) { const m = new RegExp(`<a:${n}>[\\s\\S]*?(?:srgbClr val="([0-9A-Fa-f]{6})"|lastClr="([0-9A-Fa-f]{6})")`).exec(cs[0]); tema.push(m ? (m[1] || m[2]).toUpperCase() : null); } } catch (e) { /* sin tema */ }
    const tinte = (hex, t) => { if (!hex || !t) return hex; const c = [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16)).map((v) => Math.round(t < 0 ? v * (1 + t) : v + (255 - v) * t)); return c.map((v) => ("0" + Math.max(0, Math.min(255, v)).toString(16)).slice(-2)).join("").toUpperCase(); };
    const color = (tag) => { if (!tag) return null; const rgb = attr(tag, "rgb"); if (rgb) return rgb.slice(-6).toUpperCase(); const th = attr(tag, "theme"); if (th !== null && th !== undefined && th !== "") return tinte(tema[+th] || null, +(attr(tag, "tint") || 0)); return null; };
    const fontsX = (bloque("fonts").match(/<font\b[\s\S]*?<\/font>|<font\b[^>]*\/>/g) || []).map((f) => ({ b: /<b\/>|<b\s+val="(1|true)"\s*\/>/.test(f) ? 1 : 0, i: /<i\/>|<i\s+val="(1|true)"\s*\/>/.test(f) ? 1 : 0, u: /<u\b(?![^>]*val="none")/.test(f) ? 1 : 0, sz: +((/<sz\b[^>]*val="([\d.]+)"/.exec(f) || [])[1] || 11), c: color((/<color\b[^>]*\/?>/.exec(f) || [])[0]) }));
    const fillsX = (bloque("fills").match(/<fill\b[\s\S]*?<\/fill>|<fill\b[^>]*\/>/g) || []).map((f) => /patternType="solid"/.test(f) ? color((/<fgColor\b[^>]*\/?>/.exec(f) || [])[0]) : null);
    const bordersX = (bloque("borders").match(/<border\b[\s\S]*?<\/border>|<border\b[^>]*\/>/g) || []).map((b) => ["top", "right", "bottom", "left"].map((sd) => { const m = new RegExp(`<${sd}\\b([^>]*?)(?:/>|>([\\s\\S]*?)</${sd}>)`).exec(b); if (!m || !/style="/.test(m[1])) return ""; const stl = attr(m[0], "style"); return (/medium|thick|double/.test(stl) ? "2" : "1") + (color((/<color\b[^>]*\/?>/.exec(m[2] || "") || [])[0]) || "000000"); }));
    const xfx = (bloque("cellXfs").match(/<xf\b[^>]*\/>|<xf\b[^>]*>[\s\S]*?<\/xf>/g) || []).map((x) => { const fo = fontsX[+(attr(x, "fontId") || 0)] || {}, al = /<alignment\b[^>]*\/?>/.exec(x); return { f: fo, fill: fillsX[+(attr(x, "fillId") || 0)] || null, bd: bordersX[+(attr(x, "borderId") || 0)] || null, ah: al ? attr(al[0], "horizontal") || "" : "", av: al ? attr(al[0], "vertical") || "" : "", wr: al && /wrapText="(1|true)"/.test(al[0]) ? 1 : 0 }; });
    const cache = {};
    // renglones de una hoja: [ [ {v, f, s} ... ] ... ] con índice 0 = renglón 1
    async function hoja(nombre, maxR, maxC) {
      const k = nombre + "|" + maxR + "|" + maxC; if (cache[k]) return cache[k];
      const p = hojas[nombre]; if (!p) return (cache[k] = []);
      const xml = await zip.file(p).async("string");
      const out = []; const re = /<row\b([^>]*?)(\/>|>([\s\S]*?)<\/row>)/g; let m;
      while ((m = re.exec(xml))) {
        const r = +attr(m[1], "r"); if (r > maxR) break;
        if (!m[3]) continue;
        const fila = []; const rc = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g; let c;
        while ((c = rc.exec(m[3]))) {
          const ref = attr(c[1], "r"), col = colNum(/^[A-Z]+/.exec(ref)[0]); if (col >= maxC) continue;
          const t = attr(c[1], "t"), s = +(attr(c[1], "s") || 0), inner = c[2] || "", v = /<v>([^<]*)<\/v>/.exec(inner);
          let val = null;
          if (t === "s") val = v ? ss[+v[1]] ?? null : null;
          else if (t === "inlineStr") val = textos(inner);
          else if (t === "str" || t === "e") val = v ? decodeXml(v[1]) : null;
          else if (t === "b") val = v ? v[1] === "1" : null;
          else if (v) val = +v[1];
          fila[col] = { v: val, f: /<f\b/.test(inner), s };
        }
        out[r - 1] = fila;
      }
      return (cache[k] = out);
    }
    // v12: anchos de columna, celdas combinadas, altos y renglones/columnas ocultos de una hoja
    async function forma(nombre) {
      const p = hojas[nombre]; if (!p) return {};
      const xml = await zip.file(p).async("string"), o = { w: {}, m: [], h: {}, hr: [], hc: [] };
      const dw = /<sheetFormatPr\b[^>]*\bdefaultColWidth="([\d.]+)"/.exec(xml); if (dw) o.dw = +dw[1];
      const dh = /<sheetFormatPr\b[^>]*\bdefaultRowHeight="([\d.]+)"/.exec(xml); if (dh) o.dh = +dh[1];
      for (const m of xml.matchAll(/<col\b[^>]*\/?>/g)) { const a = +attr(m[0], "min"), b = +attr(m[0], "max"), w = +(attr(m[0], "width") || 0), hid = /hidden="(1|true)"/.test(m[0]); for (let c = a; c <= Math.min(b, a + 60); c++) { if (w) o.w[c - 1] = w; if (hid) o.hc.push(c - 1); } }
      for (const m of xml.matchAll(/<mergeCell\b[^>]*ref="([A-Z]+)(\d+):([A-Z]+)(\d+)"/g)) o.m.push([+m[2] - 1, colNum(m[1]), +m[4] - 1, colNum(m[3])]);
      for (const m of xml.matchAll(/<row\b[^>]*>/g)) { const r = +attr(m[0], "r") - 1, ht = attr(m[0], "ht"); if (/hidden="(1|true)"/.test(m[0])) o.hr.push(r); else if (ht && /customHeight="(1|true)"/.test(m[0])) o.h[r] = +ht; }
      const fr = /<pane\b[^>]*state="frozen"[^>]*\/?>/.exec(xml); if (fr) { o.fy = +(attr(fr[0], "ySplit") || 0); o.fx = +(attr(fr[0], "xSplit") || 0); }
      return o;
    }
    return { hoja, xfs, hojas, xfx, forma };
  }

  /* ---------------- reglas del tablero (mismas que el tablero original) ---------------- */
  const SUC = [["TOTAL 2026", "total", "Total"], ["1 VTATEN", "ten", "Tenancingo"], ["2 VTALER", "ler", "Lerma"], ["3 VTAATL", "atl", "Atlacomulco"], ["4 VENTSAN", "san", "Santiago"], ["Institucional", "ins", "Institucional"], ["5 VENTAALM", "alm", "Almoloya"], ["6 VTAVALLE", "val", "Valle de Bravo"], ["Off Road", "off", "Off Road"]];
  const rango = (a, b) => Array.from({ length: b - a }, (_, i) => a + i);
  const GROUPS = [["personal", "Personal", 29, rango(13, 29)], ["fletes", "Fletes", 34, [32, 33]], ["fin", "Financieros", 41, [37, 38, 39, 40]], ["renta", "Renta", 46, [44]], ["serv", "Servicios y otros", 72, rango(49, 72)], ["sag", "Corporativo (SAG)", 79, [75, 76, 77, 78]]];
  const VTAS = [["TEN VTAS", "ten"], ["LER VTAS", "ler"], ["ATL VTAS", "atl"], ["SAN VTAS", "san"], ["Alm VTAS", "alm"], ["VBR VTAS", "val"], ["VALOff RoadVTA", "off"]];
  const PAGOS = [["TEN Pagos", "ten"], ["LER Pagos", "ler"], ["ATL Pagos", "atl"], ["SAN Pagos", "san"], ["ALM Pagos", "alm"], ["VBR Pagos ", "val"], ["Off RoadPAGOS", "off"]];
  const HOJAS_XL = ["REPORTEVENTA", "TOTAL 2026", "EDO RES", "GRAFICA 2026", "Concentrado", "Institucional", "MAXICASH", "PRECIOS (3)"];
  const INSTITUCIONAL = /^magy$/i;   // en SAN VTAS, lo que vende Magy es Institucional (así cuadra EDO RES)
  const num = (x) => (x && typeof x.v === "number" && isFinite(x.v) ? x.v : 0);
  const txt = (x) => (x && x.v !== null && x.v !== undefined ? String(x.v).split(/\s+/).filter(Boolean).join(" ") : "");
  const titulo = (s) => s.toLowerCase().replace(/(^|\s)(\S)/g, (m, a, b) => a + b.toUpperCase());
  const capital = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1).toLowerCase() : s);
  const r2 = (x) => Math.round(x * 100) / 100;
  const mesDe = (x) => { if (!x || typeof x.v !== "number" || x.v < 30000) return null; const d = new Date(Date.UTC(1899, 11, 30) + Math.round(x.v) * 86400000); return { y: d.getUTCFullYear(), m: d.getUTCMonth(), d }; };
  let ANIO = 2026;   // v370: se toma del maestro (hoja «GRAFICA AAAA»); el de 2027 funcionará solo

  function catDe(t) {
    if (t.startsWith("MOTO")) return 0;
    if (t.includes("ACCES") || t.includes("ACCSES") || t.includes("COMPLEMENTO")) return 1;
    if (t.includes("SERVIC") || t.includes("REFACC")) return 2;
    if (t.includes("SEGURO") || t.includes("GESTOR")) return 3;
    return 4;
  }
  const FIX = { Yaztin: "Yatzin", Ytazin: "Yatzin", "Armando Avila": "Armando" };
  const NOP = new Set(["Alm", "Alm-", "Regalo", "Traspaso", "Cancelada", "Cancelado", "Complemento", "S/D", "S", "", "N. Off Road"]);
  const COL = /\b(ROJO|ROJA|AZUL|NEGRO|NEGRA|GRIS|BLANCO|BLANCA|VERDE|AMARILLO|AMARILLA|NARANJA|MORADO|MORADA|DORADO|DORADA|PLATA|CAFE|ROSA|ARENA|AQUA|TURQUESA|VINO|BEIGE|CAMUFLAJE|MATE|OXFORD|MARRON|MARRÓN|CHOCOLATE|CROMO|BRONCE|LIMA|CELESTE|GUINDA|TITANIO)\b.*$/;
  function formaPago(t) {
    t = String(t || "").toUpperCase().split(/\s+/).filter(Boolean).join(" ");
    if (!t) return "Otro";
    if (t.includes("EFECT") || t.includes("FEECT")) return "Efectivo";
    if (t.includes("GALGO")) return "Galgo";
    if (t.includes("NOTA") || t.includes("VALE") || t.includes("BONO") || t.includes("CUPON") || t.includes("REGALO")) return "Nota o vale";
    if (t.includes("MERCADO")) return "Tarjeta";
    if (t === "BAZ") return "Transferencia";
    if (t.includes("TRANSF") || t.includes("DEPOS") || t.includes("SPEI")) return "Transferencia";
    if (t.includes("MAXI")) return "Maxikash";
    if (t.includes("ATRATO")) return "Atrato";
    if (t.includes("TDC") || t.includes("TARJ") || t.includes("DEBITO") || t.includes("TDD") || t.includes("TERMINAL") || t === "MP") return "Tarjeta";
    return "Otro";
  }
  // días de Lunes a Sábado (así cuenta REPORTEVENTA), sin 1 ene, 1 may, 16 sep y 25 dic
  const FESTIVOS = new Set(["0-1", "4-1", "8-16", "11-25"]);
  function habiles(y, m, hasta) { let n = 0; const fin = hasta || new Date(Date.UTC(y, m + 1, 0)).getUTCDate(); for (let d = 1; d <= fin; d++) { const w = new Date(Date.UTC(y, m, d)).getUTCDay(); if (w !== 0 && !FESTIVOS.has(m + "-" + d)) n++; } return n; }

  const SICARK = { ten: "tenancingo", ler: "lerma", atl: "atlacomulco", san: "santiago", alm: "almoloya", val: "valle", off: "aodes" };
  // Pone en pl el presupuesto de venta (y unidades) vigente donde el de la hoja quedó viejo; pa = meses que cambiaron. El total es la suma de las sucursales.
  function pptoVigente(pl, vig, ks) {
    const cam = new Set();
    for (const k of ks) {
      const d = pl[k], nv = d && vig(k, "v"), nu = d && vig(k, "u"); if (!nv) continue;
      for (let m = 0; m < 12; m++) { if (!(nv[m] > 0) || Math.abs(nv[m] - d.v.p[m]) < 1) continue; d.v.p[m] = nv[m]; if (nu && nu[m] > 0) d.u.p[m] = nu[m]; (d.pa = d.pa || []).push(m); cam.add(m); }
    }
    const T = pl.total; if (!T || !cam.size) return pl;
    cam.forEach((m) => { for (const f of ["v", "u"]) T[f].p[m] = r2(ks.reduce((s, k) => s + ((pl[k] && pl[k][f].p[m]) || 0), 0)); });
    T.pa = [...cam].sort((a, b) => a - b); return pl;
  }

  /* v32 (29-dic-2026): año nuevo. El libro trae hojas por año («GRAFICA 2026», «TOTAL 2026») y los meses reales de ese año escritos a mano.
     Si ya hay ventas del año siguiente y el libro sigue siendo el viejo, se arman dos cálculos: el del año pasado (tal cual) y el nuevo,
     que toma la venta, el costo y las motos de las hojas VTAS; compara contra el año pasado y usa el presupuesto del mismo mes hasta que haya uno nuevo. */
  async function generar(JSZip, u8, hoy, opt) {
    hoy = hoy || new Date(Date.now() - 6 * 36e5);
    const L = await abrir(JSZip, u8), nuevo = hoy.getUTCFullYear();
    // el año del libro es el de sus hojas «GRAFICA AAAA» y «TOTAL AAAA» juntas: con una sola, los meses escritos siguen siendo los del año pasado
    const g = Object.keys(L.hojas || {}).map((n) => /^GRAFICA (\d{4})$/.exec(n)).filter((m) => m && L.hojas["TOTAL " + m[1]]).map((m) => +m[1]), libro = g.length ? Math.max(...g) : 2026;
    if (nuevo <= libro) { const o = await generarAnio(JSZip, u8, hoy, opt, L, libro); o.app.anio = libro; return o; }
    let hay = false;
    for (const [sh] of VTAS) for (const r of (await L.hoja(sh, 6000, 34)).slice(6)) { const m = r && mesDe(r[2]), f = r && mesDe(r[4]); if (m && m.y === nuevo && num(r[13]) > 0 && (!f || f.d <= hoy)) { hay = true; break; } }
    const viejo = await generarAnio(JSZip, u8, hoy, opt, L, libro); viejo.app.anio = libro;
    if (!hay) return viejo;   // todavía no hay ventas del año nuevo: diciembre cerrado
    const x = await generarAnio(JSZip, u8, hoy, opt, L, nuevo, viejo.app); x.app.anio = nuevo; x.app.puente = libro; return x;
  }
  async function generarAnio(JSZip, u8, hoy, opt, L, anio, ant) {   // ant = el Ejecutivo del año pasado (solo en el año puente)
    const vtd = opt && opt.vtd && typeof opt.vtd === "object" ? opt.vtd : null, vtk = opt && opt.vtk && typeof opt.vtk === "object" ? opt.vtk : null, motoRV = {};   // v24: ticket → mes en que la agencia registró la moto
    ANIO = anio;   // v32

    /* --- ventas renglón por renglón (VTAS) --- */
    const sinFolio = [], crudo = [], real = {};   // real[suc][mes] = { u, v, c } calculado desde VTAS
    for (const [sh, k] of VTAS) {
      const rows = await L.hoja(sh, 6000, 34);
      for (let i = 6; i < rows.length; i++) {
        const r = rows[i]; if (!r) continue;
        const mes = mesDe(r[2]);
        if (mes && /^MOTO/i.test(txt(r[6])) && num(r[13]) > 0 && txt(r[5]).replace(/\D/g, "")) (motoRV[k] = motoRV[k] || {})[txt(r[5]).replace(/\D/g, "")] = mes.y * 12 + mes.m;   // v32: con todo y año
        if (!mes || mes.y !== ANIO) continue;
        const v = num(r[13]), c = num(r[16]); if (!v && !txt(r[8])) continue;
        if (/TRASPASO/i.test(txt(r[6]) + " " + txt(r[1]) + " " + txt(r[8]))) continue;
        if (/^(NOVAMOTOS.*|(SUCURSAL )?(LERMA|TENANCINGO|SANTIAGO( TIANGUISTENCO)?|VALLE( DE BRAVO)?|ATLACOMULCO|ALMOLOYA( DE JUAREZ)?|AODES))$/.test(txt(r[9]).toUpperCase().trim())) continue;   // v17-dic (Fer): cliente = sucursal es traspaso (Santiago 923 KB 250 a Tenancingo sumaba su costo)   // v374: un traspaso entre sucursales no es venta (Almoloya salía con $55,678 de 2 traspasos)
        const asesor = titulo(txt(r[1])), tipo = txt(r[6]).toUpperCase();
        if (tipo.startsWith("MOTO") && !txt(r[5]) && mes.y * 12 + mes.m >= 24323 && vtd) {   /* v32: desde dic-2026 (2026*12+11), aunque el mes ya haya cerrado */   // v15 (Fer 15-dic): moto sin folio en el mes abierto; si SICAR no tiene venta ese día en esa agencia, no cuenta (Valle 5-dic MH 250 repetida)
          const fd = mesDe(r[4]), ds = fd ? fd.d.toISOString().slice(0, 10) : "", sk = SICARK[k], dias = Object.keys(vtd).sort();
          if (ds && sk && dias.length && ds.slice(0, 7) + "-05" >= dias[0]) {   // v32: solo si SICAR trae ese mes completo
            // v16 (Fer 15-dic): se compara el mes completo, no el día (SICAR a veces registra la venta otro día)
            const pref = ds.slice(0, 7), hastaRV = rows.reduce((h, q) => { const f = q && mesDe(q[4]); const x = f ? f.d.toISOString().slice(0, 10) : ""; return x > h ? x : h; }, ""), n = dias.filter((d) => d.slice(0, 7) === pref && (!hastaRV || d <= hastaRV)).reduce((t, d) => t + (Number((vtd[d] || {})[sk]) || 0), 0),
              conF = rows.filter((q) => q && /^MOTO/i.test(txt(q[6])) && txt(q[5]) && mesDe(q[4]) && mesDe(q[4]).d.toISOString().slice(0, 7) === pref).length;
            if (conF >= n) { sinFolio.push(k + " " + ds); continue; }
          }
        }
        const fe = mesDe(r[4]), dia = fe && fe.y === mes.y && fe.m === mes.m ? fe.d.getUTCDate() : mes.d.getUTCDate();   // v13 (Fer 15-dic): el día real sale de «Fecha»; «Mes» trae casi siempre el 1 y Valle salía sin ventas en los periodos
        crudo.push([k, asesor, mes.m, tipo, txt(r[8]), r2(v), r2(c), dia]);
        const kk = k === "san" && INSTITUCIONAL.test(txt(r[1])) ? "ins" : k;
        const a = ((real[kk] = real[kk] || {})[mes.m] = real[kk][mes.m] || { u: 0, v: 0, c: 0 });
        a.v += v; a.c += c; if (tipo.startsWith("MOTO") && v > 0) { a.u++; }
      }
    }
    const M = Math.max(...crudo.filter((x) => x[5] || x[6]).map((x) => x[2]));   // mes abierto: el último con ventas
    const ventas = crudo.map(([k, a, m, t, art, v, c, dd]) => {
      a = FIX[a] || a; if (NOP.has(a)) a = "Sin asesor";
      const ct = catDe(t), mod = ct === 0 ? art.toUpperCase().replace(COL, "").replace(/\s+/g, " ").trim() : "";
      return [k, a, m, ct, mod, v, c, dd];
    });

    /* --- cobros (Pagos) --- */
    const pagos = [];
    for (const [sh, k] of PAGOS) {
      const rows = await L.hoja(sh, 6000, 30); let H = null;
      for (const r of rows) {
        if (!r) continue;
        if (!H) {
          const low = []; for (let j = 0; j < 30; j++) low[j] = r[j] && r[j].v !== null ? String(r[j].v).trim().toLowerCase() : "";
          if (low.includes("cobrado") && low.includes("tipo pago")) H = { f: low.indexOf("cobrado") - 2, c: low.indexOf("cobrado"), t: low.indexOf("tipo pago"), cp: low.indexOf("concepto") };
          continue;
        }
        const f = mesDe(r[H.f]), c = r[H.c]; if (!f || f.y !== ANIO || !c || typeof c.v !== "number" || !c.v) continue;
        const cp = txt(r[H.cp]).toUpperCase(); if (cp.includes("TRASPASO") || txt(r[H.t]).toUpperCase().includes("TRASPASO")) continue;
        pagos.push([k, f.m, formaPago(r[H.t] && r[H.t].v), r2(c.v)]);
      }
    }

    /* --- estados de resultados (presupuesto y real por mes) --- */
    const pl = {}, abiertos = {};
    for (const [sh0, key, name] of SUC) {
      const sh = key === "total" ? "TOTAL " + (ant ? ant.anio : ANIO) : sh0;
      const rows = await L.hoja(sh, 90, 30), R = (r) => rows[r - 1] || [];
      const line = (r) => ({ p: rango(2, 14).map((c) => num(R(r)[c])), r: rango(17, 29).map((c) => (ant ? 0 : num(R(r)[c]))) });   // v32: en el año puente los meses escritos son del año pasado
      const lab = (r) => { const s = txt(R(r)[1]); return s ? capital(s) : "Sin nombre"; };
      const d = { name, u: line(6), v: line(7), c: line(8), ub: line(9), g: line(83), ua: line(85), groups: [] };
      for (const [gk, gn, sub, det] of GROUPS) {
        const dets = []; for (const r of det) { const x = line(r); if (x.p.some(Boolean) || x.r.some(Boolean)) dets.push({ n: lab(r), ...x }); }
        d.groups.push({ k: gk, n: gn, ...line(sub), d: dets });
      }
      // mes abierto: la celda real es fórmula (EDO RES) o está en cero aunque ya hay ventas
      if (key !== "total") {
        abiertos[key] = [];
        let cerrado = -1; for (let m = 0; m < 12 && !ant; m++) { const cel = R(7)[17 + m]; if (cel && !cel.f && num(cel)) cerrado = m; }   // último mes ya cerrado a mano
        for (let m = 0; m <= M; m++) {
          const cel = R(7)[17 + m], calc = (real[key] || {})[m];
          if (ant || (cel && cel.f) || (m > cerrado && !num(cel) && calc && calc.v)) {
            const x = calc || { u: 0, v: 0, c: 0 };
            d.u.r[m] = x.u; d.v.r[m] = r2(x.v); d.c.r[m] = r2(x.c); d.ub.r[m] = r2(x.v - x.c); d.ua.r[m] = r2(x.v - x.c - d.g.r[m]);
            abiertos[key].push(m);
          }
        }
      }
      if (ant) d.pa = rango(0, 12);
      pl[key] = d;
    }
    // el Total es la suma de las sucursales en los meses que se recalcularon
    const ks = SUC.map((x) => x[1]).filter((k) => k !== "total"), T = pl.total;
    for (let m = 0; m <= M; m++) {
      if (!ks.some((k) => abiertos[k].includes(m))) continue;
      for (const f of ["u", "v", "c", "ub", "ua"]) T[f].r[m] = r2(ks.reduce((s, k) => s + pl[k][f].r[m], 0));
    }
    let last = 0; for (let m = 0; m < 12; m++) if (T.v.r[m] > 0) last = m;

    /* --- avance del mes (REPORTEVENTA), con el mes abierto recalculado --- */
    const rv = await L.hoja("REPORTEVENTA", 60, 20), RV = (i) => rv[i] || [];
    const NOMBRE = { institucional: "ins", tenancingo: "ten", atlacomulco: "atl", santiago: "san", lerma: "ler", "valle de bravo": "val", almoloya: "alm", "valle de bravo off road": "off" };
    const fCached = mesDe(RV(7)[2]), mesRV = fCached && fCached.y === ANIO ? fCached.m : -1;
    const ayer = new Date(Date.UTC(hoy.getUTCFullYear(), hoy.getUTCMonth(), hoy.getUTCDate() - 1));
    const enMes = hoy.getUTCFullYear() === ANIO && hoy.getUTCMonth() === M;   // «hoy» ya viene en hora de México: se lee en UTC (1-ene: de 12 a 6 am restaba dos veces y el mes cerrado salía con «falta 1 día»)
    const hab = mesRV === M ? num(RV(8)[4]) || habiles(ANIO, M) : habiles(ANIO, M);
    const trans = enMes ? (ayer.getUTCMonth() === M ? habiles(ANIO, M, ayer.getUTCDate()) : 0) : hab;
    const fecha = enMes ? new Date(Date.UTC(ANIO, M, hoy.getUTCDate())) : new Date(Date.UTC(ANIO, M + 1, 0));
    const rvrow = (R) => ({ n: txt(R[2]).replace(/\b\w+/g, (w) => w.charAt(0).toUpperCase() + w.slice(1).toLowerCase()), ant: num(R[3]), p: num(R[4]), teo: num(R[5]), r: num(R[6]), uant: num(R[12]), up: num(R[13]), uteo: num(R[14]), ur: num(R[15]) });
    const sumaReal = (k, f) => pl[k][f].r.slice(0, M + 1).reduce((s, x) => s + x, 0);
    // venta solo de motos del mes por sucursal (para el precio promedio; lo de Magy va en Institucional)
    const rmK = {}; for (const [k, a, m, ct, , v] of ventas) if (m === M && ct === 0 && v > 0) { const kk = k === "san" && INSTITUCIONAL.test(a) ? "ins" : k; rmK[kk] = r2((rmK[kk] || 0) + v); }
    const ajustarMes = (x) => { const k = NOMBRE[x.n.toLowerCase()]; if (!k) return x; if (ant) { x.ant = r2(ant.pl[k].v.r[M]); x.uant = ant.pl[k].u.r[M]; x.p = ant.tend[k].pi[M]; x.up = ant.tend[k].pu[M]; } x.rm = rmK[k] || 0; x.r = pl[k].v.r[M]; x.ur = pl[k].u.r[M]; x.teo = hab ? x.p * trans / hab : 0; x.uteo = hab ? x.up * trans / hab : 0; return x; };
    const ajustarAcu = (x) => { const k = NOMBRE[x.n.toLowerCase()]; if (!k) return x; if (ant) { const S0 = (a) => r2(a.slice(0, M + 1).reduce((s, y) => s + y, 0)); x.ant = S0(ant.pl[k].v.r); x.uant = S0(ant.pl[k].u.r); x.p = S0(ant.tend[k].pi); x.up = S0(ant.tend[k].pu); } x.r = r2(sumaReal(k, "v")); x.ur = sumaReal(k, "u"); return x; };
    const sumar = (base, xs) => { const o = Object.assign({}, base); for (const f of ["ant", "p", "teo", "r", "uant", "up", "uteo", "ur"]) o[f] = r2(xs.reduce((s, x) => s + x[f], 0)); return o; };
    const mes = [14, 15, 16, 17, 18, 19, 20].map((i) => ajustarMes(rvrow(RV(i)))), offM = ajustarMes(rvrow(RV(23)));
    const acu = [41, 42, 43, 44, 45, 46, 47].map((i) => ajustarAcu(rvrow(RV(i)))), offA = ajustarAcu(rvrow(RV(50)));
    const avance = { fecha: fecha.toISOString().slice(0, 10), habiles: hab, trans, mes: mes.concat([offM]), mes_tot: sumar(rvrow(RV(24)), mes.concat([offM])), acu: acu.concat([offA]), acu_tot: sumar(rvrow(RV(51)), acu.concat([offA])) };

    /* --- tendencia (GRAFICA 2026): presupuesto y 2025 de la hoja; real del estado de resultados --- */
    const g = await L.hoja("GRAFICA " + (ant ? ant.anio : ANIO), 80, 16), ser = (r) => rango(2, 14).map((c) => Math.round(num((g[r - 1] || [])[c])));
    const keys = ["ten", "ler", "atl", "san", "alm", "val", "off", "ins"], r25u = { ten: 62, ler: 64, atl: 60, san: 61, alm: 63, val: 65 }, r25i = { ten: 72, ler: 74, atl: 70, san: 71, alm: 73, val: 75 };
    const realU = (k) => pl[k].u.r.map(Math.round), realI = (k) => pl[k].v.r.map(Math.round);
    const tend = { total: { pu: ser(15), ru: realU("total"), au: ser(67), pi: ser(29), ri: realI("total"), ai: ser(77) } };
    if (ant) { tend.total.au = ant.tend.total.ru; tend.total.ai = ant.tend.total.ri; }
    keys.forEach((k, i) => { tend[k] = { pu: ser(7 + i), pi: ser(21 + i), ru: realU(k), ri: realI(k), au: r25u[k] ? ser(r25u[k]) : Array(12).fill(0), ai: r25i[k] ? ser(r25i[k]) : Array(12).fill(0) }; if (ant) { tend[k].au = ant.tend[k].ru; tend[k].ai = ant.tend[k].ri; } });

    /* v31 (Fer 28-dic): un solo presupuesto de venta en todo el Ejecutivo. La hoja de cada sucursal trae el de enero; el vigente está en GRAFICA (el mismo de REPORTEVENTA).
       Tenancingo dic: 814,868 de la agencia + 444,468 de cambaceo = 1,259,336. Costo, utilidad y gastos no tienen presupuesto nuevo en el maestro: se quedan como están y la pantalla lo dice (pa). */
    pptoVigente(pl, (k, c) => { const i = keys.indexOf(k); return i < 0 ? null : c === "v" ? rango(2, 14).map((j) => r2(num((g[20 + i] || [])[j]))) : ser(7 + i); }, ks);

    /* --- precios (PRECIOS (3)) --- */
    const pr = await L.hoja("PRECIOS (3)", 120, 20), precios = [];
    const hi = pr.findIndex((R) => R && txt(R[1]) === "STATUS");
    for (let i = hi + 1; hi >= 0 && i < pr.length; i++) {
      const R = pr[i]; if (!R || !txt(R[3])) continue;
      precios.push({ s: txt(R[1]), t: txt(R[2]), m: txt(R[3]), costo: num(R[4]), lleno: num(R[8]), pub: num(R[10]), bono: num(R[11]), cont: num(R[13]), mc: num(R[14]), ap: num(R[15]) });
    }

    /* --- hojas originales para el botón Excel: valor, formato, negrita, relleno --- */
    const sheets = {};
    for (const n of HOJAS_XL.map((x) => x.replace(/ 2026$/, " " + (ant ? ant.anio : ANIO)))) {
      const rows = await L.hoja(n, n === "MAXICASH" ? 400 : 260, 60), out = [];
      for (let i = 0; i < Math.min(rows.length, n === "MAXICASH" ? 400 : 260); i++) {
        const R = rows[i] || [], fila = [];
        for (let j = 0; j < Math.min(R.length, 60); j++) {
          const c = R[j]; if (!c || c.v === null || c.v === undefined || c.v === "") { fila.push(null); continue; }
          const x = L.xfs[c.s] || { fmt: "General", b: 0, fill: null };
          let v = c.v; if (typeof v === "number" && esFecha(x.fmt)) v = serial2iso(v);
          if (typeof v === "number" && !isFinite(v)) v = null;
          fila.push([v, x.fmt, x.b, x.fill]);
        }
        while (fila.length && fila[fila.length - 1] === null) fila.pop();
        out.push(fila);
      }
      while (out.length && !out[out.length - 1].length) out.pop();
      // v370: en REPORTEVENTA el encabezado de las motos vendidas del mes trae una fecha vieja («Venta 30 Nov»)
      if (n === "REPORTEVENTA") for (const fila of out) for (const c of fila) if (c && typeof c[0] === "string" && /^\s*venta\s+\d{1,2}\s+[a-z]{3}/i.test(c[0])) c[0] = "REAL UNIDADES";
      sheets[n] = out;
    }
    /* v24 (Fer 26-dic: «si una venta quedó registrada en el RepVentas en un mes y SICAR la trae en otro, se respeta el mes en que la registraron»): cuántas motos hay que sumar o quitar a SICAR
       en el mes abierto para compararlo parejo con el RepVentas. Se busca ticket por ticket; nada se supone. */
    let cqm = null;
    if (vtk) {
      const pm = ANIO * 12 + M; cqm = {};
      for (const k of Object.keys(SICARK)) {
        const sk = SICARK[k], RV0 = motoRV[k] || {}, mv = [];
        for (const [d, t] of vtk[sk] || []) { const m = RV0[String(t).replace(/\D/g, "")]; if (m === undefined) continue; const ms = +String(d).slice(0, 4) * 12 + +String(d).slice(5, 7) - 1; if (ms === m) continue; if (ms === pm) mv.push([t, -1]); else if (m === pm) mv.push([t, 1]); }
        if (mv.length) cqm[sk] = { n: mv.reduce((s, x) => s + x[1], 0), t: mv.map((x) => x[0]) };
      }
    }
    return { app: { last, pl, avance, precios, ventas, pagos, tend, cqm }, sheets, mesAbierto: M, abiertos, sinFolio };
  }

  /* v11 (Fer 15-dic): el Repventas de cada agencia como se ve en Excel (valor, formato, negrita, relleno), sin hojas de precios */
  async function hojasDe(JSZip, u8, maxR, maxC) {
    maxR = maxR || 500; maxC = maxC || 40;
    const L = await abrir(JSZip, u8), sh = {}, ex = { _st: [] }, stK = {};
    const estilo = (s) => { const x = L.xfx[s]; if (!x) return 0; const o = {}; const f = x.f || {};
      if (f.i) o.i = 1; if (f.u) o.u = 1; if (f.sz && f.sz !== 11) o.sz = f.sz; if (f.c && f.c !== "000000") o.c = f.c; if (x.bd && x.bd.some(Boolean)) o.bd = x.bd; if (x.ah && x.ah !== "general") o.ah = x.ah; if (x.av) o.av = x.av; if (x.wr) o.wr = 1; if (x.fill) o.fl = x.fill;
      const k = JSON.stringify(o); if (k === "{}") return 0; if (!stK[k]) { ex._st.push(o); stK[k] = ex._st.length; } return stK[k]; };
    for (const n of Object.keys(L.hojas)) {
      if (/precio/i.test(n)) continue;
      const rows = await L.hoja(n, maxR, maxC), out = [];
      for (let i = 0; i < Math.min(rows.length, maxR); i++) {
        const R = rows[i] || [], fila = [];
        for (let j = 0; j < Math.min(R.length, maxC); j++) {
          const c = R[j]; if (!c) { fila.push(null); continue; }
          const vacia = c.v === null || c.v === undefined || c.v === "", k = estilo(c.s);
          if (vacia && !k) { fila.push(null); continue; }
          const x = L.xfs[c.s] || { fmt: "General", b: 0, fill: null };
          let v = vacia ? null : c.v; if (typeof v === "number" && esFecha(x.fmt)) v = serial2iso(v);
          if (typeof v === "number" && !isFinite(v)) v = null;
          fila.push(k ? [v, x.fmt, x.b, x.fill, k] : [v, x.fmt, x.b, x.fill]);
        }
        while (fila.length && (fila[fila.length - 1] === null || (fila[fila.length - 1][0] === null && !(ex._st[(fila[fila.length - 1][4] || 0) - 1] || {}).bd && !fila[fila.length - 1][3]))) fila.pop();
        out.push(fila);
      }
      while (out.length && !out[out.length - 1].some((c) => c && c[0] !== null)) out.pop();
      if (out.length) { sh[n] = out; try { ex[n] = await L.forma(n); } catch (e) { /* sin forma */ } }
    }
    return { sh, ex };
  }

  /* ---------------- gastos (v24, Fer 27-dic: «que se jalen solos los gastos en la compu de Sergio para el ejecutivo») ----------------
   * gas = lo que manda la compu de Sergio de las 7 hojas BAZ de su Proyecto Novamotos: por hoja, [mes, tipo, rubro, cuántos, importe].
   * Regla de Fer (30-nov): manda la columna Mes, PROPIAS no cuenta y se clasifica por Rubro. Las compras de motos no son gasto (ya están en Costo) ni las devoluciones a clientes.
   * Va solo en el Total: por agencia no se reparte. */
  const sinAc = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toUpperCase().replace(/\s+/g, " ").trim();
  function rubroDe(rubro) {   // null = no es gasto
    const r = sinAc(rubro);
    if (/^(COMPRAS?|PROPIAS?|TRASPASOS?|VENTAS?|INGRESOS?|FONDEOS?|DEVOLUCION(ES)?|REEMBOLSO A? ?CLIENTES?|PRESTAMOS?)$/.test(r)) return null;
    if (/NOMINA|SUELDO|SALARIO|AGUINALDO|FINIQUITO|IMSS|SEGURO SOCIAL|INFONAVIT|^BONOS?\b|COMISION(ES)? VENDEDOR/.test(r)) return ["personal", /IMSS|SEGURO SOCIAL|INFONAVIT/.test(r) ? "IMSS e Infonavit" : "Nómina"];
    if (/FLETE|ENVIO|TRANSPORTE/.test(r)) return ["fletes", "Fletes"];
    if (/^COMISION|^IVA\b|INTERES|CREDITO|XEPELIN|SANTANDER|FINANCIAM/.test(r)) return ["fin", /^COMISION|^IVA\b/.test(r) ? "Comisiones del banco" : "Créditos"];
    if (/^RENTAS?\b/.test(r)) return ["renta", "Renta"];
    if (/^SAG\b/.test(r)) return ["sag", "SAG"];
    const n = { "": "Sin rubro", GASTO: "Gastos", GESTORIAS: "Gestoría", GESTORIA: "Gestoría", SERVICIOS: "Servicios", SERVICIO: "Servicios" }[r];
    return ["serv", n || (r.length <= 4 ? r : r.charAt(0) + r.slice(1).toLowerCase())];
  }
  function gastosMes(gas, pref) {   // { total, n, g: { grupo: { nombre: importe } }, fuera: { rubro: importe } }
    const o = { total: 0, n: 0, g: {}, fuera: {} };
    for (const h of Object.keys((gas && gas.hojas) || {})) for (const [mes, tipo, rubro, n, imp] of gas.hojas[h].m || []) {
      if (mes !== pref || !/^EGRESOS?$/.test(sinAc(tipo))) continue;
      const c = rubroDe(rubro), v = -(+imp || 0); if (!c) { const f = sinAc(rubro); o.fuera[f] = r2((o.fuera[f] || 0) + v); continue; }
      const g = (o.g[c[0]] = o.g[c[0]] || {}); g[c[1]] = r2((g[c[1]] || 0) + v); o.total = r2(o.total + v); o.n += +n || 0;
    }
    return o;
  }
  function gastosHasta(gas) { const f = Object.keys((gas && gas.hojas) || {}).map((h) => gas.hojas[h].hasta || "").filter(Boolean).sort(); return f[f.length - 1] || ""; }
  function ponGastos(app, gas) {   // solo el mes abierto; los meses cerrados se quedan como los capturó Sergio en su estado de resultados
    const M = app.last, T = app.pl && app.pl.total, x = gastosMes(gas, ANIO + "-" + ("0" + (M + 1)).slice(-2)); if (!T || !x.n) return null;
    for (const gr of T.groups) {
      const y = x.g[gr.k] || {}; let s = 0; gr.d.forEach((d) => { d.r[M] = 0; });
      for (const n of Object.keys(y)) { s += y[n]; const ya = gr.d.find((d) => sinAc(d.n) === sinAc(n)); if (ya) { ya.r[M] = y[n]; continue; } const r = Array(12).fill(0); r[M] = y[n]; gr.d.push({ n, p: Array(12).fill(0), r }); }
      gr.r[M] = r2(s);
    }
    T.g.r[M] = x.total; T.ua.r[M] = r2(T.ub.r[M] - x.total);
    app.gas = { hasta: gastosHasta(gas), guardado: gas.guardado || "", total: x.total, g: x.g, fuera: x.fuera };
    return app.gas;
  }

  /* ---------------- armar y cifrar ---------------- */
  const json = (o) => JSON.stringify(o).replace(/<\//g, "<\\/");
  // v464: el Ejecutivo ya no lleva precios (lo ve Sergio): ni la lista ni la hoja «PRECIOS (3)»
  const sinPrecios = (app, sheets) => { const a = Object.assign({}, app), s = Object.assign({}, sheets); delete a.precios; delete s["PRECIOS (3)"]; return [a, s]; };
  const armar = (plantilla, app, sheets) => { const [a, s] = sinPrecios(app, sheets); return plantilla.replace("__APP__", () => json(a)).replace("__SHEETS__", () => json(s)); };
  async function llave(pw, salt) {
    const limpio = String(pw || "").toLowerCase().replace(/[^a-z0-9]/g, "");
    const base = await crypto.subtle.importKey("raw", new TextEncoder().encode(limpio), "PBKDF2", false, ["deriveKey"]);
    return crypto.subtle.deriveKey({ name: "PBKDF2", salt, iterations: 600000, hash: "SHA-256" }, base, { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
  }
  async function gzip(texto) { const s = new Blob([new TextEncoder().encode(texto)]).stream().pipeThrough(new CompressionStream("gzip")); return new Uint8Array(await new Response(s).arrayBuffer()); }
  async function gunzip(u8) { const s = new Blob([u8]).stream().pipeThrough(new DecompressionStream("gzip")); return new Response(s).text(); }
  async function cifrar(key, salt, html) {
    const iv = crypto.getRandomValues(new Uint8Array(12)), ct = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, await gzip(html)));
    const out = new Uint8Array(16 + 12 + ct.length); out.set(salt, 0); out.set(iv, 16); out.set(ct, 28); return out;
  }
  async function descifrar(key, buf) { const b = new Uint8Array(buf); return gunzip(new Uint8Array(await crypto.subtle.decrypt({ name: "AES-GCM", iv: b.slice(16, 28) }, key, b.slice(28)))); }

  /* ---------------- ranking de agencias (sin cifrar: solo venta del mes, para el botón Ranking del CRM) ---------------- */
  function ranking(app) {
    const a = app && app.avance; if (!a || !a.mes) return null;
    const R = (x) => Math.round((Number(x) || 0) * 100) / 100;   // con centavos: el reporte suma sin redondear
    return { v: 1, at: Date.now(), fecha: a.fecha, hab: a.habiles, trans: a.trans,
      rows: a.mes.map((x) => ({ n: x.n, rm: R(x.rm), ant: R(x.ant), p: R(x.p), teo: R(x.teo), r: R(x.r), uant: R(x.uant), up: R(x.up), uteo: Math.round((Number(x.uteo) || 0) * 10) / 10, ur: R(x.ur) })) };
  }

  const api = { generar, armar, llave, cifrar, descifrar, habiles, ranking, hojasDe, gastosMes, ponGastos, pptoVigente };
  if (typeof module !== "undefined" && module.exports) module.exports = api; else root.EJEC = api;
})(typeof window !== "undefined" ? window : globalThis);
