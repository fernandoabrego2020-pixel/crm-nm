/* Tramitar reporte Novamotos · un solo archivo: core (lectura de SICAR) + motor (REPVENTAS) + pantalla. Sin datos de clientes. */
/* Sistema Novamotos v1 — motor (sucursal Lerma).
 * De los exportes de SICAR a: movimientos explicados, estado de resultados, cobros por ticket, banco e inventario.
 * Corre en el navegador (window.NM) y en Node (module.exports) para poder probarlo.
 * Todas las reglas están en la sección REGLAS: si cambia una regla, se cambia solo ahí. */
(function (root) {
"use strict";

/* ============================== REGLAS (una sola vez, aquí) ============================== */
const TRASPASO = "Traspaso a sucursal", REGALO = "Regalo / obsequio", NCRED = "Nota de crédito";
const GESTORIA = "Gestoría de placas", VENTA = "Venta";
const REVISAR_COSTO = "Venta a costo (revisar)", REVISAR_CERO = "Ticket en cero (revisar)";
const GESTORIA_PARES = [[500, 200], [250, 100]];            // (venta, costo) que SICAR registra en gestoría
const NO_COBRABLES = new Set([TRASPASO, REGALO]);
const TIPOS_NO_COBRO = new Set(["NOTA DE CREDITO", "REGALO", "TRASPASO", "CANCELADO"]); // renglones de Pagos que no son dinero
const DERECHOS_GESTORIA = 1361;   // lo que se paga al gobierno por el trámite de placas; no es venta ni costo

const WB = "(?![\\p{L}\\p{N}_])", WBS = "(?<![\\p{L}\\p{N}_])";   // \b que entiende acentos
const BANCO_REGLAS = [   // [regex sobre el concepto, clase, rubros capturados que se consideran de acuerdo]
  [/DEPOSITO (EN|DE) EFECTIVO/u, "Ingreso · venta en efectivo", ["VENTA"]],
  [/LIQUIDACION AFILIACION/u, "Ingreso · venta con tarjeta", ["VENTA"]],
  [/ABONO APLICACI|ABONO IVA DE TASA/u, "Reverso de comisión", ["COMISION", "OTROS", "VENTA"]],
  [/COBRO (POR )?APLICACI[OÓ]N (DE )?TASA|COBRO IVA DE TASA/u, "Gasto · comisión de terminal", ["COMISION"]],
  [new RegExp("CARGO DEVOLUCIONES|^DEV" + WB + "|DEVOLUCION", "u"), "Devolución", ["DEVOLUCION"]],
  [/^PROPIAS|^TRASPASO \d{10,}/u, "Retiro del dueño / traspaso propio", ["PROPIAS"]],
  [/TRANSPORTE|FLETE/u, "Gasto · transporte", ["TRANSPORTES"]],
  [/^MECANICO/u, "Gasto · mecánico", ["MECANICO"]],
  [/^SISTEMAS/u, "Gasto · sistemas", ["SISTEMAS"]],
  [/EVENTO/u, "Gasto · eventos", ["EVENTO", "PUBLICIDAD"]],
  [/REMODEL/u, "Gasto · remodelación", ["REMODELACION"]],
  [new RegExp(WBS + "PED" + WB + "|PEDIDO|REFAC|REAFCC", "u"), "Compra de mercancía / refacciones", ["COMPRA", "COMPRAS"]],
  [/^GASTO/u, "Gasto · operación", ["GASTOS", "OTROS"]],
  [/TRANSFERENCIA INTERBANCARIA/u, "Ingreso · transferencia de cliente", ["VENTA"]],
  [new RegExp("^(MOTO|TRAMITES MOTO|ENGANCHE|PAGO|ANTICIPO)" + WB, "u"), "Ingreso · cobro de cliente (concepto capturado)", ["VENTA"]],
];

function clasificar(r) {
  const cli = String(r.cliente ?? "nan").toUpperCase();
  if (r.doc === "Notas de Crédito") return [NCRED, "Documento NC de SICAR: resta de ventas y de costo."];
  if (cli.startsWith("NOVAMOTOS") || /^(SUCURSAL |NOVAMOTOS )?(LERMA|TENANCINGO|SANTIAGO( TIANGUISTENCO)?|VALLE( DE BRAVO)?|ATLACOMULCO|ALMOLOYA( DE JUAREZ)?|AODES)$/.test(cli.trim())) return [TRASPASO, "Venta a otra sucursal con utilidad 0: sale del estado de resultados, solo mueve inventario."];
  if (cli.includes("REGALO") || cli.includes("OBSEQUIO")) return [REGALO, "Salida de inventario sin venta: el costo es gasto de promoción."];
  if (GESTORIA_PARES.some(([v, c]) => Math.abs(r.venta - v) < .5 && Math.abs(r.costo - c) < .5))
    return [GESTORIA, "Trámite de placas: ingreso 500 / costo 200 (los 1,361 del gobierno no pasan por ventas)."];
  if (r.venta <= 0) return [REVISAR_CERO, "Ticket sin venta: confirmar si fue cancelación o captura."];
  if (Math.abs(r.utilidad) < .01) return [REVISAR_COSTO, "Venta a costo y sin ser traspaso ni regalo: revisar (posible error o robo)."];
  return [VENTA, "Venta registrada en SICAR."];
}

function clasificarBanco(concepto, importe) {
  const c = String(concepto ?? "None").toUpperCase().trim();
  for (const [rx, clase, ok] of BANCO_REGLAS) if (rx.test(c)) return [clase, ok];
  if (/^\d{20,}$/.test(c) && [1361, 822, 941].includes(Math.round(Math.abs(importe)))) return ["Gasto · gestoría (pago al gobierno)", ["GESTORIA"]];
  return [importe > 0 ? "Ingreso por clasificar" : "Egreso por clasificar", null];
}

/* ============================== utilidades ============================== */
const MS_DIA = 86400000;
function money(s) {
  if (typeof s === "number") return s;
  const t = String(s ?? "").replace(/\$/g, "").replace(/,/g, "").replace(/\s+/g, "").replace(/^\((.*)\)$/, "-$1");   // «-$ 4,950.00» y «($4,950.00)» = negativo
  return t === "" ? NaN : Number(t);
}
function toNum(v) { return typeof v === "number" ? v : (v === null || v === undefined || String(v).trim() === "" ? NaN : Number(String(v).trim())); }
// Las fechas son "ingenuas" (sin zona horaria): se guardan como Date en UTC y se leen siempre con getUTC*.
function serialADate(n) { return new Date(Math.round((n - 25569) * 86400) * 1000); }
function toDate(v) {
  if (v === null || v === undefined || v === "") return null;
  if (v instanceof Date) return isNaN(v) ? null : v;
  if (typeof v === "number") return v > 20000 && v < 100000 ? serialADate(v) : null;
  const t = String(v).trim(); let m;
  if ((m = t.match(/^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?/)))
    return new Date(Date.UTC(+m[1], +m[2] - 1, +m[3], +(m[4] || 0), +(m[5] || 0), +(m[6] || 0)));
  if ((m = t.match(/^(\d{2})[-/](\d{2})[-/](\d{4})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?/)))   // El libro mezcla 'AAAA-MM-DD' y 'DD-MM-AAAA' como texto
    return new Date(Date.UTC(+m[3], +m[2] - 1, +m[1], +(m[4] || 0), +(m[5] || 0), +(m[6] || 0)));
  return null;
}
const p2 = (n) => String(n).padStart(2, "0");
const fmtDia = (d) => `${d.getUTCFullYear()}-${p2(d.getUTCMonth() + 1)}-${p2(d.getUTCDate())}`;
const fmtMes = (d) => `${d.getUTCFullYear()}-${p2(d.getUTCMonth() + 1)}`;
const fmt0 = (x) => Math.round(x).toLocaleString("en-US");
const fin = (x) => (Number.isFinite(x) ? x : 0);
const celda = (r, i) => { const v = r[i]; return v === undefined || v === "" ? null : v; };

/* ============================== lectores ============================== */
// rows = hoja como arreglo de arreglos, empezando en A1 (la fila 1 de Excel es rows[0])
function leerUtilidad(rows) {
  // columnas por encabezado: «Detalle = No» y «Detalle = Sí» las acomodan distinto
  const C = { fecha: 3, folio: 4, cliente: 6, ff: 12, ven: 15, com: 20, uti: 24 };
  for (let i = 0; i < Math.min(rows.length, 15); i++) {
    const r = rows[i] || []; if (celda(r, 0) !== "Documento") continue;
    const en = (t) => r.findIndex((v) => typeof v === "string" && v.trim().toLowerCase() === t);
    const m = { fecha: en("fecha"), folio: en("folio"), cliente: en("cliente"), ff: en("folio f."), ven: en("total ven."), com: en("total com."), uti: en("utilidad") };
    for (const k in m) if (m[k] >= 0) C[k] = m[k];
    break;
  }
  const out = []; let tot = {}, ult = null;
  for (let i = 5; i < rows.length; i++) {            // el reporte arranca en el renglón 6
    const r = rows[i] || [];
    const A = celda(r, 0);
    if (["Tickets", "Notas de Crédito", "Remisiones", "Factura CFDI"].includes(A) && celda(r, C.ven) !== null) {
      const fecha = toDate(celda(r, C.fecha));
      ult = null;
      if (fecha) { ult = { doc: A, fecha, folio: celda(r, C.folio), cliente: celda(r, C.cliente), folio_f: celda(r, C.ff),
                            venta: money(celda(r, C.ven)), costo: money(celda(r, C.com)), utilidad: money(celda(r, C.uti)), items: [] }; out.push(ult); }
      continue;
    }
    // renglón de detalle: cantidad, clave y descripción del artículo del documento de arriba
    if (ult && A === null && celda(r, C.ven) !== null) {
      const antes = []; for (let c = 1; c < C.ven; c++) { const v = celda(r, c); if (v !== null) antes.push(v); }
      const q = antes.find((v) => typeof v === "number"), txt = antes.filter((v) => v !== q).map((v) => String(v).trim()).filter(Boolean);
      if (txt.some((t) => /^total/i.test(t))) { ult = null; continue; }
      if (txt.length) ult.items.push({ cant: q ?? 1, cod: txt.length > 1 ? txt[0] : null, desc: txt[txt.length - 1], venta: money(celda(r, C.ven)), costo: money(celda(r, C.com)) });
      continue;
    }
    if (A !== null) ult = null;
    if (r.some((v) => v === "TOTALES")) {
      const n = (rows[i + 2] || []).filter((v) => v !== null && v !== undefined && v !== "").map(money).filter((x) => x !== null && !isNaN(x));
      if (n.length >= 3) tot = { venta: n[0], costo: n[1], utilidad: n[2] };
    }
  }
  out.forEach((r, k) => (r._k = k));
  out.sort((a, b) => a.fecha - b.fecha || a._k - b._k);     // orden estable por fecha
  for (const r of out) { [r.clase, r.explicacion] = clasificar(r); r.mes = fmtMes(r.fecha); r.nc_ticket = null; r.nc_aplicada = 0; }
  return { df: out, tot };
}

// Liga cada NC a su ticket: mismo cliente, ticket de hasta 90 días antes (o 7 después), venta >= NC.
function ligarNC(df) {
  const tk = df.filter((r) => r.doc === "Tickets");
  const key = (x) => String(x ?? "nan").toUpperCase().trim();
  // NC cancelada: el export de SICAR la lista dos veces (en positivo y en negativo); las dos se anulan y no se ligan
  const ncs = df.filter((r) => r.doc === "Notas de Crédito");
  for (const m of ncs) {
    if (!(m.venta < 0) || m.cancelada) continue;
    const p = ncs.find((x) => !x.cancelada && x !== m && x.venta > 0 && String(x.folio) === String(m.folio) && Math.abs(x.venta + m.venta) < 0.5);
    m.cancelada = true; if (p) p.cancelada = true;
  }
  for (const n of ncs.filter((r) => !r.cancelada)) {
    const c = tk.filter((t) => key(t.cliente) === key(n.cliente) && t.fecha <= n.fecha.getTime() + 7 * MS_DIA
                              && t.fecha >= n.fecha.getTime() - 90 * MS_DIA && t.venta >= n.venta - .5);
    if (c.length) {
      let k = c[0], mejor = Math.abs(c[0].fecha - n.fecha);
      for (const t of c) { const d = Math.abs(t.fecha - n.fecha); if (d < mejor) { mejor = d; k = t; } }
      n.nc_ticket = toNum(k.folio); k.nc_aplicada += n.venta;
    }
  }
  return df;
}

// «Utilidades por Ingresos»: cómo se cobró cada ticket (EF efectivo, TA tarjeta, TR transferencia, CH financiera, VA vale/nota de crédito).
// Regresa Map folio → [{ fp, monto }] ya neto de cancelaciones (VENX).
function leerIngresos(rows) {
  const C = { monto: 0, fp: 4, mov: 6, doc: 14, folio: 15 };
  for (let i = 0; i < Math.min(rows.length, 15); i++) {
    const r = rows[i] || []; if (celda(r, 0) !== "Entrada") continue;
    const en = (t) => r.findIndex((v) => typeof v === "string" && v.trim().toLowerCase() === t);
    const m = { fp: en("fp"), mov: en("mov"), doc: en("doc ori"), folio: en("folio") };
    for (const k in m) if (m[k] >= 0) C[k] = m[k];
    break;
  }
  const res = new Map();
  for (const r of rows) {
    if (!r) continue;
    const mov = celda(r, C.mov), doc = celda(r, C.doc), fp = celda(r, C.fp), folio = celda(r, C.folio);
    if (!/^VENX?$/.test(String(mov)) || doc !== "TIC" || !fp || folio === null) continue;
    const monto = money(celda(r, C.monto)); if (!Number.isFinite(monto)) continue;
    const k = String(folio).trim(); if (!res.has(k)) res.set(k, []);
    const l = res.get(k), e = l.find((x) => x.fp === fp); if (e) e.monto += monto; else l.push({ fp: String(fp).trim(), monto });
  }
  for (const [k, l] of res) { const v = l.filter((x) => Math.abs(x.monto) > 0.5).map((x) => ({ fp: x.fp, monto: Math.round(x.monto * 100) / 100 })); if (v.length) res.set(k, v); else res.delete(k); }
  return res;
}

// Orden de servicio (Word): texto de cada celda de las tablas de word/document.xml
function leerOrden(xml) {
  const des = (t) => t.replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'");
  const celdas = (xml.match(/<w:tc>[\s\S]*?<\/w:tc>/g) || []).map((tc) => des((tc.match(/<w:t(?:\s[^>]*)?>[^<]*<\/w:t>/g) || []).map((t) => t.replace(/<[^>]+>/g, "")).join("")).replace(/\s+/g, " ").trim());
  const campo = (et) => { const c = celdas.find((x) => new RegExp("^" + et + "\\s*:", "i").test(x)); return c ? c.replace(/^[^:]*:\s*/, "").trim() : ""; };
  const fecha = (t) => { const m = String(t).match(/(\d{1,2})\/(\d{1,2})\/(\d{2,4})/); if (!m) return null; const y = +m[3] < 100 ? 2000 + +m[3] : +m[3]; return new Date(Date.UTC(y, +m[2] - 1, +m[1])); };
  const trabajos = []; const i0 = celdas.findIndex((x) => /^importe$/i.test(x));
  if (i0 >= 0) for (let i = i0 + 1; i + 3 < celdas.length; i += 4) { const [q, d, , imp] = celdas.slice(i, i + 4); if (/^total$/i.test(d) || /^total$/i.test(celdas[i + 2])) break; if (d) trabajos.push({ cant: Number(q) || 1, desc: d.replace(/\b(\d)D0\b/gi, "$1DO").trim(), importe: money(imp) }); }
  const ti = celdas.findIndex((x) => /^total$/i.test(x));
  const tel = campo("tel[eé]fono").replace(/\D/g, "");
  return { nombre: campo("nombre").toUpperCase(), tel: tel.length >= 10 ? tel.slice(-10) : "", modelo: campo("modelo"), color: campo("color"), km: campo("kilometraje"),
    serie: celdas.find((x) => /^\d{3,4}[A-Z][A-Z0-9 .-]+$/i.test(x)) || "", ingreso: fecha(campo("ingreso")), salida: fecha(campo("salida")),
    trabajos, total: ti >= 0 ? money(celdas[ti + 1]) : NaN };
}

// Liga cada NC a su ticket: mismo cliente, ticket de hasta 90 días antes (o 7 después), venta >= NC.
function ligarNC(df) {
  const tk = df.filter((r) => r.doc === "Tickets");
  const key = (x) => String(x ?? "nan").toUpperCase().trim();
  // NC cancelada: el export de SICAR la lista dos veces (en positivo y en negativo); las dos se anulan y no se ligan
  const ncs = df.filter((r) => r.doc === "Notas de Crédito");
  for (const m of ncs) {
    if (!(m.venta < 0) || m.cancelada) continue;
    const p = ncs.find((x) => !x.cancelada && x !== m && x.venta > 0 && String(x.folio) === String(m.folio) && Math.abs(x.venta + m.venta) < 0.5);
    m.cancelada = true; if (p) p.cancelada = true;
  }
  for (const n of ncs.filter((r) => !r.cancelada)) {
    const c = tk.filter((t) => key(t.cliente) === key(n.cliente) && t.fecha <= n.fecha.getTime() + 7 * MS_DIA
                              && t.fecha >= n.fecha.getTime() - 90 * MS_DIA && t.venta >= n.venta - .5);
    if (c.length) {
      let k = c[0], mejor = Math.abs(c[0].fecha - n.fecha);
      for (const t of c) { const d = Math.abs(t.fecha - n.fecha); if (d < mejor) { mejor = d; k = t; } }
      n.nc_ticket = toNum(k.folio); k.nc_aplicada += n.venta;
    }
  }
  return df;
}

// rows = arreglo de objetos con los encabezados del catálogo (articulosExportados)
function leerCatalogo(rows) {
  const s = (v) => (v === null || v === undefined ? "" : String(v));
  const inv = [];
  for (const a of rows) {
    const ex = fin(toNum(a["EXIST."])), pc = fin(toNum(a["PRECIO COMPRA"]));
    if (!(ex > 0)) continue;
    const dep = s(a["DEPARTAMENTO"]), cat = s(a["CATEGORIA"]);
    let alerta = "";
    if (dep.toUpperCase() === "SERVICIOS") alerta = "Servicio con existencia: no es inventario";
    else if (dep.toUpperCase() === "SIN DEFINIR" || cat.toUpperCase() === "SIN DEFINIR") alerta = "Sin clasificar";
    inv.push({ CLAVE: s(a["CLAVE"]), DESCRIPCION: s(a["DESCRIPCION"]), DEPARTAMENTO: dep, CATEGORIA: cat, EXIST: ex, PRECIO: pc, alerta });
  }
  return inv;
}

// LER Pagos: renglón 12 en adelante; folio = col G, cobrado = col C, tipo = col D
function leerCobros(rows) {
  const out = [];
  for (let i = 11; i < rows.length; i++) {
    const r = rows[i] || [];
    const folio = toNum(r[6]), cob = toNum(r[2]);
    if (Number.isFinite(folio) && Number.isFinite(cob)) out.push({ folio: Math.trunc(folio), cobrado: cob, tipo: String(r[3] ?? "None").trim().toUpperCase(), fecha: toDate(r[0]) });
  }
  return out;
}

// LER BAZ: renglón 6 en adelante; op = B, rubro = D, fecha = E, concepto = G, importe = I
function leerBanco(rows, anio) {
  const out = [];
  for (let i = 5; i < rows.length; i++) {
    const r = rows[i] || [];
    const f = toDate(r[4]), imp = toNum(r[8]);
    if (f && (anio === null || f.getUTCFullYear() === anio) && Number.isFinite(imp)) {
      const [clase, ok] = clasificarBanco(r[6], imp);
      const rubro = String(r[3] ?? "None").trim().toUpperCase();
      out.push({ op: r[1], fecha: f, concepto: r[6], importe: imp, clase, rubro, coincide: ok === null ? "—" : (ok.includes(rubro) ? "Sí" : "No") });
    }
  }
  return out;
}

/* ============================== cálculo (lo que luego se escribe como fórmula) ============================== */
function calcular(df, tot, inv, cobros, banco, anio) {
  const conLibro = cobros !== null && banco !== null;
  cobros = cobros || []; banco = banco || [];
  const tickets = df.filter((r) => r.doc === "Tickets");
  const ty = tickets.filter((r) => r.fecha.getUTCFullYear() === anio);
  // cobros por folio
  const cob = cobros.filter((c) => !TIPOS_NO_COBRO.has(c.tipo));
  const porFolio = new Map(), bonoFolio = new Map(), medios = new Map();
  for (const c of cob) {
    porFolio.set(c.folio, (porFolio.get(c.folio) || 0) + c.cobrado);
    if (c.tipo.startsWith("BONO")) bonoFolio.set(c.folio, (bonoFolio.get(c.folio) || 0) + c.cobrado);
    if (!medios.has(c.folio)) medios.set(c.folio, new Map());
    const m = medios.get(c.folio); m.set(c.tipo, (m.get(c.tipo) || 0) + c.cobrado);
  }
  // Un BONO (p. ej. de Maxikash) es dinero cobrado; salvo cuando es la propia nota de crédito del ticket (mismo monto):
  // ahí el libro lo anota como "BONO" y SICAR como NC, y contarlo dos veces inflaría el cobro.
  const cobradoDe = (f, nc) => (porFolio.get(f) || 0) - Math.min(bonoFolio.get(f) || 0, nc);
  const textoMedios = (f) => medios.has(f) ? [...medios.get(f).entries()].sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0)).map(([t, v]) => `${t} ${fmt0(v)}`).join(" + ") : "";
  const filasCobro = !conLibro ? [] : ty.map((r) => {
    const f = Math.trunc(toNum(r.folio)), neta = r.venta - r.nc_aplicada, h = cobradoDe(f, r.nc_aplicada);
    const gob = (r.clase === GESTORIA && Math.abs(neta - h + DERECHOS_GESTORIA) < 1.5) ? DERECHOS_GESTORIA : 0;
    const dif = neta - h + gob;
    const estado = NO_COBRABLES.has(r.clase) ? "No requiere cobro"
      : Math.abs(dif) <= 1 ? (gob > 0 ? "Cuadra (incluye derechos del gobierno)" : "Cuadra") : (dif > 0 ? "Saldo por cobrar" : "Cobrado de más");
    return { r, f, neta, h, gob, dif, estado, medios: textoMedios(f) };
  });
  // excepciones
  const ex = [];
  const todosFolios = new Set(tickets.map((t) => toNum(t.folio)).filter(Number.isFinite).map(Math.trunc));
  const folAnio = ty.map((t) => toNum(t.folio)).filter(Number.isFinite);
  if (folAnio.length) {
    const mn = Math.trunc(Math.min(...folAnio)), mx = Math.trunc(Math.max(...folAnio));
    for (let f = mn; f <= mx; f++) if (!todosFolios.has(f))
      ex.push(["Folio sin ticket en SICAR (cancelado)", `Folio ${f}`, "El libro debe explicarlo como cancelación; confirmar con el CFDI si hubo factura.", null]);
  }
  for (const r of df) if ((r.clase === REVISAR_COSTO || r.clase === REVISAR_CERO) && r.fecha.getUTCFullYear() === anio)
    ex.push([r.clase, `Folio ${r.folio}`, `${r.cliente} — ${fmtDia(r.fecha)}`, r.venta]);
  for (const r of df) if (r.doc === "Notas de Crédito" && r.nc_ticket === null && !r.cancelada)
    ex.push(["NC sin ticket ligado", String(r.folio_f ?? ""), `${r.cliente} — ${fmtDia(r.fecha)}: no se halló ticket del mismo cliente en 90 días`, r.venta]);
  for (const r of inv) if (r.alerta) ex.push(["Inventario: " + r.alerta.toLowerCase(), r.CLAVE.slice(0, 22), r.DESCRIPCION, r.EXIST * r.PRECIO]);
  for (const x of filasCobro) {
    if (NO_COBRABLES.has(x.r.clase) || Math.abs(x.dif) <= 1) continue;
    ex.push(["Cobro: " + (x.dif > 0 ? "saldo por cobrar" : "cobrado de más"), `Folio ${x.f}`,
             `${x.r.cliente} — ${x.r.clase} — venta neta ${fmt0(x.neta)}, cobrado ${fmt0(x.h)}; ${x.medios || "sin cobros capturados"}`, x.dif]);
  }
  for (const b of banco) if (b.clase.includes("por clasificar")) ex.push(["Banco por clasificar", `Op ${b.op}`, `${fmtDia(b.fecha)} ${b.concepto}`, b.importe]);
  return { filasCobro, ex };
}

/* ============================== libro de salida (ExcelJS) ============================== */
const MONEY = "#,##0.00;(#,##0.00);-", PCT = "0.0%;(0.0%);-";
const colL = (n) => { let s = ""; while (n > 0) { const m = (n - 1) % 26; s = String.fromCharCode(65 + m) + s; n = Math.floor((n - 1) / 26); } return s; };

function construir(ExcelJS, df, tot, inv, cobros, banco, anio) {
  const wb = new ExcelJS.Workbook();
  wb.creator = "Sistema Novamotos v1"; wb.calcProperties = { fullCalcOnLoad: true };
  const A = (o) => ({ name: "Arial", size: 10, ...o });
  const BASE = A({}), BLUE = A({ color: { argb: "FF0000FF" } }), BOLD = A({ bold: true }), SMALL = A({ size: 9, italic: true });
  const HF = A({ bold: true, color: { argb: "FFFFFFFF" } });
  const put = (ws, r, c, v, o = {}) => {
    const cell = ws.getCell(r, c);
    if (o.f) cell.value = { formula: o.f, result: v };
    else if (v !== null && v !== undefined && !(typeof v === "number" && Number.isNaN(v))) cell.value = v;
    cell.font = o.font || BASE; if (o.fmt) cell.numFmt = o.fmt; return cell;
  };
  const encabezado = (ws, fila, titulos, anchos) => {
    titulos.forEach((t, j) => { const c = ws.getCell(fila, j + 1); c.value = t; c.font = HF; c.fill = { type: "pattern", pattern: "solid", fgColor: { argb: "FF1F3864" } }; c.alignment = { wrapText: true, vertical: "middle" }; });
    if (anchos) anchos.forEach((w, j) => (ws.getColumn(j + 1).width = w));
    ws.views = [{ state: "frozen", ySplit: fila }];
  };
  const conLibro = cobros !== null && banco !== null;
  const { filasCobro, ex } = calcular(df, tot, inv, cobros, banco, anio);

  // ---- LEEME
  let ws = wb.addWorksheet("LEEME");
  const texto = [
    ["Sistema Novamotos v1 — sucursal Lerma", BOLD],
    ["Entra: exportes de SICAR. Sale: cada movimiento explicado, estado de resultados, cobros por ticket, banco e inventario.", BASE], ["", BASE],
    ["INPUT", BOLD],
    ["1. Utilidad (Reportes > Utilidades por ventas, periodo desde 2023-01-01, Detalle = Sí).", BASE],
    ["2. articulosExportados (Procesos > Exportar, con y sin existencias).", BASE],
    ["3. Provisional: cobros y banco salen de las hojas LER Pagos y LER BAZ del libro PROYECTO NOVAMOTOS hasta tener el exporte de Tickets (F. Pago) y el estado de cuenta.", BASE], ["", BASE],
    ["REGLAS (una sola vez, al inicio del código de la página)", BOLD],
    ["Folio: cada ticket de SICAR existe una vez; los huecos de folio son tickets cancelados y salen en Excepciones.", BASE],
    ["Nota de crédito: documento de SICAR; resta de ventas y costo y se liga al ticket por cliente, fecha y monto.", BASE],
    ["Traspaso: cliente 'NOVAMOTOS <sucursal>' con utilidad 0 → fuera del estado de resultados (solo inventario).", BASE],
    ["Regalo/obsequio: cliente 'REGALO OBSEQUIO' → venta 0 y su costo es gasto de promoción.", BASE],
    ["Gestoría: tickets de 500/200 (250/100) → ingreso 500, costo 200; los 1,361 del gobierno no son venta ni costo.", BASE],
    ["Cobros: lo cobrado en cada ticket debe igualar venta menos NC (en gestoría se descuentan los $1,361 del gobierno; un BONO cuenta como cobro, salvo que sea la propia NC); diferencias de $1 o menos se toman como redondeo; si no, queda 'Saldo por cobrar' o 'Cobrado de más'.", BASE],
    ["Banco: el concepto del movimiento decide su clase (depósito, liquidación de tarjeta, comisión, devolución, propias, gasto).", BASE], ["", BASE],
    ["LÍMITES DE ESTA VERSIÓN", BOLD],
    ["Solo Lerma. Sin Detalle = Sí en el Utilidad no se separa moto / accesorio / servicio. Los medios de pago finos (Maxikash, Atrato…) siguen viniendo del libro.", BASE],
    ["Celdas en azul = dato capturado del reporte de SICAR; en negro = fórmula.", BASE],
  ];
  texto.forEach(([t, f], i) => put(ws, i + 1, 1, t, { font: f }));
  ws.getColumn(1).width = 140;

  // ---- Movimientos
  ws = wb.addWorksheet("Movimientos");
  encabezado(ws, 1, ["Documento", "Fecha", "Mes", "Folio", "Cliente", "Folio factura", "Venta c/IVA (SICAR)", "Costo (SICAR)", "Utilidad (SICAR)", "Clase",
                     "Venta para ER", "Costo para ER", "Gasto promoción", "Traspaso al costo", "NC aplicada al ticket", "Explicación"],
             [16, 17, 9, 9, 34, 12, 15, 15, 15, 24, 15, 15, 14, 14, 12, 70]);
  const mov = df.map((r, i) => {
    const x = i + 2, fuera = r.clase === TRASPASO || r.clase === REGALO, nc = r.doc === "Notas de Crédito";
    const K = fuera ? 0 : (nc ? -fin(r.venta) : fin(r.venta)), L = fuera ? 0 : (nc ? -fin(r.costo) : fin(r.costo));
    const M = r.clase === REGALO ? fin(r.costo) : 0, N = r.clase === TRASPASO ? fin(r.costo) : 0;
    [r.doc, r.fecha, r.mes, r.folio, r.cliente, r.folio_f].forEach((v, j) => put(ws, x, j + 1, v));
    ws.getCell(x, 2).numFmt = "yyyy-mm-dd hh:mm";
    put(ws, x, 7, r.venta, { font: BLUE, fmt: MONEY }); put(ws, x, 8, r.costo, { font: BLUE, fmt: MONEY }); put(ws, x, 9, r.utilidad, { font: BLUE, fmt: MONEY });
    put(ws, x, 10, r.clase);
    put(ws, x, 11, K, { f: `IF(OR(J${x}="${TRASPASO}",J${x}="${REGALO}"),0,IF(A${x}="Notas de Crédito",-G${x},G${x}))`, fmt: MONEY });
    put(ws, x, 12, L, { f: `IF(OR(J${x}="${TRASPASO}",J${x}="${REGALO}"),0,IF(A${x}="Notas de Crédito",-H${x},H${x}))`, fmt: MONEY });
    put(ws, x, 13, M, { f: `IF(J${x}="${REGALO}",H${x},0)`, fmt: MONEY });
    put(ws, x, 14, N, { f: `IF(J${x}="${TRASPASO}",H${x},0)`, fmt: MONEY });
    if (r.nc_ticket !== null) put(ws, x, 15, Math.trunc(r.nc_ticket));
    put(ws, x, 16, r.explicacion);
    return { r, K, L, M, N, nc };
  });
  const last = df.length + 1, rng = (c) => `Movimientos!$${c}$2:$${c}$${last}`;

  // ---- ER mensual
  ws = wb.addWorksheet("ER_mensual");
  put(ws, 1, 1, "Estado de resultados mensual — Lerma (de SICAR)", { font: BOLD });
  encabezado(ws, 3, ["Mes", "Ventas brutas", "Notas de crédito", "Ventas netas", "Costo de venta", "Utilidad bruta", "Margen", "Regalos (gasto promoción)", "Utilidad tras regalos", "Traspasos salientes (memo, al costo)"],
             [10, 16, 16, 16, 16, 16, 9, 18, 18, 20]);
  const meses = [...new Set(df.map((r) => r.mes))].sort(), r0 = 4;
  const T = { B: 0, C: 0, D: 0, E: 0, F: 0, H: 0, I: 0, J: 0 }, er = [];
  meses.forEach((m, k) => {
    const x = r0 + k, mm = mov.filter((o) => o.r.mes === m);
    const B = mm.filter((o) => !o.nc).reduce((s, o) => s + o.K, 0), C = mm.filter((o) => o.nc).reduce((s, o) => s + o.K, 0);
    const E = mm.reduce((s, o) => s + o.L, 0), H = mm.reduce((s, o) => s + o.M, 0), J = mm.reduce((s, o) => s + o.N, 0);
    const D = B + C, F = D - E, G = D === 0 ? 0 : F / D, I = F - H;
    put(ws, x, 1, m);
    put(ws, x, 2, B, { f: `SUMIFS(${rng("K")},${rng("C")},$A${x},${rng("A")},"<>Notas de Crédito")`, fmt: MONEY });
    put(ws, x, 3, C, { f: `SUMIFS(${rng("K")},${rng("C")},$A${x},${rng("A")},"Notas de Crédito")`, fmt: MONEY });
    put(ws, x, 4, D, { f: `B${x}+C${x}`, fmt: MONEY });
    put(ws, x, 5, E, { f: `SUMIFS(${rng("L")},${rng("C")},$A${x})`, fmt: MONEY });
    put(ws, x, 6, F, { f: `D${x}-E${x}`, fmt: MONEY });
    put(ws, x, 7, G, { f: `IF(D${x}=0,0,F${x}/D${x})`, fmt: PCT });
    put(ws, x, 8, H, { f: `SUMIFS(${rng("M")},${rng("C")},$A${x})`, fmt: MONEY });
    put(ws, x, 9, I, { f: `F${x}-H${x}`, fmt: MONEY });
    put(ws, x, 10, J, { f: `SUMIFS(${rng("N")},${rng("C")},$A${x})`, fmt: MONEY });
    T.B += B; T.C += C; T.D += D; T.E += E; T.F += F; T.H += H; T.I += I; T.J += J; er.push({ mes: m, B, C, D, E, F, H, I, J });
  });
  const rl = r0 + meses.length - 1, rt = rl + 1;
  put(ws, rt, 1, "TOTAL", { font: BOLD });
  [[2, "B"], [3, "C"], [4, "D"], [5, "E"], [6, "F"], [8, "H"], [9, "I"], [10, "J"]].forEach(([j, k]) => put(ws, rt, j, T[k], { f: `SUM(${colL(j)}${r0}:${colL(j)}${rl})`, font: BOLD, fmt: MONEY }));
  put(ws, rt, 7, T.D === 0 ? 0 : T.F / T.D, { f: `IF(D${rt}=0,0,F${rt}/D${rt})`, font: BOLD, fmt: PCT });
  const c0 = rt + 3;
  put(ws, c0 - 1, 1, "Cuadre contra los TOTALES del reporte de SICAR", { font: BOLD });
  ["", "Reconstruido", "Reporte SICAR", "Diferencia"].forEach((t, j) => put(ws, c0, j + 1, t, { font: BOLD }));
  const sumG = (col, nc) => df.filter((r) => (r.doc === "Notas de Crédito") === nc).reduce((s, r) => s + fin(r[col]), 0);
  const recV = sumG("venta", false) - sumG("venta", true), recC = sumG("costo", false) - sumG("costo", true), recU = recV - recC;
  const cuadre = [["Ventas", `SUMIFS(${rng("G")},${rng("A")},"<>Notas de Crédito")-SUMIFS(${rng("G")},${rng("A")},"Notas de Crédito")`, recV, tot.venta],
                  ["Costo", `SUMIFS(${rng("H")},${rng("A")},"<>Notas de Crédito")-SUMIFS(${rng("H")},${rng("A")},"Notas de Crédito")`, recC, tot.costo],
                  ["Utilidad", `B${c0 + 1}-B${c0 + 2}`, recU, tot.utilidad]];
  const cuadreRes = [];
  cuadre.forEach(([t, f, rec, sic], k) => {
    const x = c0 + 1 + k; put(ws, x, 1, t); put(ws, x, 2, rec, { f, fmt: MONEY }); put(ws, x, 3, sic, { font: BLUE, fmt: MONEY });
    put(ws, x, 4, rec - sic, { f: `B${x}-C${x}`, fmt: MONEY }); cuadreRes.push({ concepto: t, reconstruido: rec, sicar: sic, diferencia: rec - sic });
  });
  put(ws, c0 + 5, 1, "Fuente del reporte SICAR: renglón TOTALES del archivo Utilidad.", { font: SMALL });

  // ---- Cobros (solo si hay libro)
  let cobrosRes = null, bancoRes = null;
  if (conLibro) {
  ws = wb.addWorksheet(`Cobros_${anio}`);
  put(ws, 1, 1, `Cobros por ticket ${anio} — cobrado (libro, provisional) contra venta de SICAR menos NC`, { font: BOLD });
  encabezado(ws, 3, ["Folio", "Fecha", "Cliente", "Clase", "Venta SICAR", "NC aplicada", "Venta neta", "Cobrado", "Por cuenta del gobierno", "Diferencia", "Estado", "Medios de pago (libro)"],
             [8, 12, 34, 24, 14, 12, 14, 14, 14, 14, 24, 60]);
  filasCobro.forEach((o, k) => {
    const x = 4 + k, r = o.r;
    put(ws, x, 1, o.f); put(ws, x, 2, r.fecha, { fmt: "yyyy-mm-dd" }); put(ws, x, 3, r.cliente); put(ws, x, 4, r.clase);
    put(ws, x, 5, r.venta, { font: BLUE, fmt: MONEY }); put(ws, x, 6, r.nc_aplicada, { font: BLUE, fmt: MONEY });
    put(ws, x, 7, o.neta, { f: `E${x}-F${x}`, fmt: MONEY }); put(ws, x, 8, o.h, { font: BLUE, fmt: MONEY });
    put(ws, x, 9, o.gob, { f: `IF(AND(D${x}="${GESTORIA}",ABS(G${x}-H${x}+$O$12)<1.5),$O$12,0)`, fmt: MONEY });
    put(ws, x, 10, o.dif, { f: `G${x}-H${x}+I${x}`, fmt: MONEY });
    put(ws, x, 11, o.estado, { f: `IF(OR(D${x}="${TRASPASO}",D${x}="${REGALO}"),"No requiere cobro",IF(ABS(J${x})<=1,IF(I${x}>0,"Cuadra (incluye derechos del gobierno)","Cuadra"),IF(J${x}>0,"Saldo por cobrar","Cobrado de más")))` });
    put(ws, x, 12, o.medios);
  });
  const fc = 3 + filasCobro.length, estados = ["Cuadra", "Cuadra (incluye derechos del gobierno)", "Saldo por cobrar", "Cobrado de más", "No requiere cobro"];
  put(ws, 3, 14, "Resumen", { font: BOLD });
  cobrosRes = {};
  estados.forEach((e, k) => { const n = filasCobro.filter((o) => o.estado === e).length; cobrosRes[e] = n; put(ws, 4 + k, 14, e); put(ws, 4 + k, 15, n, { f: `COUNTIF($K$4:$K$${fc},N${4 + k})` }); });
  const sumEstado = (e) => filasCobro.filter((o) => o.estado === e).reduce((s, o) => s + o.dif, 0);
  cobrosRes.saldoPorCobrar = sumEstado("Saldo por cobrar"); cobrosRes.cobradoDeMas = sumEstado("Cobrado de más");
  put(ws, 9, 14, "Saldo por cobrar ($)"); put(ws, 9, 15, cobrosRes.saldoPorCobrar, { f: `SUMIFS($J$4:$J$${fc},$K$4:$K$${fc},"Saldo por cobrar")`, fmt: MONEY });
  put(ws, 10, 14, "Cobrado de más ($)"); put(ws, 10, 15, cobrosRes.cobradoDeMas, { f: `SUMIFS($J$4:$J$${fc},$K$4:$K$${fc},"Cobrado de más")`, fmt: MONEY });
  put(ws, 12, 14, "Derechos de gestoría al gobierno ($)"); put(ws, 12, 15, DERECHOS_GESTORIA, { font: BLUE, fmt: MONEY });
  put(ws, 13, 14, "Dato de Fer (29-nov-2026): de cada $1,861 cobrado, $1,361 es del gobierno.", { font: SMALL });
  ws.getColumn(14).width = 38; ws.getColumn(15).width = 16;

  // ---- Banco
  ws = wb.addWorksheet(`Banco_${anio}`);
  put(ws, 1, 1, `Banco ${anio} — clase por regla contra rubro capturado a mano (provisional, del libro)`, { font: BOLD });
  encabezado(ws, 3, ["Operación", "Fecha", "Concepto", "Importe", "Clase (regla)", "Rubro capturado", "¿Coincide?"], [10, 12, 52, 14, 34, 16, 11]);
  banco.forEach((b, k) => {
    const x = 4 + k; put(ws, x, 1, b.op); put(ws, x, 2, b.fecha, { fmt: "yyyy-mm-dd" }); put(ws, x, 3, b.concepto);
    put(ws, x, 4, b.importe, { font: BLUE, fmt: MONEY }); put(ws, x, 5, b.clase); put(ws, x, 6, b.rubro); put(ws, x, 7, b.coincide);
  });
  const fb = 3 + banco.length, si = banco.filter((b) => b.coincide === "Sí").length, no = banco.filter((b) => b.coincide === "No").length, sin = banco.filter((b) => b.coincide === "—").length;
  put(ws, 3, 9, "Resumen", { font: BOLD });
  put(ws, 4, 9, "Movimientos con regla"); put(ws, 4, 10, si + no, { f: `COUNTIF($G$4:$G$${fb},"Sí")+COUNTIF($G$4:$G$${fb},"No")` });
  put(ws, 5, 9, "Coinciden con el rubro capturado"); put(ws, 5, 10, si, { f: `COUNTIF($G$4:$G$${fb},"Sí")` });
  put(ws, 6, 9, "% de acuerdo"); put(ws, 6, 10, si + no === 0 ? 0 : si / (si + no), { f: "IF(J4=0,0,J5/J4)", fmt: PCT });
  put(ws, 7, 9, "Por clasificar (a mano)"); put(ws, 7, 10, sin, { f: `COUNTIF($G$4:$G$${fb},"—")` });
  ws.getColumn(9).width = 32;
  bancoRes = { filas: banco.length, conRegla: si + no, coinciden: si, pct: si + no === 0 ? 0 : si / (si + no), porClasificar: sin };

  }
  // ---- Inventario
  ws = wb.addWorksheet("Inventario");
  put(ws, 1, 1, "Inventario a costo (existencia × precio de compra sin IVA), de articulosExportados", { font: BOLD });
  encabezado(ws, 3, ["Clave", "Descripción", "Departamento", "Categoría", "Existencia", "Costo unitario", "Valor", "Alerta"], [26, 36, 16, 16, 11, 14, 15, 40]);
  const invOrd = inv.map((r, i) => ({ r, i })).sort((a, b) => (a.r.DEPARTAMENTO < b.r.DEPARTAMENTO ? -1 : a.r.DEPARTAMENTO > b.r.DEPARTAMENTO ? 1 : a.i - b.i)).map((o) => o.r);
  invOrd.forEach((r, k) => {
    const x = 4 + k; put(ws, x, 1, r.CLAVE); put(ws, x, 2, r.DESCRIPCION); put(ws, x, 3, r.DEPARTAMENTO); put(ws, x, 4, r.CATEGORIA);
    put(ws, x, 5, r.EXIST, { font: BLUE }); put(ws, x, 6, r.PRECIO, { font: BLUE, fmt: MONEY });
    put(ws, x, 7, r.EXIST * r.PRECIO, { f: `E${x}*F${x}`, fmt: MONEY }); put(ws, x, 8, r.alerta);
  });
  const fi = 3 + inv.length, deps = [...new Set(inv.map((r) => r.DEPARTAMENTO).filter((d) => d !== ""))].sort();
  put(ws, 3, 10, "Departamento", { font: BOLD }); put(ws, 3, 11, "Valor", { font: BOLD });
  const valDep = (d) => inv.filter((r) => r.DEPARTAMENTO === d).reduce((s, r) => s + r.EXIST * r.PRECIO, 0);
  deps.forEach((d, k) => { put(ws, 4 + k, 10, d); put(ws, 4 + k, 11, valDep(d), { f: `SUMIFS($G$4:$G$${fi},$C$4:$C$${fi},J${4 + k})`, fmt: MONEY }); });
  const kt = 4 + deps.length, invTotal = inv.reduce((s, r) => s + r.EXIST * r.PRECIO, 0), invServ = valDep("SERVICIOS");
  put(ws, kt, 10, "TOTAL", { font: BOLD }); put(ws, kt, 11, invTotal, { f: `SUM($G$4:$G$${fi})`, fmt: MONEY });
  put(ws, kt + 1, 10, "Sin servicios"); put(ws, kt + 1, 11, invTotal - invServ, { f: `K${kt}-SUMIFS($G$4:$G$${fi},$C$4:$C$${fi},"SERVICIOS")`, fmt: MONEY });
  ws.getColumn(10).width = 18; ws.getColumn(11).width = 16;

  // ---- Excepciones
  ws = wb.addWorksheet("Excepciones");
  encabezado(ws, 1, ["Tipo", "Referencia", "Detalle", "Monto"], [34, 22, 90, 16]);
  ex.forEach((e, k) => { e.forEach((v, j) => put(ws, 2 + k, j + 1, v)); ws.getCell(2 + k, 4).numFmt = MONEY; });

  const clases = {}; df.forEach((r) => (clases[r.clase] = (clases[r.clase] || 0) + 1));
  const excTipos = {}; ex.forEach((e) => (excTipos[e[0]] = (excTipos[e[0]] || 0) + 1));
  return { wb, resumen: { movimientos: df.length, ncLigadas: df.filter((r) => r.nc_ticket !== null).length, ncTotal: df.filter((r) => r.doc === "Notas de Crédito").length,
                          clases, er, erTotal: T, cuadre: cuadreRes, cobros: cobrosRes, banco: bancoRes,
                          inventario: { total: invTotal, sinServicios: invTotal - invServ }, excepciones: ex.length, excTipos } };
}

/* ============================== lectura de hojas (SheetJS) ============================== */
// Convierte una hoja en arreglo de arreglos que empieza en A1, sin importar dónde arranque su rango.
function hoja2d(XLSX, ws, maxCols) {
  const rg = XLSX.utils.decode_range(ws["!ref"] || "A1");
  rg.s.r = 0; rg.s.c = 0; if (maxCols) rg.e.c = Math.min(rg.e.c, maxCols - 1);
  ws["!ref"] = XLSX.utils.encode_range(rg);
  return XLSX.utils.sheet_to_json(ws, { header: 1, raw: true, defval: null, blankrows: true });
}
function hojaObjetos(XLSX, ws) { return XLSX.utils.sheet_to_json(ws, { raw: true, defval: null }); }

root.NM = { fin, fmt0, p2, MS_DIA, hoja2d, hojaObjetos, leerUtilidad, leerIngresos, leerOrden, ligarNC, leerCatalogo, leerCobros, leerBanco, construir, calcular, clasificar, clasificarBanco, toDate, fmtDia,
            reglas: { TRASPASO, REGALO, NCRED, GESTORIA, VENTA, REVISAR_COSTO, REVISAR_CERO, DERECHOS_GESTORIA } };
if (typeof module !== "undefined" && module.exports) module.exports = root.NM;
})(typeof window !== "undefined" ? window : globalThis);

/* Tramitar reporte · motor
 * Agrega al REPVENTAS de una sucursal los tickets nuevos del reporte «Utilidades por ventas» de SICAR.
 * No reconstruye el Excel: inserta renglones dentro del mismo archivo copiando el formato y las fórmulas
 * del último renglón de esa sucursal, así se conservan logos, notas, ligas y columnas propias.
 * Necesita: core.js (window.NM), SheetJS (XLSX) para leer y JSZip para escribir. */
(function (root) {
"use strict";
const NM = root.NM || require("./core.js");
const R = NM.reglas, MS = 86400000;

/* ---------------- utilidades ---------------- */
const norm = (s) => String(s ?? "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/\s+/g, " ").trim();
const serial = (d) => Math.round(d.getTime() / MS + 25569);
const deSerial = (n) => new Date(Math.round((n - 25569) * MS));
const aFecha = (v) => (v instanceof Date ? v : typeof v === "number" && v > 30000 && v < 80000 ? deSerial(v) : NM.toDate(v));
const colNum = (L) => [...L].reduce((n, ch) => n * 26 + ch.charCodeAt(0) - 64, 0);
const colLet = (n) => { let s = ""; for (; n > 0; n = Math.floor((n - 1) / 26)) s = String.fromCharCode(65 + ((n - 1) % 26)) + s; return s; };
const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const moda = (arr) => { const m = new Map(); for (const v of arr) if (v !== null && v !== undefined && String(v).trim() !== "") m.set(v, (m.get(v) || 0) + 1); return [...m.entries()].sort((a, b) => b[1] - a[1]); };

// Categorías de TIPO; cada sucursal las escribe a su manera y se respeta su forma.
const CAT = [["MOTO", /^motos?$/], ["ACCESORIO", /^acc?s?e?s+o?r/], ["REFACCION", /^refac/], ["SERVICIO", /^serv/], ["GESTORIA", /^gestor/], ["TRASPASO", /^traspa/], ["REGALO", /^regalo|obsequio/], ["CANCELADO", /^cancel|^anula/]];
const categoria = (t) => { const n = norm(t); const c = CAT.find(([, re]) => re.test(n)); return c ? c[0] : null; };
const ORIGEN_RE = /tienda|facebook|face|referid|recomend|cambac|cambas|visita|instagram|tiktok|llamada|call|whats|mercado|pagina|anuncio|volante|inaugura|evento|ana\b/;

// sucursal a partir de nombres de hoja y de la columna SUC (null si no se reconoce)
function sucursalDe(txt) {
  const n = " " + norm(txt).replace(/[^a-z ]/g, " ") + " ";
  if (/aodes/.test(n)) return "aodes";
  if (/lerma| tol /.test(n)) return "lerma";
  if (/santiago|tiangui| san /.test(n)) return "santiago";
  if (/tenancingo| ten /.test(n)) return "tenancingo";
  if (/atlacomulco| atl /.test(n)) return "atlacomulco";
  if (/almoloya|zinacantepec| alm /.test(n)) return "almoloya";
  if (/valle|bravo/.test(n)) return "valle";
  return null;
}
// ¿el Utilidad es de la misma sucursal que el REPVENTAS? Compara los últimos folios capturados.
function revisarUtilidad(df, base) {
  const tk = new Map(df.filter((r) => r.doc === "Tickets").map((r) => [Number(r.folio), r]));
  const maxU = Math.max(0, ...tk.keys());
  let comp = 0, ok = 0;
  for (const u of base.ultimos || []) { const t = tk.get(u.folio); if (!t) continue; comp++; if (norm(t.cliente) === u.cli || Math.abs(t.venta - u.venta) < 1.01) ok++; }
  if (comp && !ok) return "Ese Utilidad es de otra sucursal.";
  if (!comp && maxU && maxU < base.maxFolio) return "Ese Utilidad es más viejo que el Repventas.";
  return null;
}

/* ---------------- leer el REPVENTAS de la sucursal ---------------- */
function celda(ws, r, c) { return ws[XLSXref().utils.encode_cell({ r, c })]; }
let _X = null; const XLSXref = () => _X || root.XLSX || require("xlsx");

function buscarHoja(wb, requeridos) {
  for (const nombre of wb.SheetNames) {
    const ws = wb.Sheets[nombre]; if (!ws || !ws["!ref"]) continue;
    for (let r = 0; r < 20; r++) {
      const fila = []; for (let c = 0; c < 60; c++) { const x = celda(ws, r, c); fila.push(x ? norm(x.v) : ""); }
      if (requeridos.every((q) => fila.some((v) => (q instanceof RegExp ? q.test(v) : v === q)))) return { nombre, ws, hdr: r, enc: fila };
    }
  }
  return null;
}
function mapa(enc, defs) {
  const cols = {}, usados = new Set();
  for (const [k, prueba, n] of defs) {
    let vistos = 0;
    for (let c = 0; c < enc.length; c++) { if (!prueba(enc[c])) continue; vistos++; if (vistos === (n || 1) && !usados.has(c)) { cols[k] = c; usados.add(c); break; } }
  }
  return cols;
}
const DEF_V = [["mes", (v) => v === "mes"], ["sem", (v) => /^sem/.test(v)], ["fecha", (v) => v === "fecha"], ["folio", (v) => v === "folio"], ["tipo", (v) => v === "tipo"],
  ["cod", (v) => v === "codigo"], ["art", (v) => v === "articulo"], ["cli", (v) => v === "cliente"], ["suc", (v) => v === "suc" || v === "sucursal"], ["fact", (v) => v === "fact"],
  ["forma", (v) => v === "forma"], ["venta", (v) => v === "con iva", 1], ["costo", (v) => v === "con iva", 2], ["ventaSI", (v) => v === "sin iva", 1], ["costoSI", (v) => v === "sin iva", 2], ["asesor", (v) => /^(responsable|vendedor|asesor)/.test(v)]];
const DEF_P = [["fecha", (v) => v === "fecha pago"], ["cobrado", (v) => v === "cobrado"], ["tipo", (v) => v === "tipo pago"], ["concepto", (v) => v === "concepto"], ["operacion", (v) => v === "operacion"],
  ["opventa", (v) => v === "operacion de venta"], ["unidad", (v) => v === "unidad vendida"], ["serie", (v) => v === "serie"], ["nombre", (v) => v === "nombre"], ["valor", (v) => v === "valor de venta"], ["fact", (v) => v === "fact"], ["tel", (v) => v === "telefono"]];

function leerBase(XLSX, buf) {
  _X = XLSX;
  const wb = XLSX.read(buf, { type: buf instanceof ArrayBuffer || buf instanceof Uint8Array ? "array" : "buffer", cellFormula: true, cellStyles: false, cellNF: false, cellHTML: false });
  const hv = buscarHoja(wb, ["folio", "con iva", "fecha"]), hp = buscarHoja(wb, ["fecha pago", "cobrado"]);
  if (!hv || !hp) throw new Error("Ese archivo no parece un REPVENTAS.");
  const V = { nombre: hv.nombre, hdr: hv.hdr, cols: mapa(hv.enc, DEF_V) }, P = { nombre: hp.nombre, hdr: hp.hdr, cols: mapa(hp.enc, DEF_P) };
  if (V.cols.asesor === undefined) V.cols.asesor = 1;                       // columna B sin título
  const val = (ws, r, c) => { if (c === undefined) return null; const x = celda(ws, r, c); return x ? x.v : null; };
  const ultimoRenglon = (ws, hdr, cF, cX) => { const rg = XLSX.utils.decode_range(ws["!ref"]); for (let r = rg.e.r; r > hdr; r--) { const f = aFecha(val(ws, r, cF)); if (f && f.getUTCFullYear() > 2000 && (val(ws, r, cX) !== null && String(val(ws, r, cX)).trim() !== "")) return r; } return hdr; };
  V.molde = ultimoRenglon(hv.ws, V.hdr, V.cols.fecha, V.cols.art);
  P.molde = ultimoRenglon(hp.ws, P.hdr, P.cols.fecha, P.cols.nombre ?? P.cols.unidad);
  // renglones recientes para aprender cómo captura esta sucursal
  const filasV = [], filasP = [];
  for (let r = V.hdr + 1; r <= V.molde; r++) { const x = {}; for (const [k, c] of Object.entries(V.cols)) x[k] = val(hv.ws, r, c); if (aFecha(x.fecha)) filasV.push(x); }
  for (let r = Math.max(P.hdr + 1, P.molde - 1500); r <= P.molde; r++) { const x = {}; for (const [k, c] of Object.entries(P.cols)) x[k] = val(hp.ws, r, c); if (x.tipo || x.cobrado) filasP.push(x); }
  const rec = filasV.slice(-600);
  // columna de «cómo llegó»: la que no es fórmula después de U con más valores tipo origen
  let origen = null, mejor = 2;
  const rg = XLSX.utils.decode_range(hv.ws["!ref"]);
  for (let c = 21; c <= Math.min(rg.e.c, 40); c++) {
    if (Object.values(V.cols).includes(c)) continue;
    const m = celda(hv.ws, V.molde, c); if (m && m.f) continue;
    let hits = 0; for (let r = Math.max(V.hdr + 1, V.molde - 400); r <= V.molde; r++) { const x = celda(hv.ws, r, c); if (x && typeof x.v === "string" && ORIGEN_RE.test(norm(x.v))) hits++; }
    if (hits > mejor) { mejor = hits; origen = c; }
  }
  if (origen !== null) V.cols.origen = origen;
  if (origen !== null) rec.forEach((x, i) => { x.origen = val(hv.ws, V.molde - (rec.length - 1 - i), origen); });
  // opciones de cada pregunta, sacadas del propio historial de la sucursal
  const top = (vals, n, min) => { const g = new Map(); for (const v of vals) { const k = norm(v); if (!k) continue; const e = g.get(k) || { n: 0, raw: new Map() }; e.n++; e.raw.set(String(v).trim(), (e.raw.get(String(v).trim()) || 0) + 1); g.set(k, e); }
    return [...g.values()].filter((e) => e.n >= (min || 1)).sort((a, b) => b.n - a.n).slice(0, n).map((e) => [...e.raw.entries()].sort((a, b) => b[1] - a[1])[0][0]); };
  const dist = (a, b) => { a = norm(a); b = norm(b); const d = Array.from({ length: a.length + 1 }, (_, i) => [i]); for (let j = 1; j <= b.length; j++) d[0][j] = j;
    for (let i = 1; i <= a.length; i++) for (let j = 1; j <= b.length; j++) d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)); return d[a.length][b.length]; };
  const sinParecidos = (lista, grupo) => { const res = []; for (const x of lista) { const g = grupo ? grupo(x) : null; if (!res.some((y) => (g && g === (grupo ? grupo(y) : null)) || dist(x, y) <= 2 || norm(x).replace(/\bde\b/g, "").replace(/\s+/g, " ") === norm(y).replace(/\bde\b/g, "").replace(/\s+/g, " "))) res.push(x); } return res; };
  const grupoOrigen = (o) => { const n = norm(o); return /tienda|visita|acudio/.test(n) ? "tienda" : /face/.test(n) ? "fb" : /recomend|referid/.test(n) ? "ref" : /cambac|cambas/.test(n) ? "camb" : /whats/.test(n) ? "wa" : n; };
  const tiposRaw = {}; for (const [cat] of CAT) { const vs = rec.map((x) => x.tipo).filter((t) => categoria(t) === cat); tiposRaw[cat] = vs.length ? top(vs, 1)[0] : cat; }
  const pagos = sinParecidos(top(filasP.slice(-500).map((x) => x.tipo).filter((t) => t && !/not.*cred|regalo|traspa|bono|cancel|pendiente|devoluc|complemento|vale|enganche|anticipo/.test(norm(t)) && !/\d{4}/.test(String(t))), 10, 2)).slice(0, 6);
  const asesores = sinParecidos(top(rec.slice(-250).map((x) => x.asesor).filter((a) => typeof a === "string" && !/^s\/?d$/.test(norm(a)) && !categoria(a) && !/cancel|traspa|regalo|off road|^n\.? /.test(norm(a))), 10, 3)).slice(0, 6);
  const origenes = origen !== null ? sinParecidos(top(rec.map((x) => x.origen).filter((o) => typeof o === "string" && ORIGEN_RE.test(norm(o)) && String(o).length <= 25), 10, 2), grupoOrigen).slice(0, 4) : [];
  /* v58: quién firma cada tipo que no es moto en ESTA agencia. Los blancos desde que el robot captura (14-dic-2026) no cuentan: son suyos */
  const asesorTipo = {}, hastaA = filasV.reduce((m, x) => { const f = aFecha(x.fecha); return f && f > m && f.getUTCFullYear() < 2100 ? f : m; }, new Date(0)), ROBOT = new Date(Date.UTC(2026, 11, 14));
  for (const cat of ["SERVICIO", "ACCESORIO", "REFACCION", "GESTORIA", "REGALO"]) {
    const vs = filasV.filter((x) => { const f = aFecha(x.fecha); return categoria(x.tipo) === cat && f && f >= new Date(hastaA - 120 * MS) && f <= hastaA; });
    const hay = vs.filter((x) => typeof x.asesor === "string" && x.asesor.trim() && !categoria(x.asesor)), blanco = vs.filter((x) => !(x.asesor && String(x.asesor).trim()) && aFecha(x.fecha) < ROBOT).length;
    const m = moda(hay.map((x) => norm(x.asesor)))[0];
    if (m && hay.length >= 3 && m[1] >= hay.length * 0.9 && blanco <= (hay.length + blanco) * 0.25) asesorTipo[cat] = String(hay.filter((x) => norm(x.asesor) === m[0]).pop().asesor).trim();
  }
  const pagoMoto = top(filasP.slice(-500).filter((x) => (+x.valor || +x.cobrado || 0) >= 12000).map((x) => x.tipo).filter((t) => pagos.some((p) => norm(p) === norm(t))), 1)[0] || null;
  const nc = top(filasP.slice(-200).map((x) => x.tipo).filter((t) => /not.*cred/.test(norm(t))), 1)[0] || top(filasP.map((x) => x.tipo).filter((t) => /not.*cred/.test(norm(t))), 1)[0] || "NOTA DE CREDITO";   // como la escribe la sucursal hoy
  // financieras como las escribe la sucursal («MAXI ID 2891927» → «MAXI»)
  const FIN = [/maxi|max id/, /galgo|galdo/, /atrato/, /kueski|credilike/];
  const financieras = FIN.map((re) => { const vs = filasP.slice(-800).map((x) => x.tipo).filter((t) => t && re.test(norm(t)) && !/not.*cred/.test(norm(t)));
      return vs.length >= 2 ? { n: vs.length, pre: moda(vs.slice(-40).map((t) => String(t).trim().toUpperCase().replace(/\s*\bID\b.*$/, "").replace(/[\s\d]+$/, "").trim()).filter(Boolean))[0][0] } : null; })
    .filter(Boolean).sort((a, b) => b.n - a.n).map((x) => x.pre);
  const etiqueta = (re, def) => pagos.find((p) => re.test(norm(p))) || top(filasP.map((x) => x.tipo).filter((t) => t && re.test(norm(t))), 1)[0] || def;
  const fpEtq = { EF: etiqueta(/efect/, "EFECTIVO"), TA: etiqueta(/tarj/, "TARJETA"), TR: etiqueta(/transf/, "TRANSFERENCIA") };
  const anticipo = top(filasP.map((x) => x.concepto).filter((t) => t && /^anticipo$/.test(norm(t))), 1)[0] || null;
  const normales = filasP.filter((x) => x.tipo && !/traspa|regalo/.test(norm(x.tipo)));
  const usado = (k, def) => { const ult = normales.slice(-40), llenos = ult.filter((x) => x[k] !== null && x[k] !== undefined && String(x[k]).trim() !== "");
    return llenos.length >= ult.length / 2 ? (moda(llenos.map((x) => x[k]))[0] || [def])[0] : null; };
  const concepto = usado("concepto", "VENTA FINAL"), operacion = usado("operacion", "CONTADO");
  const traspasos = rec.filter((x) => categoria(x.tipo) === "TRASPASO");
  const traspasoIgual = traspasos.filter((x) => Math.abs((+x.venta || 0) - (+x.costo || 0)) < 1 && +x.costo > 0).length > traspasos.length / 2;
  const semM = val(hv.ws, V.molde, V.cols.sem);
  const semEstilo = typeof semM === "number" ? "num" : /^sem\s+\d/i.test(String(semM)) ? "SEM n" : /^sem\d/i.test(String(semM)) ? "SEMn" : /^(primera|segunda|tercera|cuarta|quinta)/i.test(String(semM).trim()) ? "palabra" : "SEMn";
  const historial = filasV.filter((x) => x.art && +x.costo > 0 && !["TRASPASO", "CANCELADO"].includes(categoria(x.tipo))).slice(-1500).map((x) => ({ cod: x.cod === null ? null : typeof x.cod === "number" ? x.cod : String(x.cod).trim(), art: String(x.art).trim(), costo: +x.costo, venta: +x.venta || 0, cat: categoria(x.tipo) }));
  // folio más alto entre lo capturado en los últimos 45 días: hay folios viejos o de otro SICAR mezclados
  const fUlt = filasV.reduce((m, x) => { const f = aFecha(x.fecha); return f && f > m && f.getUTCFullYear() < 2100 ? f : m; }, new Date(0));
  const fMax = filasV.slice(-60).reduce((m, x) => { const f = aFecha(x.fecha); return f && f > m ? f : m; }, new Date(0));
  const recientes = filasV.filter((x) => { const f = aFecha(x.fecha); return f && f >= new Date(Math.min(fUlt, fMax) - 45 * MS); });
  const maxFolio = recientes.reduce((m, x) => Math.max(m, Number(x.folio) || 0), 0);
  const ultimos = recientes.filter((x) => Number(x.folio) > maxFolio - 8 && x.cli).map((x) => ({ folio: Number(x.folio), cli: norm(x.cli), venta: +x.venta || 0 }));
  const conFolio = filasV.filter((x) => Number(x.folio) === maxFolio);
  // factura de tickets sin factura de SICAR: si la sucursal escribe «T-» + folio, se pone sola
  const pres = rec.slice(-200).map((x) => { const m = String(x.fact ?? "").trim().match(/^([A-Za-z]{1,5}\s*-?\s*)0*(\d+)$/); return m && Number(m[2]) === Number(x.folio) ? m[1] : null; }).filter(Boolean);
  const factPre = pres.length >= 5 ? moda(pres)[0][0] : null;
  const gen = rec.slice(-150).map((x) => String(x.cli ?? "").trim()).filter((c) => /^(venta )?publico( en)? general$|^venta publico$/.test(norm(c).replace(/\s+/g, " ")));
  const publico = gen.length >= 3 ? moda(gen)[0][0] : null;
  // columnas sin título conocido que la sucursal llena siempre igual (p. ej. «De donde viene»): se copian
  const constantes = (ws, hojaInfo) => { const res = {}; const usados = new Set(Object.values(hojaInfo.cols)); const rgx = XLSX.utils.decode_range(ws["!ref"]);
    for (let c = 0; c <= Math.min(rgx.e.c, 45); c++) { if (usados.has(c)) continue; const m = celda(ws, hojaInfo.molde, c); if (m && m.f) continue;
      const vs = []; for (let r = Math.max(hojaInfo.hdr + 1, hojaInfo.molde - 29); r <= hojaInfo.molde; r++) { const x = celda(ws, r, c); vs.push(x && x.v !== undefined && !x.f ? x.v : null); }
      const [top1] = moda(vs); if (top1 && top1[1] >= vs.length * 0.8 && typeof top1[0] === "string") res[c] = top1[0]; }
    return res; };
  V.fijas = constantes(hv.ws, V); P.fijas = constantes(hp.ws, P);
  const ultFila = filasV.slice(-30).reduce((mx, x) => { const f = aFecha(x.fecha); return f && f > mx && f.getUTCFullYear() < 2100 ? f : mx; }, new Date(0));
  return { V, P, maxFolio, ultFila, ultFecha: conFolio.length ? aFecha(conFolio[conFolio.length - 1].fecha) : aFecha(filasV[filasV.length - 1].fecha),
    suc: (moda(rec.slice(-80).map((x) => x.suc))[0] || [""])[0], forma: V.cols.forma !== undefined ? (moda(rec.slice(-80).map((x) => x.forma))[0] || [null])[0] : null,
    semEstilo, asesorTipo, tipos: tiposRaw, opciones: { asesores, pagos, origenes, pagoMoto, financieras }, fpEtq, anticipo, nc, concepto, operacion, traspasoIgual, conceptoEsPago: pagos.some((p) => norm(p) === norm(concepto)),
    cancelados: rec.some((x) => categoria(x.tipo) === "CANCELADO"), historial, ultimos, factPre, publico, sucursal: sucursalDe((moda(rec.slice(-80).map((x) => x.suc))[0] || [""])[0]) || sucursalDe(hv.nombre + " " + hp.nombre) };   // la columna SUC manda; las hojas a veces vienen copiadas de otra sucursal
}

/* ---------------- nota de crédito que falta en SICAR (v34) ----------------
 * La factura de una moto financiada sale más alta que su precio; la diferencia es una nota de crédito.
 * Si el vendedor no la mete en SICAR, la venta se infla. Dos señales, en este orden:
 *  «vale»   = parte del ticket se pagó con vale (VA) y ese cliente no tiene documento de nota de crédito → monto exacto;
 *  «precio» = moto financiada, sin vale ni nota, facturada arriba del precio de Info del CRM → factura − precio.
 *             Se aplica sola si SICAR dice financiera (CH); si el pago grande fue transferencia (puede ser del cliente), solo cuando en la tabla se elige una financiera. */
const NC_COLORES = new Set("ROJO ROJA NEGRO NEGRA BLANCO BLANCA AZUL VERDE GRIS AMARILLO AMARILLA NARANJA MARRON CAFE PLATA MORADO MORADA ROSA DORADO DORADA ARENA VINO GUINDA BEIGE TITANIO PERLA MATE CAMUFLAJE CAMO".split(" "));
const NC_RUIDO = new Set("MOTOCICLETA MOTONETA MOTO MOTOS CUATRIMOTO TRECK TRECKMOTORS WINMEX LIFAN SEGWAY AODES CC MODELO NUEVA NUEVO UNIDAD MARCA COLOR ANO".split(" "));
const NC_MIN = 1000, NC_MAX = 0.3, NC_VALE_MAX = 0.5, NC_DIAS = 45;
const ncToks = (s) => (String(s || "").toUpperCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").match(/[A-Z]+|\d+/g) || []);
// moto como la escribe SICAR → modelo de Info del CRM. lista = [{ n, p }]. Todas las palabras y números del modelo deben coincidir; el color no cuenta.
function precioDe(lista, desc) {
  const d = ncToks(String(desc || "").replace(/\bSERIE\b.*$/i, "")).filter((w) => !NC_COLORES.has(w) && !NC_RUIDO.has(w) && !/^20[2-3]\d$/.test(w));
  const al = d.filter((w) => /[A-Z]/.test(w)), nu = d.filter((w) => !/[A-Z]/.test(w));
  if (!al.length) return null;
  const c = [];
  for (const m of lista || []) {
    if (!m || !(m.p > 0)) continue;
    const n = ncToks(m.n).filter((w) => w !== "CC"), nn = n.filter((w) => !/[A-Z]/.test(w));
    const na = n.filter((w) => /[A-Z]/.test(w)), pares = na.slice(1).map((w, i) => na[i] + w);   // «TIGER CAT» = «TigerCat»
    if (!(al.every((w) => na.includes(w) || pares.includes(w)) || na.includes(al.join("")))) continue;
    if (!nu.every((w) => nn.includes(w)) || !nn.every((w) => nu.includes(w))) continue;
    c.push({ n: m.n, p: m.p, extra: n.filter((w) => !d.includes(w) && !NC_RUIDO.has(w) && !al.join("").includes(w)).length });
  }
  if (!c.length) return null;
  c.sort((a, b) => a.extra - b.extra);
  const mejores = c.filter((x) => x.extra === c[0].extra);
  return mejores.every((x) => x.p === mejores[0].p) ? { n: mejores[0].n, p: mejores[0].p } : null;   // dos modelos igual de parecidos con precio distinto: no se adivina
}
// tk = { bruto, art } de un ticket de moto SIN nota de crédito ligada; pg = sus pagos de «Utilidades por Ingresos»; conDoc = ese cliente tiene alguna nota de crédito en SICAR
function faltaNC(tk, pg, conDoc, precios) {
  if (!pg || !pg.length || conDoc || !(tk.bruto > 0)) return null;
  const suma = (fp) => pg.filter((x) => x.fp === fp && x.monto > 0.5).reduce((s, x) => s + x.monto, 0);
  const va = suma("VA");
  if (va > 0.5) return va <= tk.bruto * NC_VALE_MAX ? { tipo: "vale", monto: Math.round(va * 100) / 100 } : null;   // vale por casi todo el ticket = refacturación o traspaso, no descuento
  const ch = suma("CH") > 0.5;
  if (!(ch || suma("TR") >= tk.bruto * 0.5)) return null;   // de contado o con tarjeta: lo cobrado es lo cobrado
  const m = precioDe(precios, tk.art); if (!m) return null;
  const falta = Math.round(tk.bruto - m.p);
  return falta >= NC_MIN && falta <= tk.bruto * NC_MAX ? { tipo: "precio", monto: falta, precio: m.p, modelo: m.n, seguro: ch } : null;
}
const ncCli = (x) => String(x ?? "").toUpperCase().replace(/\s+/g, " ").trim();
// ¿el cliente del ticket tiene alguna nota de crédito viva en SICAR? (misma ventana que NM.ligarNC)
function ncConDoc(ncs, t) {
  const k = ncCli(t.cliente);
  return ncs.some((n) => !n.cancelada && ncCli(n.cliente) === k && n.fecha >= t.fecha.getTime() - 7 * MS && n.fecha <= t.fecha.getTime() + 90 * MS);
}
// Lista de motos de los últimos 45 días a las que hoy les falta la nota de crédito en SICAR. Se rehace en cada corte: si ya la metieron, sale sola.
//  «vale»:   se recalcula completa con SICAR.
//  «precio»: solo las que el reporte aplicó al capturar el ticket (nuevas) más las de antes (previas) que siguen sin nota; no se revisan tickets viejos con el precio de hoy.
function ncFaltantes(df, ing, nuevas, previas, hoy) {
  if (!ing) return [];
  const tk = df.filter((r) => r.doc === "Tickets"), ncs = df.filter((r) => r.doc === "Notas de Crédito");
  const fin = hoy || tk.reduce((m, t) => (t.fecha > m ? t.fecha : m), new Date(0)), desde = fin.getTime() - NC_DIAS * MS, out = new Map();
  const viva = (t) => t && t.fecha >= desde && t.clase === R.VENTA && !(t.nc_aplicada > 0.5);
  for (const t of tk) {
    if (!viva(t) || !(t.venta >= 12000 || (+t.costo || 0) >= 4500)) continue;
    const it = (t.items || []).filter((x) => x.desc).reduce((m, x) => (!m || x.venta > m.venta ? x : m), null);
    const fa = faltaNC({ bruto: t.venta, art: it ? it.desc : "" }, ing.get(String(t.folio).trim()), ncConDoc(ncs, t), null);
    if (fa) out.set(Number(t.folio), { folio: Number(t.folio), fecha: NM.fmtDia(t.fecha), art: it ? String(it.desc).trim().slice(0, 40) : "", monto: Math.round(fa.monto), tipo: "vale" });
  }
  const porFolio = new Map(tk.map((t) => [Number(t.folio), t]));
  for (const x of (previas || []).filter((y) => y && y.tipo === "precio").concat(nuevas || [])) {
    const f = Number(x.folio), t = porFolio.get(f);
    if (!f || out.has(f) || !viva(t) || ncConDoc(ncs, t) || !(x.monto > 0.5)) continue;
    out.set(f, { folio: f, fecha: String(x.fecha || NM.fmtDia(t.fecha)).slice(0, 10), art: String(x.art || "").trim().slice(0, 40), monto: Math.round(x.monto), tipo: "precio" });
  }
  return [...out.values()].sort((a, b) => a.folio - b.folio);
}
// de los tickets recién capturados: motos con una nota que SICAR no trae (calculada por precio o escrita en la tabla). r = respuestas de la tabla (sin r = lo que se aplicó solo)
function ncNuevas(movs, resp) {
  const out = [];
  for (const o of movs || []) {
    if (o.cat !== "MOTO" || o.ncSicar > 0.5 || (o.ncFalta && o.ncFalta.tipo === "vale")) continue;
    const r = resp ? resp[o.id] : null, nc = r ? (r.nc !== undefined && r.nc !== null && String(r.nc).trim() !== "" && Number.isFinite(+r.nc) ? +r.nc : 0) : o.nc;
    if (nc > 0.5) out.push({ folio: o.folio, fecha: NM.fmtDia(o.fecha), art: o.art || (r && r.art) || "", monto: nc });
  }
  return out;
}
// Con nota de crédito, pagos + nota no pueden pasar de la factura: lo que sobre se le quita a la financiera (pagó menos de lo que dice el ticket). Map pago → monto neto.
function finNetos(o, nc) {
  const m = new Map(); if (!o.pagosSicar || !(nc > 0.5)) return m;
  let sobra = o.pagosSicar.reduce((s, x) => s + x.monto, 0) + nc - o.bruto;
  for (const x of o.pagosSicar.filter((y) => y.fin).sort((a, b) => b.monto - a.monto)) { if (sobra <= 0.5) break; const q = Math.min(sobra, x.monto); m.set(x, Math.round((x.monto - q) * 100) / 100); sobra -= q; }
  return m;
}

/* ---------------- tickets nuevos de SICAR ---------------- */
// df = NM.leerUtilidad(...).df con NM.ligarNC(df) ya aplicado
function nuevos(df, base, ing, precios) {
  const dia = (d) => new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
  const ncs = df.filter((r) => r.doc === "Notas de Crédito");
  const tk = df.filter((r) => r.doc === "Tickets" && Number(r.folio) > base.maxFolio).sort((a, b) => Number(a.folio) - Number(b.folio));
  const out = []; let ant = base.maxFolio;
  const red = (x) => (Math.abs(x - Math.round(x)) <= 0.011 ? Math.round(x) : x);   // SICAR deja centavos sueltos (650.01); las sucursales capturan 650
  for (const t of tk) {
    const f = Number(t.folio);
    if (base.cancelados) for (let g = ant + 1; g < f; g++) out.push({ id: "C" + g, folio: g, fecha: dia(t.fecha), cat: "CANCELADO", cliente: "CANCELADO", venta: 0, costo: 0, bruto: 0, nc: 0, fact: null, preguntas: [] });
    ant = f;
    const nc = ncs.filter((n) => String(n.nc_ticket) === String(t.folio));
    const ncV = nc.reduce((s, n) => s + n.venta, 0), ncC = nc.reduce((s, n) => s + n.costo, 0);
    // la nota de crédito baja la venta; el costo se queda completo, como lo capturan las sucursales
    const o = { id: "T" + f, folio: f, fecha: dia(t.fecha), cliente: String(t.cliente ?? "").trim(), fact: t.folio_f || (base.factPre ? base.factPre + f : null), bruto: red(t.venta), nc: ncV, ncSicar: ncV, venta: red(t.venta - ncV), costo: red(t.costo), costoSicar: t.costo };
    if (t.clase === R.TRASPASO) Object.assign(o, { cat: "TRASPASO", venta: base.traspasoIgual ? t.costo : 0, preguntas: ["art"] });
    else if (t.clase === R.REGALO) Object.assign(o, { cat: "REGALO", venta: 0, preguntas: ["art", "asesor"] });
    else if (t.clase === R.GESTORIA) Object.assign(o, { cat: "GESTORIA", art: "GESTORIA DE PLACAS", preguntas: ["asesor", "pago"] });
    else { const moto = t.venta >= 12000 || (+t.costo || 0) >= 4500;   // v370: una moto barata (ATV 50 a $8,500) cuesta más de $4,500; un accesorio, no
      Object.assign(o, { cat: moto ? "MOTO" : "ACCESORIO", preguntas: ["art", "asesor", "pago"].concat(moto && base.opciones.origenes.length ? ["origen"] : []) }); }
    // con «Detalle = Sí» SICAR trae el artículo: ya no se pregunta
    const its = (t.items || []).filter((x) => x.desc);
    if (its.length && !["CANCELADO"].includes(o.cat)) {
      const pz = its.map((x) => { const cod = x.cod === null ? null : /^\d{1,15}$/.test(String(x.cod).trim()) ? Number(String(x.cod).trim()) : String(x.cod).trim();
        return { art: x.desc, cod, venta: red(x.venta), costo: red(x.costo), cat: catDe(base, cod, x.desc) }; });
      const mayor = pz.reduce((m, x) => (x.venta > m.venta ? x : m), pz[0]);
      o.art = mayor.art; o.cod = mayor.cod;
      if (mayor.cat && !["TRASPASO", "REGALO", "GESTORIA"].includes(o.cat)) o.cat = mayor.cat;
      if (pz.length > 1 && o.cat !== "MOTO" && !["TRASPASO", "REGALO", "GESTORIA"].includes(o.cat)) o.piezas = pz;   // la sucursal captura un renglón por artículo
      o.preguntas = o.preguntas.filter((q) => q !== "art");
    }
    if (base.publico && /^publico (en )?general$/.test(norm(o.cliente))) o.cliente = base.publico;
    // con «Utilidades por Ingresos» los pagos salen de SICAR; solo se pregunta qué financiera fue
    const pg = ing && ing.get(String(f));
    // v48 (Fer 17-dic): moto pagada toda con vales y sin factura = traspaso a otra sucursal aunque el cliente sea persona (Santiago 923, KB 250 a Tenancingo, 15-dic)
    if (/^MOTO/.test(o.cat) && pg && !t.folio_f && !(ncV > 0.5)) {
      const va = pg.filter((x) => x.fp === "VA").reduce((s, x) => s + x.monto, 0), tot = pg.reduce((s, x) => s + (x.monto > 0 ? x.monto : 0), 0);
      if (va > 0.5 && va >= tot - 1 && va >= t.venta * 0.95) Object.assign(o, { cat: "TRASPASO", venta: base.traspasoIgual ? t.costo : 0, preguntas: o.preguntas.filter((q) => q === "art") });
    }
    // v55 (26-dic, Tenancingo 1244 y 1246): accesorio pagado todo con vales y al costo = regalo de la agencia. Antes se quedaba esperando una forma de pago que no existe y dejaba el reporte incompleto
    if (["ACCESORIO", "REFACCION"].includes(o.cat) && pg && !(ncV > 0.5) && Math.abs(t.venta - (+t.costo || 0)) < 1) {
      const va = pg.filter((x) => x.fp === "VA").reduce((s, x) => s + x.monto, 0), tot = pg.reduce((s, x) => s + (x.monto > 0 ? x.monto : 0), 0);
      if (va > 0.5 && va >= tot - 0.5) { Object.assign(o, { cat: "REGALO", venta: 0, preguntas: o.preguntas.filter((q) => q === "art") }); delete o.piezas; }
    }
    if (pg && !["TRASPASO", "REGALO", "CANCELADO"].includes(o.cat)) {
      const lista = pg.filter((x) => x.fp !== "VA" && x.monto > 0.5);
      if (lista.length) {
        const che = lista.some((x) => x.fp === "CH");   // v52 (Fer 26-dic): si hay cheque, el cheque es la financiera y la transferencia es del cliente
        o.pagosSicar = lista.map((x) => ({ fp: x.fp, monto: x.monto, fin: x.fp === "CH" || (x.fp === "TR" && o.cat === "MOTO" && !che) }));
        o.preguntas = o.preguntas.filter((q) => q !== "pago");
        if (o.pagosSicar.some((x) => x.fin)) o.preguntas.push("fin");
      }
    }
    // v34: nota de crédito que no está en SICAR: se aplica sola para que la venta no salga inflada
    if (o.cat === "MOTO" && !(ncV > 0.5) && o.pagosSicar) {
      const fa = faltaNC({ bruto: t.venta, art: o.art }, pg, ncConDoc(ncs, t), precios);
      if (fa && (fa.tipo === "vale" || fa.seguro)) { o.ncFalta = fa; o.nc = fa.monto; o.venta = red(t.venta - fa.monto); }
      else if (fa) o.ncSug = fa;   // el pago grande fue transferencia: se propone en la tabla al elegir una financiera
    }
    out.push(o);
  }
  return out;
}
// tipo de un artículo de SICAR: el que tuvo esa clave en el REPVENTAS; si no, por la descripción
function catDe(base, cod, desc) {
  const k = (c) => String(c ?? "").trim().replace(/^0+/, "").toUpperCase();
  if (cod !== null && cod !== undefined) { const h = (base.historial || []).filter((a) => a.cod !== null && k(a.cod) === k(cod)).map((a) => a.cat).filter(Boolean); if (h.length) return moda(h)[0][0]; }
  const n = norm(desc);
  return /servicio|afinacion|mano de obra/.test(n) ? "SERVICIO" : null;
}
// órdenes de servicio → ticket de servicio del mismo día (o ±1), mismo cilindraje o monto
function ligarOrdenes(movs, ordenes) {
  const cc = (t) => (String(t || "").match(/\b(50|110|125|150|200|250|300|400|500)\b/) || [])[1] || null;
  const libres = movs.filter((o) => o.cat === "SERVICIO");
  let n = 0;
  for (const od of ordenes || []) {
    let mejor = null, pts = 0;
    for (const o of libres) {
      if (o.orden) continue;
      const dias = od.salida ? Math.abs(o.fecha - od.salida) / 86400000 : 9;
      let p = dias < 1 ? 3 : dias <= 1.5 ? 1 : 0;
      if (cc(od.trabajos.map((x) => x.desc).join(" ") + " " + od.serie) && cc(od.trabajos.map((x) => x.desc).join(" ") + " " + od.serie) === cc(o.art + " " + o.cod)) p += 2;
      if (Math.abs((od.total || 0) - o.bruto) < 1) p += 2;
      if (od.nombre && norm(od.nombre) === norm(o.cliente)) p += 4;
      if (p > pts) { pts = p; mejor = o; }
    }
    if (mejor && pts >= 3) { const o = mejor; o.orden = od; n++;
      if (od.nombre) o.cliente = od.nombre;
      if (od.tel) o.tel = od.tel;
      if (od.trabajos.length) o.art = od.trabajos.map((x) => x.desc).join(" + ");
      o.preguntas = o.preguntas.filter((q) => q !== "art"); }
  }
  return n;
}
// artículos del historial de la sucursal con el mismo costo (y del catálogo de SICAR si se subió)
function sugerencias(base, o, cat, texto) {
  const q = norm(texto), vistos = new Set(), cand = [];
  const fuente = (base.historial || []).map((a, i) => Object.assign({ i }, a)).concat((cat || []).map((a) => ({ i: -1, cod: a.cod, art: a.desc, costo: a.costo * 1.16, venta: a.precio || 0, cat: null })));
  const cerca = (a, b) => b > 0 && Math.abs(a - b) <= Math.max(0.6, b * 0.01);
  for (const a of fuente) {
    let p = 0;
    if (q) { if (norm(a.art).includes(q) || norm(a.cod).includes(q)) p = 1; }
    else { const v = cerca(a.venta, o.bruto), c = cerca(a.costo, o.costoSicar); p = v && c ? 3 : v ? 2 : c ? 1 : 0; }
    if (p) cand.push({ a, p });
  }
  cand.sort((x, y) => y.p - x.p || y.a.i - x.a.i);
  const res = [];
  for (const { a, p } of cand) { const k = norm(a.art); if (vistos.has(k)) continue; vistos.add(k); res.push(Object.assign({}, a, { p })); if (res.length >= 4) break; }
  return res;
}
// supuestos iniciales de cada ticket (la persona solo corrige)
function supuestos(base, o, ult) {
  const s = { cat: o.cat, asesor: ult || base.opciones.asesores[0] || null, pago: o.cat === "MOTO" ? base.opciones.pagoMoto : base.opciones.pagos[0] || "EFECTIVO", origen: o.cat === "MOTO" ? base.opciones.origenes[0] || null : null, art: o.art || null, cod: o.cod ?? null };
  if (!s.art && o.preguntas.includes("art")) {
    const sg = sugerencias(base, o, null, ""), seguros = sg.filter((x) => x.p === 3);
    // solo se llena solo si hay un artículo con el mismo precio y costo; si hay varios, se pregunta
    if (seguros.length === 1 || (seguros.length === 0 && sg.length === 1 && o.cat !== "MOTO")) { const a = seguros[0] || sg[0]; s.art = a.art; s.cod = a.cod;
      if (["MOTO", "ACCESORIO", "REFACCION", "SERVICIO"].includes(a.cat) && o.cat !== "GESTORIA") s.cat = a.cat; }
    // si todas las opciones son del mismo tipo (p. ej. puros servicios), ese es el tipo
    const cats = new Set((seguros.length ? seguros : sg).map((x) => x.cat));
    if (!s.art && cats.size === 1 && ["MOTO", "ACCESORIO", "REFACCION", "SERVICIO"].includes([...cats][0]) && o.cat !== "GESTORIA") s.cat = [...cats][0];
  }
  if (o.pagosSicar) { const may = o.pagosSicar.filter((x) => !x.fin).sort((a, b) => b.monto - a.monto)[0]; s.pago = may ? base.fpEtq[may.fp] || may.fp : null;
    s.fin = o.pagosSicar.some((x) => x.fin) ? base.opciones.financieras[0] || base.fpEtq.TR : null; s.finId = ""; }
  if (!s.art && o.preguntas.includes("art")) {
    const sg = sugerencias(base, o, null, ""), seguros = sg.filter((x) => x.p === 3);
    // solo se llena solo si hay un artículo con el mismo precio y costo; si hay varios, se pregunta
    if (seguros.length === 1 || (seguros.length === 0 && sg.length === 1 && o.cat !== "MOTO")) { const a = seguros[0] || sg[0]; s.art = a.art; s.cod = a.cod;
      if (["MOTO", "ACCESORIO", "REFACCION", "SERVICIO"].includes(a.cat) && o.cat !== "GESTORIA") s.cat = a.cat; }
    // si todas las opciones son del mismo tipo (p. ej. puros servicios), ese es el tipo
    const cats = new Set((seguros.length ? seguros : sg).map((x) => x.cat));
    if (!s.art && cats.size === 1 && ["MOTO", "ACCESORIO", "REFACCION", "SERVICIO"].includes([...cats][0]) && o.cat !== "GESTORIA") s.cat = [...cats][0];
  }
  return s;
}

/* ---------------- escribir dentro del mismo Excel ---------------- */
function semana(base, d) { const n = Math.min(5, Math.ceil(d.getUTCDate() / 7)); return base.semEstilo === "num" ? n : base.semEstilo === "SEM n" ? "SEM " + n : base.semEstilo === "palabra" ? ["PRIMERA", "SEGUNDA", "TERCERA", "CUARTA", "QUINTA"][n - 1] : "SEM" + n; }
// renglones (col → valor) que agrega cada ticket; r = respuestas confirmadas
function renglones(base, o, r) {
  const lleno = (x) => x !== undefined && x !== null && String(x).trim() !== "";
  // ticket con varios artículos (Detalle = Sí): un renglón de Ventas por artículo, como lo captura la sucursal
  if (o.piezas && o.piezas.length > 1) {
    const ncT = lleno(r.nc) && Number.isFinite(+r.nc) ? +r.nc : o.nc, pg = Array.isArray(r.pagos) ? r.pagos.filter((x) => lleno(x.tipo)) : [];
    const simple = !o.pagosSicar && pg.length <= 1 && !(pg[0] && pg[0].editado);   // un solo pago sin monto escrito: se reparte por artículo
    const xs = o.piezas.map((pz, k) => renglones(base, Object.assign({}, o, { piezas: null, bruto: pz.venta, venta: pz.venta, costo: pz.costo, nc: 0 }),
      Object.assign({}, r, { art: pz.art, cod: pz.cod, cat: pz.cat && pz.cat !== "MOTO" ? pz.cat : r.cat, nc: k === 0 ? ncT : 0,
        pagos: simple && pg.length ? [{ tipo: pg[0].tipo, monto: pz.venta - (k === 0 ? ncT : 0) }] : [{ tipo: "", monto: "" }], pago: simple ? r.pago : null })));
    const p = simple ? [].concat(...xs.map((x) => x.p)) : renglones(base, Object.assign({}, o, { piezas: null }), r).p;
    return { v: xs[0].v, vs: xs.map((x) => x.v), p };
  }
  const V = base.V.cols, P = base.P.cols, tipo = base.tipos[r.cat] || r.cat, d = o.fecha;
  const cli = lleno(r.cliente) ? String(r.cliente).trim() : o.cliente;
  const nc = r.cat === "TRASPASO" || r.cat === "REGALO" || r.cat === "CANCELADO" ? 0 : lleno(r.nc) && Number.isFinite(+r.nc) ? +r.nc : o.nc;
  const venta = r.cat === "TRASPASO" || r.cat === "REGALO" || r.cat === "CANCELADO" ? o.venta : o.bruto - nc;
  const fact = o.fact;
  if (lleno(r.serie)) r = Object.assign({}, r, { cod: String(r.serie).trim() });
  const v = Object.assign({}, base.V.fijas || {}); const pon = (m, c, x) => { if (c !== undefined) m[c] = x; };
  pon(v, V.asesor, r.asesor); pon(v, V.mes, serial(new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1)))); pon(v, V.sem, semana(base, d)); pon(v, V.fecha, serial(d));
  pon(v, V.folio, o.folio); pon(v, V.tipo, tipo); pon(v, V.cod, r.cat === "CANCELADO" ? "CANCELADO" : r.cod); pon(v, V.art, r.art); pon(v, V.cli, cli);
  pon(v, V.suc, base.suc); pon(v, V.forma, base.forma); pon(v, V.fact, fact); pon(v, V.venta, venta); const costoV = r.cat === "SERVICIO" || (r.cat === "TRASPASO" && !base.traspasoIgual) ? 0 : o.costo;   // v56 (Fer 26-dic): la mano de obra del servicio va en costo 0, como en el Proyecto; las refacciones del ticket sí llevan el suyo   // v481 (Checklist 21-dic, Lerma t997/t998): el traspaso no lleva costo en VTAS cuando la agencia lo anota en 0 (Lerma y Santiago, todo su histórico)
  pon(v, V.costo, costoV); pon(v, V.ventaSI, venta / 1.16); pon(v, V.costoSI, costoV / 1.16); pon(v, V.origen, r.origen);
  if (r.cat === "CANCELADO") return { v, p: [] };
  const fila = (cobrado, tp, concepto, oper, valor) => { const m = Object.assign({}, base.P.fijas || {}); pon(m, P.fecha, serial(d)); pon(m, P.cobrado, cobrado); pon(m, P.tipo, tp); pon(m, P.concepto, concepto); pon(m, P.operacion, oper);
    pon(m, P.opventa, o.folio); pon(m, P.unidad, r.art); pon(m, P.serie, r.cod); pon(m, P.nombre, cli); pon(m, P.valor, valor); pon(m, P.fact, fact); pon(m, P.tel, o.tel); return m; };
  if (r.cat === "TRASPASO") return { v, p: [fila(0, "TRASPASO", "TRASPASO", "TRASPASO", o.costo)] };
  if (r.cat === "REGALO") return { v, p: [fila(0, "REGALO", base.concepto, "REGALO", 0)] };
  const con = (tp) => (base.conceptoEsPago ? tp : base.concepto);
  if (o.pagosSicar) {   // «Utilidades por Ingresos»: los pagos salen de SICAR; solo se escribe la financiera
    const finEtq = r.fin ? (r.finId && norm(r.fin) !== norm(base.fpEtq.TR) ? r.fin + " ID " + String(r.finId).trim() : r.fin) : base.fpEtq.TR;
    const conFin = o.pagosSicar.some((x) => x.fin) && r.fin && norm(r.fin) !== norm(base.fpEtq.TR);
    const propios = o.pagosSicar.filter((x) => !x.fin).map((x) => { const tp = base.fpEtq[x.fp] || x.fp; return fila(x.monto, tp, conFin && base.anticipo ? base.anticipo : con(tp), base.operacion, o.bruto); });
    const neto = finNetos(o, nc);   // v34
    const fins = o.pagosSicar.filter((x) => x.fin).map((x) => fila(neto.has(x) ? neto.get(x) : x.monto, finEtq, con(finEtq), base.operacion, o.bruto));
    const ncs = nc > 0.5 ? [fila(nc, base.nc, con(base.nc), base.operacion, o.bruto)] : [];
    return { v, p: propios.concat(ncs, fins) };
  }
  const pagos = Array.isArray(r.pagos) ? r.pagos.filter((x) => lleno(x.tipo)) : [];
  const p = (pagos.length ? pagos : [{ tipo: r.pago, monto: venta }]).map((x) => fila(lleno(x.monto) && Number.isFinite(+x.monto) ? +x.monto : venta, x.tipo, con(x.tipo), base.operacion, o.bruto));
  if (nc > 0.5) p.splice(1, 0, fila(nc, base.nc, con(base.nc), base.operacion, o.bruto));
  return { v, p };
}

// mueve las referencias relativas de una fórmula: como cuando en Excel copias la celda hacia abajo
function moverFormula(f, delta) {
  let out = "", i = 0;
  const re = /(\$?)([A-Z]{1,3})(\$?)(\d+)(?![\d(])/g;
  // no tocar lo que está entre comillas
  const partes = f.split(/("(?:[^"]|"")*")/);
  return partes.map((p, k) => (k % 2 ? p : p.replace(re, (m, a, L, b, n, pos, s) => { const prev = s[pos - 1]; if (prev && /[A-Za-z0-9_.]/.test(prev)) return m; return b ? m : a + L + b + (Number(n) + delta); }))).join("");
}
function celdasDe(xmlFila) {
  const res = []; const re = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g; let m;
  while ((m = re.exec(xmlFila))) { const at = m[1], rr = /\br="([A-Z]+)(\d+)"/.exec(at); if (!rr) continue; res.push({ col: colNum(rr[1]), attrs: at, inner: m[2] || "" }); }
  return res;
}
const attr = (s, n) => { const m = new RegExp("\\b" + n + '="([^"]*)"').exec(s); return m ? m[1] : null; };
function maestrosCompartidos(xml, cols) {
  const res = {}; const re = /<f\b[^>]*\bt="shared"[^>]*>([^<]+)<\/f>/g; let m;
  while ((m = re.exec(xml))) {
    const tag = /<f\b[^>]*>/.exec(m[0])[0], si = attr(tag, "si"); if (si === null || res[si]) continue;
    const ini = xml.lastIndexOf("<c ", m.index), rr = /\br="([A-Z]+)(\d+)"/.exec(xml.slice(ini, m.index));
    if (rr) res[si] = { f: m[1], fila: Number(rr[2]), col: colNum(rr[1]) };
  }
  return res;
}
function filaXml(n, moldeAttrs, moldeCeldas, valores, maestros, moldeRow, xmlEsc) {
  const porCol = new Map(moldeCeldas.map((c) => [c.col, c]));
  const cols = new Set([...porCol.keys(), ...Object.keys(valores).map((k) => Number(k) + 1)]);
  const partes = [];
  for (const col of [...cols].sort((a, b) => a - b)) {
    const mc = porCol.get(col), s = mc ? attr(mc.attrs, "s") : null, ref = colLet(col) + n, S = s !== null ? ` s="${s}"` : "";
    const fTag = mc && /<f\b/.test(mc.inner) ? /<f\b[^>]*?(?:\/>|>([\s\S]*?)<\/f>)/.exec(mc.inner) : null;
    const k = col - 1, tiene = Object.prototype.hasOwnProperty.call(valores, k);
    const esFormulaVal = fTag && (!tiene || ["mes", "sem", "ventaSI", "costoSI"].includes(xmlEsc[k]));   // si la sucursal usa fórmula ahí, se respeta
    if (fTag && esFormulaVal) {
      let f = fTag[1], si = attr(fTag[0], "si");
      if ((f === undefined || f === "") && si !== null && maestros[si]) f = moverFormula(decodeXml(maestros[si].f), moldeRow - maestros[si].fila);
      else f = f === undefined ? "" : decodeXml(f);
      if (f) { partes.push(`<c r="${ref}"${S}><f>${esc(moverFormula(f, n - moldeRow))}</f></c>`); continue; }
    }
    const v = tiene ? valores[k] : null;
    if (v === null || v === undefined || v === "") partes.push(`<c r="${ref}"${S}/>`);
    else if (typeof v === "number" && Number.isFinite(v)) partes.push(`<c r="${ref}"${S}><v>${Math.round(v * 1e6) / 1e6}</v></c>`);
    else partes.push(`<c r="${ref}"${S} t="inlineStr"><is><t xml:space="preserve">${esc(v)}</t></is></c>`);
  }
  const a = moldeAttrs.replace(/\br="\d+"/, `r="${n}"`).replace(/\bspans="[^"]*"/, "").replace(/\s+(?:hidden|collapsed)="[^"]*"/g, "");   // v63 (29-dic): lo nuevo nunca nace oculto (los totales del libro solo suman lo que está a la vista)
  return `<row${a}>${partes.join("")}</row>`;
}
const decodeXml = (s) => s.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, "&");

// pone las filas nuevas en el XML de la hoja (reemplaza filas vacías de plantilla si ya existían)
function insertarFilas(xml, moldeRow, filas, hdr) {
  const iniM = xml.indexOf(`<row r="${moldeRow}"`); if (iniM < 0) throw new Error("No encontré el último renglón en el Excel.");
  const finTag = xml.indexOf(">", iniM), auto = xml[finTag - 1] === "/";
  const finM = auto ? finTag + 1 : xml.indexOf("</row>", iniM) + 6;
  const tagM = xml.slice(iniM, finTag + 1), moldeAttrs = tagM.slice(4, auto ? -2 : -1), moldeCeldas = celdasDe(xml.slice(iniM, finM));
  const maestros = maestrosCompartidos(xml);
  const piezas = [xml.slice(0, finM)]; let cur = finM;
  const numFila = (pos) => Number(/<row\b[^>]*?\br="(\d+)"/.exec(xml.slice(pos, pos + 200))[1]);
  filas.forEach((valores, i) => {
    const n = moldeRow + 1 + i, nuevo = filaXml(n, moldeAttrs, moldeCeldas, valores.v, maestros, moldeRow, valores.esc);
    let pos = xml.indexOf("<row ", cur);
    while (pos >= 0 && numFila(pos) < n) { pos = xml.indexOf("<row ", pos + 5); }
    if (pos >= 0 && numFila(pos) === n) {
      const ft = xml.indexOf(">", pos), fin = xml[ft - 1] === "/" ? ft + 1 : xml.indexOf("</row>", pos) + 6;
      piezas.push(xml.slice(cur, pos), nuevo); cur = fin;
    } else {
      const corte = pos >= 0 ? pos : xml.indexOf("</sheetData>", cur);
      piezas.push(xml.slice(cur, corte), nuevo); cur = corte;
    }
  });
  piezas.push(xml.slice(cur));
  let out = piezas.join("");
  const ultima = moldeRow + filas.length;
  // totales de arriba (SUBTOTAL de toda la columna) y dimensión de la hoja
  out = out.replace(/<dimension ref="([A-Z]+\d+):([A-Z]+)(\d+)"\/>/, (m, a, L, n) => `<dimension ref="${a}:${L}${Math.max(Number(n), ultima)}"/>`);
  const iniDatos = out.indexOf(`<row r="${hdr + 2}"`);
  if (iniDatos > 0) {
    const arriba = out.slice(0, iniDatos).replace(/<f\b([^>]*)>([^<]*)<\/f>(<v>[^<]*<\/v>)?/g, (m, at, f) => `<f${at}>${f.replace(/(\$?[A-Z]{1,3}\$?)(\d+):(\$?[A-Z]{1,3}\$?)(\d+)/g, (mm, a, r1, b, r2) => (Number(r2) >= moldeRow && Number(r2) < ultima ? `${a}${r1}:${b}${ultima}` : mm))}</f>`);
    out = arriba + out.slice(iniDatos);
  }
  return out;
}

async function escribir(JSZip, buf, base, movs, resp) {
  const zip = await JSZip.loadAsync(buf);
  const wbXml = await zip.file("xl/workbook.xml").async("string"), rels = await zip.file("xl/_rels/workbook.xml.rels").async("string");
  const ruta = (nombre) => { const m = new RegExp(`<sheet\\b[^>]*\\bname="${esc(nombre).replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}"[^>]*>`).exec(wbXml); const id = attr(m[0], "r:id"); const t = attr(new RegExp(`<Relationship\\b[^>]*\\bId="${id}"[^>]*>`).exec(rels)[0], "Target"); return t.startsWith("/") ? t.slice(1) : "xl/" + t.replace(/^\.\//, ""); };
  const escV = {}; for (const [k, c] of Object.entries(base.V.cols)) escV[c] = k;
  const filasV = [], filasP = [];
  for (const o of movs) { const r = Object.assign({ cat: o.cat }, resp[o.id] || {}); const x = renglones(base, o, r); (x.vs || [x.v]).forEach((v) => filasV.push({ v, esc: escV })); x.p.forEach((p) => filasP.push({ v: p, esc: {} })); }
  for (const [hoja, filas] of [[base.V, filasV], [base.P, filasP]]) {
    if (!filas.length) continue;
    const p = ruta(hoja.nombre), xml = await zip.file(p).async("string");
    zip.file(p, insertarFilas(xml, hoja.molde + 1, filas, hoja.hdr));
  }
  // que Excel recalcule al abrir y rehaga su cadena de cálculo
  if (zip.file("xl/calcChain.xml")) {
    zip.remove("xl/calcChain.xml");
    zip.file("xl/_rels/workbook.xml.rels", rels.replace(/<Relationship\b[^>]*calcChain[^>]*\/>/, ""));
    const ct = await zip.file("[Content_Types].xml").async("string"); zip.file("[Content_Types].xml", ct.replace(/<Override\b[^>]*calcChain[^>]*\/>/, ""));
  }
  zip.file("xl/workbook.xml", /<calcPr\b/.test(wbXml) ? wbXml.replace(/<calcPr\b(?![^>]*fullCalcOnLoad)/, '<calcPr fullCalcOnLoad="1"') : wbXml.replace("</workbook>", '<calcPr fullCalcOnLoad="1"/></workbook>'));
  return zip.generateAsync({ type: "uint8array", compression: "DEFLATE", compressionOptions: { level: 6 } });
}

/* ---------------- adelgazar el maestro ----------------
 * Algunas hojas traen un millón de renglones vacíos con formato (TEN VTAS: 61 MB de XML para 1,547 renglones con datos).
 * En el celular eso acaba la memoria y la pantalla se reinicia. Aquí se quitan esos renglones vacíos (los que no tienen
 * ningún valor ni fórmula); se dejan hasta 300 seguidos de colchón. Ningún renglón con datos o fórmulas se toca ni se mueve.
 * La hoja se lee por pedazos (stream), nunca completa en memoria. */
function adelgazarHoja(file) {
  return new Promise((ok, no) => {
    const out = [], td = new TextDecoder();
    let buf = "", fase = "filas", pend = [], quitados = 0, ultR = null;
    const fila = (R) => {
      if (/<v>|<f[ >\/]|<is>/.test(R)) { if (pend.length) out.push(pend.join("")); pend = []; out.push(R); ultR = R; }
      else if (pend.length < 300) pend.push(R); else quitados++;
    };
    const procesar = () => {
      let pos = 0;
      while (fase === "filas") {
        const i = buf.indexOf("<row ", pos), j = buf.indexOf("</sheetData>", pos);
        if (j >= 0 && (i < 0 || j < i)) { out.push(buf.slice(pos, j)); if (pend.length) { out.push(pend.join("")); ultR = pend[pend.length - 1]; } pend = []; pos = j; fase = "cola"; break; }
        if (i < 0) break;
        if (i > pos) out.push(buf.slice(pos, i));
        const gt = buf.indexOf(">", i); if (gt < 0) { pos = i; break; }
        let fin; if (buf[gt - 1] === "/") fin = gt + 1; else { const e = buf.indexOf("</row>", gt); if (e < 0) { pos = i; break; } fin = e + 6; }
        fila(buf.slice(i, fin)); pos = fin;
      }
      if (fase === "cola") { out.push(buf.slice(pos)); buf = ""; } else buf = buf.slice(pos);
    };
    file.internalStream("uint8array")
      .on("data", (c) => { buf += td.decode(c, { stream: true }); procesar(); })
      .on("error", no)
      .on("end", () => {
        buf += td.decode(); procesar(); if (buf) out.push(buf);
        if (!quitados) return ok(null);
        let xml = out.join("");
        const n = ultR && (ultR.match(/\br="(\d+)"/) || [])[1];
        if (n) xml = xml.replace(/(<dimension ref="[A-Z]+\d+:[A-Z]+)\d+("\s*\/>)/, `$1${n}$2`);
        ok(xml);
      })
      .resume();
  });
}
async function adelgazar(JSZip, u8, limite) {
  const LIM = limite || 4000000, zip = await JSZip.loadAsync(u8);
  let cambio = false;
  for (const n of Object.keys(zip.files).filter((x) => /^xl\/worksheets\/sheet\d+\.xml$/.test(x))) {
    const tam = zip.files[n]._data && zip.files[n]._data.uncompressedSize;
    if (!(tam >= LIM)) continue;
    const xml = await adelgazarHoja(zip.file(n));
    if (xml) { zip.file(n, xml); cambio = true; }
  }
  if (!cambio) return { u8, cambio: false };
  return { u8: await zip.generateAsync({ type: "uint8array", compression: "DEFLATE", compressionOptions: { level: 6 } }), cambio: true };
}
/* ---------------- juntar: REPVENTAS de cada sucursal → libro maestro ---------------- */
// El maestro pesa mucho (hojas con un millón de renglones vacíos): se lee con XML directo, sin SheetJS.
const HOJAS_MAESTRO = { tenancingo: /^ten\b/i, lerma: /^ler\b/i, atlacomulco: /^atl\b/i, santiago: /^san\b/i, almoloya: /^alm\b/i, valle: /^vbr\b/i, aodes: /off ?road/i };
function textosCompartidos(xml) {
  return (xml.match(/<si>[\s\S]*?<\/si>/g) || []).map((si) => decodeXml((si.match(/<t(?:\s[^>]*)?>[^<]*<\/t>/g) || []).map((t) => t.replace(/<[^>]+>/g, "")).join("")));
}
function valorCelda(c, ss) {
  const t = attr(c.attrs, "t"), f = /<f\b[^>]*?(?:\/>|>([\s\S]*?)<\/f>)/.exec(c.inner), v = /<v>([^<]*)<\/v>/.exec(c.inner);
  let val = null;
  if (t === "s" && v) val = ss[Number(v[1])] ?? null;
  else if (t === "inlineStr") val = decodeXml(((c.inner.match(/<t(?:\s[^>]*)?>[^<]*<\/t>/g) || []).map((x) => x.replace(/<[^>]+>/g, "")).join("")));
  else if (t === "str" || t === "e") val = v ? decodeXml(v[1]) : null;
  else if (t === "b") val = v ? v[1] === "1" : null;
  else if (v) val = Number(v[1]);
  return { v: val, f: !!f };
}
// renglón del XML → Map(col 0-based → {v, f})
function leerFilaXml(xmlFila, ss) { const m = new Map(); for (const c of celdasDe(xmlFila)) { const x = valorCelda(c, ss); if (x.v !== null && x.v !== "" || x.f) m.set(c.col - 1, x); } return m; }
function infoHojaXml(xml, ss, requeridos) {
  // encabezado: entre los primeros 20 renglones
  let pos = 0, hdr = null, enc = null;
  for (let k = 0; k < 25; k++) {
    const i = xml.indexOf("<row ", pos); if (i < 0) break; const ft = xml.indexOf(">", i), fin = xml[ft - 1] === "/" ? ft + 1 : xml.indexOf("</row>", i) + 6;
    const n = Number(/\br="(\d+)"/.exec(xml.slice(i, ft))[1]), cel = leerFilaXml(xml.slice(i, fin), ss);
    const fila = []; for (const [c, x] of cel) fila[c] = norm(x.v); for (let c = 0; c < fila.length; c++) if (fila[c] === undefined) fila[c] = "";
    if (requeridos.every((q) => fila.some((v) => v === q))) { hdr = n; enc = fila; break; }
    pos = fin;
  }
  return { hdr, enc };
}
// último renglón con fecha y algo escrito, buscando desde abajo
function ultimoXml(xml, ss, hdr, cF, cX, tope) {
  let fin = xml.lastIndexOf("</sheetData>");
  while (fin > 0) {
    const i = xml.lastIndexOf("<row ", fin - 1); if (i < 0) break;
    const ft = xml.indexOf(">", i), n = Number(/\br="(\d+)"/.exec(xml.slice(i, ft))[1]); if (n <= hdr) break;
    if (tope && n > tope) { fin = i; continue; }   // v32: renglones provisionales (de un Repventas incompleto) no cuentan como último
    if (xml[ft - 1] !== "/") {
      const fila = leerFilaXml(xml.slice(i, xml.indexOf("</row>", i) + 6), ss), fe = fila.get(cF), x = fila.get(cX);
      const f = fe && typeof fe.v === "number" ? aFecha(fe.v) : null;
      if (f && f.getUTCFullYear() > 2000 && x && x.v !== null && String(x.v).trim() !== "") return { n, fila };
    }
    fin = i;
  }
  return { n: hdr, fila: new Map() };
}
// columnas de la sucursal → columnas del maestro: por campo conocido, luego por título, luego misma posición
function emparejar(encS, encM, defs) {
  const cS = mapa(encS, defs), cM = mapa(encM, defs), par = new Map(), usadosM = new Set();
  for (const k of Object.keys(cS)) if (cM[k] !== undefined && !usadosM.has(cM[k])) { par.set(cS[k], cM[k]); usadosM.add(cM[k]); }
  const n = Math.max(encS.length, encM.length);
  for (let c = 0; c < n; c++) { if (par.has(c) || !encS[c]) continue; const j = encM.findIndex((t, i) => t === encS[c] && !usadosM.has(i)); if (j >= 0) { par.set(c, j); usadosM.add(j); } }
  for (let c = 0; c < Math.max(encS.length, 40); c++) { if (par.has(c) || usadosM.has(c)) continue; par.set(c, c); usadosM.add(c); }
  return par;
}
// estilo «revisar»: copia de cada estilo usado con relleno amarillo (se agrega una vez al styles.xml)
async function estiloRevisar(zip) {
  const p = "xl/styles.xml"; let xml = await zip.file(p).async("string");
  const mF = /<fills count="(\d+)">([\s\S]*?)<\/fills>/.exec(xml); if (!mF) return null;
  const fillId = (mF[2].match(/<fill>|<fill\b[^>]*>/g) || []).length;
  xml = xml.replace(mF[0], `<fills count="${fillId + 1}">${mF[2]}<fill><patternFill patternType="solid"><fgColor rgb="FFFFE97A"/><bgColor indexed="64"/></patternFill></fill></fills>`);
  const mX = /<cellXfs count="(\d+)">([\s\S]*?)<\/cellXfs>/.exec(xml); if (!mX) return null;
  const xfs = mX[2].match(/<xf\b[^>]*\/>|<xf\b[^>]*>[\s\S]*?<\/xf>/g) || [];
  const nuevos = [], mapa = new Map();
  const de = (s) => { const k = s === null ? 0 : Number(s); if (mapa.has(k)) return mapa.get(k);
    let x = xfs[k] || xfs[0] || '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>';
    x = x.replace(/\bfillId="\d+"/, `fillId="${fillId}"`); if (!/\bfillId=/.test(x)) x = x.replace("<xf", `<xf fillId="${fillId}"`);
    x = /\bapplyFill=/.test(x) ? x.replace(/\bapplyFill="\d"/, 'applyFill="1"') : x.replace("<xf", '<xf applyFill="1"');
    const id = xfs.length + nuevos.length; nuevos.push(x); mapa.set(k, id); return id; };
  const cerrar = () => { if (!nuevos.length) return; zip.file(p, xml.replace(mX[0], `<cellXfs count="${xfs.length + nuevos.length}">${mX[2]}${nuevos.join("")}</cellXfs>`)); };
  return { de, cerrar };
}
// pinta de amarillo los renglones r (números de fila del XML)
function pintarFilas(xml, filas, est) {
  for (const n of filas) {
    const i = xml.indexOf(`<row r="${n}"`); if (i < 0) continue; const ft = xml.indexOf(">", i); if (xml[ft - 1] === "/") continue; const fin = xml.indexOf("</row>", i);
    const fila = xml.slice(ft + 1, fin).replace(/<c\b([^>]*?)(\/?)>/g, (mm, at, cierre) => { const s = attr(at, "s"), ns = est.de(s); return `<c${s === null ? at + ` s="${ns}"` : at.replace(/\bs="\d+"/, `s="${ns}"`)}${cierre}>`; });
    xml = xml.slice(0, ft + 1) + fila + xml.slice(fin);
  }
  return xml;
}
const mismo = (a, b) => (typeof a === "number" && typeof b === "number" ? Math.abs(a - b) < 0.01 : norm(a) === norm(b));
/* v32: renglones provisionales. Cuando el corte de SICAR trae ventas con algo vacío (asesor, origen, forma de pago), el Repventas «incompleto»
 * también entra al maestro para que cuente en el ranking. Esos renglones quedan marcados con un nombre definido oculto del libro
 * (uno por hoja: apunta al primer renglón provisional). En la siguiente juntada se vuelven a escribir desde ahí con lo que traiga el Repventas
 * (el incompleto otra vez, o el ya completado); si el archivo no alcanza a cubrirlos (es más viejo), se dejan como están. */
const provNombre = (suc, tipo) => "_nm_prov_" + suc + "_" + tipo;
function provLeer(wb, nm) {
  const m = new RegExp(`<definedName\\b[^>]*\\bname="${nm}"[^>]*>([^<]*)</definedName>`).exec(wb); if (!m) return 0;
  const r = /\$(\d+)\s*$/.exec(decodeXml(m[1])); return r ? Number(r[1]) : 0;
}
function provPoner(wb, nm, hoja, n) {
  wb = wb.replace(new RegExp(`<definedName\\b[^>]*\\bname="${nm}"[^>]*>[^<]*</definedName>`), "").replace(/<definedNames>\s*<\/definedNames>/, "");
  if (!n) return wb;
  const tag = `<definedName name="${nm}" hidden="1">${esc("'" + String(hoja).replace(/'/g, "''") + "'!$A$" + n)}</definedName>`;
  if (/<definedNames>/.test(wb)) return wb.replace("<definedNames>", "<definedNames>" + tag);
  // orden del esquema: sheets, functionGroups, externalReferences, definedNames, calcPr…
  let pos = -1; for (const t of ["</sheets>", "</functionGroups>", "</externalReferences>"]) { const i = wb.indexOf(t); if (i >= 0) pos = Math.max(pos, i + t.length); }
  if (pos < 0) return wb;
  return wb.slice(0, pos) + "<definedNames>" + tag + "</definedNames>" + wb.slice(pos);
}
// hasta qué día tiene el maestro cada sucursal (fecha del último renglón de su hoja VTAS)
async function fechasMaestro(JSZip, maestroBuf) {
  const zip = await JSZip.loadAsync(maestroBuf);
  const wbXml = await zip.file("xl/workbook.xml").async("string"), rels = await zip.file("xl/_rels/workbook.xml.rels").async("string");
  const ss = zip.file("xl/sharedStrings.xml") ? textosCompartidos(await zip.file("xl/sharedStrings.xml").async("string")) : [];
  const hojas = [...wbXml.matchAll(/<sheet\b[^>]*>/g)].map((m) => ({ nombre: decodeXml(attr(m[0], "name")), id: attr(m[0], "r:id") }));
  const res = {};
  for (const [suc, re] of Object.entries(HOJAS_MAESTRO)) {
    const h = hojas.find((x) => re.test(x.nombre.trim()) && /vta/i.test(x.nombre)); if (!h) continue;
    const t = attr(new RegExp(`<Relationship\\b[^>]*\\bId="${h.id}"[^>]*>`).exec(rels)[0], "Target"), p = t.startsWith("/") ? t.slice(1) : "xl/" + t.replace(/^\.\.\//, "");
    const xml = await zip.file(p).async("string"), iM = infoHojaXml(xml, ss, ["folio", "con iva"]); if (!iM.hdr) continue;
    const cM = mapa(iM.enc, DEF_V), u = ultimoXml(xml, ss, iM.hdr, cM.fecha ?? 4, cM.art ?? 8), fe = u.fila.get(cM.fecha ?? 4);
    if (fe && typeof fe.v === "number") res[suc] = aFecha(fe.v);
  }
  return res;
}
async function juntar(JSZip, XLSX, maestroBuf, archivos, avisar) {
  _X = XLSX; const aviso = avisar || (() => {});
  const zip = await JSZip.loadAsync(maestroBuf);
  const wbXml = await zip.file("xl/workbook.xml").async("string"), rels = await zip.file("xl/_rels/workbook.xml.rels").async("string");
  const ss = zip.file("xl/sharedStrings.xml") ? textosCompartidos(await zip.file("xl/sharedStrings.xml").async("string")) : [];
  const hojas = [...wbXml.matchAll(/<sheet\b[^>]*>/g)].map((m) => ({ nombre: decodeXml(attr(m[0], "name")), id: attr(m[0], "r:id") }));
  const ruta = (h) => { const t = attr(new RegExp(`<Relationship\\b[^>]*\\bId="${h.id}"[^>]*>`).exec(rels)[0], "Target"); return t.startsWith("/") ? t.slice(1) : "xl/" + t.replace(/^\.\.\//, ""); };
  const resumen = [], est = await estiloRevisar(zip);
  let wbOut = wbXml;   // v32: aquí van los marcadores de renglones provisionales
  for (const a of archivos) {
    const base = leerBase(XLSX, a.buf), suc = base.sucursal, re = HOJAS_MAESTRO[suc];
    const r0 = { suc, archivo: a.nombre, ventas: 0, pagos: 0, raros: 0, hasta: base.ultFecha, error: null, inc: !!a.inc, prov: 0 };
    resumen.push(r0);
    if (!re) { r0.error = "No sé de qué sucursal es."; continue; }
    const hV = hojas.find((h) => re.test(h.nombre.trim()) && /vta/i.test(h.nombre)), hP = hojas.find((h) => re.test(h.nombre.trim()) && /pago/i.test(h.nombre));
    if (!hV || !hP) { r0.error = "No encontré su hoja en el maestro."; continue; }
    aviso(suc);
    const wb = XLSX.read(a.buf, { type: a.buf instanceof Uint8Array || a.buf instanceof ArrayBuffer ? "array" : "buffer", cellFormula: true });
    for (const [tipo, hM, hS, defs, req, kF, kX] of [
      ["ventas", hV, base.V, DEF_V, ["folio", "con iva"], "fecha", "art"],
      ["pagos", hP, base.P, DEF_P, ["cobrado", "tipo pago"], "fecha", "nombre"]]) {
      const p = ruta(hM); let xml = await zip.file(p).async("string");
      const iM = infoHojaXml(xml, ss, req); if (!iM.hdr) { r0.error = "El maestro no tiene encabezado en " + hM.nombre; continue; }
      const cM = mapa(iM.enc, defs); if (cM.fecha === undefined) cM.fecha = 1;
      const cX = cM[kX] ?? cM.nombre ?? cM.unidad, ultReal = ultimoXml(xml, ss, iM.hdr, cM.fecha, cX);
      // v32: si la hoja trae renglones provisionales, el «último» es el de antes de ellos y lo nuevo los vuelve a escribir
      const nm = provNombre(suc, tipo), p0 = provLeer(wbOut, nm), hayProv = p0 > iM.hdr && p0 <= ultReal.n;
      const ult = hayProv ? ultimoXml(xml, ss, iM.hdr, cM.fecha, cX, p0 - 1) : ultReal, nProv = hayProv ? ultReal.n - ult.n : 0;
      if (p0 && !hayProv) wbOut = provPoner(wbOut, nm, null, 0);   // marcador que ya no apunta a nada
      // renglones de la sucursal después del último que ya tiene el maestro
      const ws = wb.Sheets[hS.nombre], encS = buscarHoja({ SheetNames: [hS.nombre], Sheets: { [hS.nombre]: ws } }, req.map((q) => q)).enc;
      const cS = hS.cols, val = (r, c) => { const x = c === undefined ? null : celda(ws, r, c); return x ? x.v : null; };
      const g = (fila, k) => { const c = cM[k]; const x = c === undefined ? null : fila.get(c); return x ? x.v : null; };
      const claves = tipo === "ventas" ? ["folio", "fecha", "venta"] : ["opventa", "cobrado", "fecha"];
      const esa = (r) => claves.every((k) => { const a1 = g(ult.fila, k), b1 = val(r, cS[k]); return a1 === null || a1 === undefined || (b1 !== null && mismo(a1, b1)); });
      let desde = -1;
      for (let r = hS.molde; r > hS.hdr; r--) if (esa(r)) { desde = r + 1; break; }
      const fU = aFecha(g(ult.fila, "fecha"));
      if (desde < 0) { // v51 (24-dic, Lerma): la agencia corrigió el monto o la fecha de ese renglón: se busca por su folio, de abajo hacia arriba y con fecha cercana
        const kF2 = tipo === "ventas" ? "folio" : "opventa", fo = Number(g(ult.fila, kF2));
        if (fo > 0) for (let r = hS.molde; r > hS.hdr; r--) { const f = aFecha(val(r, cS.fecha)); if (Number(val(r, cS[kF2])) === fo && (!f || !fU || Math.abs(f - fU) <= 45 * MS)) { desde = r + 1; break; } }
      }
      if (desde < 0) { // sin coincidencia: por fecha, de abajo hacia arriba (un renglón viejo con el año mal escrito no debe volver a meter meses de ventas)
        desde = hS.molde + 1;
        for (let r = hS.molde; r > hS.hdr; r--) { const f = aFecha(val(r, cS.fecha)); if (!f || !fU) continue; if (f > fU) desde = r; else break; }
      }
      if (desde > hS.molde) continue;
      // fórmulas del último renglón del maestro: esas columnas se quedan con su fórmula
      const formM = new Set([...ult.fila].filter(([, x]) => x.f).map(([c]) => c));
      const par = emparejar(encS, iM.enc, defs), filas = [];
      for (let r = desde; r <= hS.molde; r++) {
        const v = {}; let algo = 0; const soloFecha = new Set([cS.fecha, cS.mes, cS.sem]);
        for (const [cs, cm] of par) { if (formM.has(cm)) continue; const x = celda(ws, r, cs); if (!x || x.v === undefined || x.v === null || x.v === "") continue; if (typeof x.v === "string" && !x.v.trim()) continue; v[cm] = x.v instanceof Date ? serial(x.v) : x.v; if (!soloFecha.has(cs)) algo++; }
        if (algo >= 2) filas.push({ v, esc: {} });
      }
      if (!filas.length || filas.length < nProv) continue;   // v32: un archivo que no alcanza a cubrir lo provisional (es más viejo) no lo toca
      // señas para revisar: sin folio, sin monto, repetido
      const libreA = !iM.enc[0] && !ult.fila.has(0) && !filas.some((f) => f.v[0] !== undefined);
      const hueco = (x) => x === undefined || x === null || String(x).trim() === "";
      const anterior = new Map(); for (const [c, x] of ult.fila) if (!x.f) anterior.set(c, x.v);
      let previo = JSON.stringify(Object.fromEntries([...anterior].filter(([c]) => !formM.has(c)).map(([c, v]) => [c, typeof v === "number" ? Math.round(v * 100) / 100 : v])));
      const marcar = [];
      filas.forEach((f, i) => {
        const v = f.v, motivos = [];
        const clave = JSON.stringify(Object.fromEntries(Object.entries(v).map(([c, x]) => [c, typeof x === "number" ? Math.round(x * 100) / 100 : x])));
        if (tipo === "ventas") {
          if (hueco(v[cM.folio])) motivos.push("FALTA FOLIO");
          if (/moto/i.test(String(v[cM.tipo] ?? "")) && !(Number(v[cM.venta]) > 0)) motivos.push("MOTO SIN VENTA");
          if (/^moto/i.test(String(v[cM.tipo] ?? "").trim()) && hueco(v[cM.asesor ?? 1])) motivos.push("FALTA VENDEDOR");
        } else {
          if (hueco(v[cM.opventa])) motivos.push("FALTA FOLIO");
          if (hueco(v[cM.cobrado])) motivos.push("FALTA MONTO");
        }
        if (clave === previo) motivos.push("REPETIDO");
        previo = clave;
        // lo que se suma en esta vuelta va en amarillo. v57 (Fer 26-dic: «¿por qué dice revisar? ¿es un error?»): junto al vendedor solo se escribe algo si de verdad falta, y se dice qué
        marcar.push(ult.n + 1 + i); f.mal = motivos.length; if (libreA && motivos.length) v[0] = motivos.join(", ");
      });
      xml = insertarFilas(xml, ult.n, filas, iM.hdr - 1);
      if (marcar.length && est) xml = pintarFilas(xml, marcar, est);
      if (a.inc) wbOut = provPoner(wbOut, nm, hM.nombre, ult.n + 1); else if (hayProv) wbOut = provPoner(wbOut, nm, null, 0);
      if (a.inc) r0.prov += filas.length;
      zip.file(p, xml); r0[tipo] = filas.length - nProv; r0.raros = (r0.raros || 0) + filas.filter((f) => f.mal).length;
    }
  }
  if (est) est.cerrar();
  if (zip.file("xl/calcChain.xml")) {
    zip.remove("xl/calcChain.xml");
    zip.file("xl/_rels/workbook.xml.rels", rels.replace(/<Relationship\b[^>]*calcChain[^>]*\/>/, ""));
    const ct = await zip.file("[Content_Types].xml").async("string"); zip.file("[Content_Types].xml", ct.replace(/<Override\b[^>]*calcChain[^>]*\/>/, ""));
  }
  zip.file("xl/workbook.xml", /<calcPr\b/.test(wbOut) ? wbOut.replace(/<calcPr\b(?![^>]*fullCalcOnLoad)/, '<calcPr fullCalcOnLoad="1"') : wbOut.replace("</workbook>", '<calcPr fullCalcOnLoad="1"/></workbook>'));
  aviso("guardando");
  return { u8: await zip.generateAsync({ type: "uint8array", compression: "DEFLATE", compressionOptions: { level: 6 } }), resumen };
}

/* ---------------- reporte automático con los cortes de SICAR (sin pantalla) ----------------
 * Hace lo mismo que la pantalla de Tramitar reporte: lo seguro se llena solo y lo demás queda vacío.
 * «completo» = ningún ticket con algo en amarillo (cliente, artículo, asesor y origen en motos, forma de pago, financiera). */
const NO_COBRA = ["TRASPASO", "REGALO", "CANCELADO"];
/* v42: vendedor y cómo llegó desde el mensaje de garantía (servidor gar_asig: por serie de la moto).
 * La venta es de quien ya tenía el número del cliente en su perfil; si nadie, de quien la tramitó. Si llegó por una Ana: PUBLICIDAD. */
const aplaste = (x) => norm(x).toUpperCase().replace(/[^A-Z]/g, "").replace(/(.)\1+/g, "$1");
function asesorDe(base, cuenta) {
  const w = String(cuenta || "").trim().split(/\s+/).pop(), k = aplaste(w); if (k.length < 3) return null;
  const ops = base.opciones.asesores || [];
  return ops.find((a) => aplaste(a) === k) || ops.find((a) => { const q = aplaste(a); return q.length >= 3 && (q.startsWith(k) || k.startsWith(q)); }) || null;
}
/* v50 (Fer 23-dic): lo que contestó la agencia en los cuadros de su compu al facturar (pc: 1). Se liga por número de ticket o de factura, y manda sobre lo demás:
 * vendedor y cómo llegó (tal cual lo eligieron), precio real (la diferencia con la factura es la nota de crédito) y la financiera con su ID. */
const FIN_RE = { MAXIKASH: /maxi|max id/, GALGO: /galgo|galdo/, ATRATO: /atrato/, COPPEL: /coppel/, AZTECA: /azteca/ };
function asigPc(base, o, r, x) {
  const ig = (l, v) => (l || []).find((a) => aplaste(a) === aplaste(v)) || null;
  if (x.asesor) r.asesor = ig(base.opciones.asesores, x.asesor) || asesorDe(base, x.asesor) || String(x.asesor).toUpperCase();
  if (x.origen) { const n = norm(x.origen); r.origen = ig(base.opciones.origenes, x.origen) || (base.opciones.origenes || []).find((a) => (/face/.test(n) && /face/.test(norm(a))) || (/recomend|refer/.test(n) && /recomend|refer/.test(norm(a))) || (/camb/.test(n) && /camb/.test(norm(a))) || (/tienda|piso/.test(n) && /tienda|piso|visita/.test(norm(a)))) || String(x.origen).toUpperCase(); }
  const dif = o.bruto - Number(x.precio || 0);
  if (Number(x.precio) > 0 && !(o.ncSicar > 0.5) && dif > 0.5 && dif <= o.bruto * NC_VALE_MAX) { r.nc = Math.round(dif * 100) / 100; if (!o.ncFalta) o.ncFalta = { monto: r.nc, tipo: "precio", seguro: 1 }; else o.ncFalta.monto = r.nc; o.nc = r.nc; }
  // v52 (Fer 26-dic, AODESV-53): si la agencia confirmó que pagaron la moto completa (enganche = precio) y no hay cheque, la transferencia es del cliente, no de una financiera
  if (o.pagosSicar && Number(x.precio) > 0 && Number(x.enganche) >= Number(x.precio) - 0.5 && !o.pagosSicar.some((q) => q.fp === "CH")) { o.pagosSicar.forEach((q) => { q.fin = false; }); o.preguntas = o.preguntas.filter((q) => q !== "fin"); }
  if (o.preguntas.includes("fin") && x.fin) {   // v55: si ya se sabe la financiera pero no el ID, se escribe el nombre y se queda pendiente solo el ID (Coppel y Azteca no llevan)
    const re = FIN_RE[String(x.fin).toUpperCase()], op = re && (base.opciones.financieras || []).find((a) => re.test(norm(a)));
    if (re) { r.fin = op || { MAXIKASH: "MAXI" }[String(x.fin).toUpperCase()] || String(x.fin).toUpperCase(); r.finId = String(x.finId || ""); r.sinId = !x.finId && /MAXI|GALGO|ATRATO/i.test(x.fin) ? 1 : 0; }
  }
}
function aplicarAsig(base, movs, resp, asig) {
  if (!Array.isArray(asig) || !asig.length) return 0;
  const S = (x) => String(x || "").toUpperCase().replace(/[^A-Z0-9]/g, ""); let n = 0;
  const fx = (x) => { const m = /^([A-Z]+)0*(\d+)$/.exec(S(x)); return m ? m[1] + m[2] : ""; };
  for (const o of movs) {
    if (o.cat !== "MOTO" || !resp[o.id]) continue;
    const pc = asig.find((x) => x.pc && ((x.fact && fx(x.fact) && fx(x.fact) === fx(o.fact)) || (Number(x.folio) > 0 && Number(x.folio) === Number(o.folio))));
    if (pc) { asigPc(base, o, resp[o.id], pc); n++; continue; }
    const c = S(o.cod || resp[o.id].serie); if (c.length < 6) continue;
    const a = asig.find((x) => { if (x.pc) return false; const z = S(x.serie); return z.length >= 6 && (z === c || z.endsWith(c) || c.endsWith(z)); }); if (!a) continue;
    const r = resp[o.id], v = asesorDe(base, a.asesor);
    if (v && !r.asesor) { r.asesor = v; n++; }
    if (/PUBLI/i.test(a.origen || "") && !r.origen) { const op = (base.opciones.origenes || []).find((x) => /publi|anuncio|face/i.test(x)); if (op) r.origen = op; }
  }
  return n;
}
function respInicial(base, movs) {
  const resp = {};
  for (const o of movs) {
    const s = supuestos(base, o, null), cobra = !NO_COBRA.includes(o.cat);
    resp[o.id] = { cat: s.cat, art: s.art, cod: s.cod, asesor: null, origen: null, pago: null,
      // público en general: en accesorios y refacciones casi siempre es así y se deja; en lo demás se pregunta el nombre
      cliente: /p[uú]blico en general/i.test(o.cliente) && !["ACCESORIO", "REFACCION"].includes(s.cat || o.cat) ? "" : o.cliente, nc: o.nc > 0.5 ? o.nc : "",
      pagos: cobra && !o.pagosSicar ? [{ tipo: "", monto: o.venta }] : [], fin: "", finId: "" };
  }
  return resp;
}
function faltanDe(base, o, r) {
  const lleno = (x) => x !== undefined && x !== null && String(x).trim() !== "", cobra = !NO_COBRA.includes(o.cat), moto = o.cat === "MOTO", f = [];
  if (cobra && o.cat !== "GESTORIA" && !lleno(r.cliente)) f.push("cliente");
  if (o.preguntas.includes("art") && !lleno(r.art)) f.push("art");
  if (moto && base.opciones.asesores.length && !lleno(r.asesor)) f.push("asesor");
  if (cobra && !o.pagosSicar && !(r.pagos || []).some((x) => lleno(x.tipo))) f.push("pago");
  if (o.preguntas.includes("fin") && !lleno(r.fin)) f.push("fin");
  else if (o.preguntas.includes("fin") && r.sinId && !lleno(r.finId)) f.push("ID");
  // v49 (Fer 17-dic, Santiago 925): una nota de crédito de más de media venta no es descuento (en todo el histórico la mayor es 20%); era lo de la financiera escrito en la casilla equivocada y la venta salía casi en cero
  if (moto && o.bruto > 0 && lleno(r.nc) && Number.isFinite(+r.nc) && +r.nc > o.bruto * NC_VALE_MAX) f.push("nc");
  if (moto && base.opciones.origenes.length && !lleno(r.origen)) f.push("origen");
  return f;
}
const MES_U = ["ENE", "FEB", "MAR", "ABR", "MAY", "JUN", "JUL", "AGO", "SEP", "OCT", "NOV", "DIC"];
// v27: el nombre lleva el día en que se generó (hora de México), no el de la última venta
const hoyMx = () => { const s = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Mexico_City", year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date()).split("-").map(Number); return new Date(Date.UTC(s[0], s[1] - 1, s[2])); };
const diaDe = (x) => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(x || "")); return m ? new Date(Date.UTC(+m[1], +m[2] - 1, +m[3])) : null; };   // «2026-12-09 14:16» → día
function nombreRep(nombreSuc, d) { const u = d || hoyMx(); return `REPVENTAS ${String(nombreSuc).toUpperCase()} ${u.getUTCDate()} ${MES_U[u.getUTCMonth()]} ${u.getUTCFullYear()}.xlsx`; }
function nombreSalida(nombreSuc) { return nombreRep(nombreSuc); }
/* el maestro lleva el día del Repventas más atrasado: si Lerma se subió el 7 y los demás el 8, dice 7 */
function diaMaestro(fechas) { const ds = (fechas || []).map((x) => (x instanceof Date ? x : diaDe(x))).filter(Boolean); return ds.length ? new Date(Math.min(...ds.map((d) => d.getTime()))) : hoyMx(); }
function nombreMaestro(d) { const u = d || hoyMx(); return `PROYECTO NOVAMOTOS ${u.getUTCFullYear()} ${u.getUTCDate()} ${MES_U[u.getUTCMonth()]}.xlsx`; }
function hojaCon(XLSX, u8, re) {
  const N = root.NM, wb = XLSX.read(u8, { type: "array" });
  for (const n of wb.SheetNames) { const r = N.hoja2d(XLSX, wb.Sheets[n]), arriba = r.slice(0, 8).map((x) => (x || []).join(" ")).join(" ").toUpperCase(); if (re.test(arriba)) return r; }
  return null;
}
/* v58: llena celdas VACÍAS de renglones que ya existen. datos = [{folio, fecha (Date o null), asesor, origen}] · cols = {folio, fecha, asesor, origen} (0-based) */
function llenarVacias(xml, ss, hdr, cols, datos, colOrigenes) {
  const porF = new Map(); for (const d of datos) if (d.folio > 0) porF.set(Number(d.folio), d); let n = 0;
  const out = xml.replace(/<row\b[^>]*?(?:\/>|>[\s\S]*?<\/row>)/g, (fila) => {
    if (!/<c\b/.test(fila)) return fila;
    const R = Number(/\br="(\d+)"/.exec(fila)[1]); if (R <= hdr) return fila;
    const c = leerFilaXml(fila, ss), fo = c.get(cols.folio), d = fo && porF.get(Number(fo.v)); if (!d) return fila;
    const fe = c.get(cols.fecha), f = fe && aFecha(fe.v); if (d.fecha && (!f || Math.abs(f - d.fecha) > 45 * MS)) return fila;   // folios repetidos de otro SICAR u otro año
    let x = fila; const pon = (col, t) => {
      if (col === undefined || !t) return; const y = c.get(col); if (y && (y.f || String(y.v ?? "").trim())) return;   // ya trae algo: se respeta
      const ref = colLet(col + 1) + R, nueva = (s) => `<c r="${ref}"${s ? ` s="${s}"` : ""} t="inlineStr"><is><t xml:space="preserve">${esc(t)}</t></is></c>`;
      const ya = new RegExp(`<c r="${ref}"([^>]*?)(?:/>|>[\\s\\S]*?</c>)`).exec(x);
      if (ya) x = x.slice(0, ya.index) + nueva(attr(ya[1], "s")) + x.slice(ya.index + ya[0].length);
      else { let pos = x.lastIndexOf("</row>"); for (const m of x.matchAll(/<c r="([A-Z]+)\d+"/g)) if (colNum(m[1]) > col + 1) { pos = m.index; break; } x = x.slice(0, pos) + nueva(null) + x.slice(pos); }
      n++; };
    pon(cols.asesor, d.asesor); if (!(colOrigenes || []).some((k) => { const y = c.get(k); return y && String(y.v ?? "").trim(); })) pon(cols.origen, d.origen);
    return x;
  });
  return { xml: out, n };
}
async function abrirLibro(JSZip, buf) {
  const zip = await JSZip.loadAsync(buf), wbXml = await zip.file("xl/workbook.xml").async("string"), rels = await zip.file("xl/_rels/workbook.xml.rels").async("string");
  const ss = zip.file("xl/sharedStrings.xml") ? textosCompartidos(await zip.file("xl/sharedStrings.xml").async("string")) : [];
  const hojas = [...wbXml.matchAll(/<sheet\b[^>]*>/g)].map((m) => ({ nombre: decodeXml(attr(m[0], "name")), id: attr(m[0], "r:id") }));
  const ruta = (h) => { const t = attr(new RegExp(`<Relationship\\b[^>]*\\bId="${h.id}"[^>]*>`).exec(rels)[0], "Target"); return t.startsWith("/") ? t.slice(1) : "xl/" + t.replace(/^\.\//, ""); };
  return { zip, ss, hojas, ruta, cerrar: () => zip.generateAsync({ type: "uint8array", compression: "DEFLATE", compressionOptions: { level: 6 } }) };
}
// qué falta en los renglones ya escritos de los últimos 45 días y qué ya se sabe de ellos. {pone: lo que se puede llenar, pide: lo que solo sabe la agencia}
function huecos(XLSX, buf, asig) {
  const b = leerBase(XLSX, buf), ws = XLSX.read(buf, { type: "array" }).Sheets[b.V.nombre], pone = [], pide = [], C = b.V.cols;
  const val = (r, c) => { const x = c === undefined ? null : celda(ws, r, c); return x && x.v !== undefined ? x.v : null; }, vac = (x) => x === null || String(x).trim() === "";
  const fx = (x) => { const m = /^([A-Z]+)0*(\d+)$/.exec(String(x || "").toUpperCase().replace(/[^A-Z0-9]/g, "")); return m ? m[1] + m[2] : ""; };
  for (let r = b.V.hdr + 1; r <= b.V.molde; r++) {
    const f = aFecha(val(r, C.fecha)), cat = categoria(val(r, C.tipo)), fo = Number(val(r, C.folio)); if (!f || !cat || f < new Date(b.ultFila - 45 * MS) || f > b.ultFila || !(Number(val(r, C.venta)) > 0 || cat === "REGALO")) continue;
    const sinA = vac(val(r, C.asesor)), sinO = cat === "MOTO" && C.origen !== undefined && vac(val(r, C.origen)); if (!sinA && !sinO && fo) continue;
    const fac = String(val(r, C.fact) || ""), x = cat === "MOTO" ? (asig || []).find((y) => (fx(y.fact) && fx(y.fact) === fx(fac)) || (Number(y.folio) > 0 && Number(y.folio) === fo)) : null, d = { folio: fo || 0, fecha: f, fact: fac, art: String(val(r, C.art) || "") };
    if (x) { const q = {}; asigPc(b, { bruto: 0, preguntas: [] }, q, { asesor: x.asesor, origen: x.origen }); if (sinA && q.asesor) d.asesor = q.asesor; if (sinO && q.origen) d.origen = q.origen; }
    if (sinA && !d.asesor && b.asesorTipo[cat]) d.asesor = b.asesorTipo[cat];
    if (d.asesor || d.origen) pone.push(d);
    const falta = [cat === "MOTO" && !fo ? "folio" : "", sinA && !d.asesor && (cat === "MOTO" || cat === "SERVICIO") ? "vendedor" : "", sinO && !d.origen ? "origen" : ""].filter(Boolean); if (falta.length && f <= b.ultFila && f.getUTCMonth() === b.ultFila.getUTCMonth()) pide.push(Object.assign({}, d, { falta }));
  }
  return { base: b, pone, pide };
}
async function completar(JSZip, XLSX, buf, asig) {
  const h = huecos(XLSX, buf, asig); if (!h.pone.length) return { n: 0, pide: h.pide };
  const L = await abrirLibro(JSZip, buf), p = L.ruta(L.hojas.find((x) => x.nombre === h.base.V.nombre)), z = llenarVacias(await L.zip.file(p).async("string"), L.ss, h.base.V.hdr + 1, h.base.V.cols, h.pone);
  if (!z.n) return { n: 0, pide: h.pide }; L.zip.file(p, z.xml); return { n: z.n, pide: h.pide, u8: await L.cerrar() };
}
// el maestro ya trae esos renglones: se le llenan las mismas celdas vacías con lo que hoy dice el Repventas. sucs = [{buf}]
async function completarMaestro(JSZip, XLSX, maestro, archivos) {
  const L = await abrirLibro(JSZip, maestro); let n = 0;
  for (const a of archivos) {
    const b = leerBase(XLSX, a.buf), h = L.hojas.find((x) => HOJAS_MAESTRO[b.sucursal] && HOJAS_MAESTRO[b.sucursal].test(x.nombre.trim()) && /vta/i.test(x.nombre)); if (!h) continue;
    const ws = XLSX.read(a.buf, { type: "array" }).Sheets[b.V.nombre], val = (r, c) => { const x = c === undefined ? null : celda(ws, r, c); return x && x.v !== undefined && !x.f ? x.v : null; }, C = b.V.cols, D = [];
    for (let r = b.V.hdr + 1; r <= b.V.molde; r++) { const f = aFecha(val(r, C.fecha)), fo = Number(val(r, C.folio)); if (f && fo && f >= new Date(b.ultFila - 45 * MS)) D.push({ folio: fo, fecha: f, asesor: String(val(r, C.asesor) ?? "").trim(), origen: String(val(r, C.origen) ?? "").trim() }); }
    const p = L.ruta(h), xml = await L.zip.file(p).async("string"), iM = infoHojaXml(xml, L.ss, ["folio", "con iva"]); if (!iM.hdr) continue;
    const cM = mapa(iM.enc, DEF_V); if (cM.asesor === undefined) cM.asesor = 1;
    const wsS = XLSX.read(a.buf, { type: "array" }).Sheets[b.V.nombre], encS = buscarHoja({ SheetNames: ["x"], Sheets: { x: wsS } }, ["folio", "con iva"]).enc, par = emparejar(encS, iM.enc, DEF_V); cM.origen = C.origen === undefined ? undefined : par.get(C.origen);
    const z = llenarVacias(xml, L.ss, iM.hdr, cM, D); if (z.n) { L.zip.file(p, z.xml); n += z.n; }
  }
  return { n, u8: n ? await L.cerrar() : maestro };
}
async function autoArmar(JSZip, XLSX, rep, ven, ing, nombreSuc, precios, previas, asig) {
  const N = root.NM, b = leerBase(XLSX, rep), mia = sucursalDe(nombreSuc);
  if (b.sucursal && mia && b.sucursal !== mia) return { error: "El Repventas es de otra sucursal (" + b.sucursal + ")." };
  const rv = hojaCon(XLSX, ven, /UTILIDADES POR VENTAS/); if (!rv) return { error: "El archivo de ventas no es «Utilidades por ventas»." };
  const { df } = N.leerUtilidad(rv); N.ligarNC(df);
  const ri = ing ? hojaCon(XLSX, ing, /UTILIDADES POR INGRESOS/) : null, mi = ri ? N.leerIngresos(ri) : null;
  const mal = revisarUtilidad(df, b); if (mal) return { error: mal };
  const lista = (ms) => (mi && Array.isArray(previas) ? ncFaltantes(df, mi, ncNuevas(ms), previas) : null);   // v34: null = no se pudo calcular (sin ingresos o sin la lista anterior): no se toca el aviso
  const movs = nuevos(df, b, mi, precios); if (!movs.length) return { nada: true, maxFolio: b.maxFolio, ncf: lista([]) };
  const resp = respInicial(b, movs); aplicarAsig(b, movs, resp, asig);
  for (const o of movs) if (b.asesorTipo[o.cat] && !resp[o.id].asesor) resp[o.id].asesor = b.asesorTipo[o.cat];   // v58
  const faltan = movs.filter((o) => o.preguntas.length).map((o) => ({ folio: o.folio, cat: o.cat, f: faltanDe(b, o, resp[o.id]) })).filter((x) => x.f.length);
  const u8 = await escribir(JSZip, rep, b, movs, resp);
  return { completo: !faltan.length, faltan, u8, nombre: nombreSalida(nombreSuc, movs), movs: movs.length, primerFolio: movs[0].folio, ultFolio: movs[movs.length - 1].folio, ncf: lista(movs), ncAplicadas: movs.filter((o) => o.ncFalta).length };
}

root.TREPM = { hoyMx, diaDe, nombreRep, diaMaestro, nombreMaestro, adelgazar, juntar, fechasMaestro, leerBase, revisarUtilidad, sucursalDe, nuevos, ligarOrdenes, sugerencias, supuestos, renglones, escribir, moverFormula, categoria, norm, serial,
  respInicial, aplicarAsig, asigPc, asesorDe, faltanDe, nombreSalida, hojaCon, autoArmar, huecos, completar, completarMaestro, precioDe, faltaNC, ncFaltantes, ncNuevas, finNetos };
if (typeof module !== "undefined" && module.exports) module.exports = root.TREPM;
})(typeof window !== "undefined" ? window : globalThis);

/* Tramitar reporte · pantalla
 * TREP.montar(elemento, { sucursal: "LER", nombre: "Lerma", api: (op, datos) => Promise, sucursales?: { LER: "Lerma", ... } })
 * Con «sucursales» aparece un selector arriba (para quien maneja varias); sin él, la sucursal es la del perfil.
 * Dos botones (REPVENTAS y archivos de SICAR) y luego una tarjeta por ticket con opciones ya marcadas. */
(function (root) {
"use strict";
const LIBS = {
  XLSX: "https://cdn.jsdelivr.net/npm/xlsx@0.18.5/dist/xlsx.full.min.js",
  JSZip: "https://cdn.jsdelivr.net/npm/jszip@3.10.1/dist/jszip.min.js",
  ExcelJS: "https://cdn.jsdelivr.net/npm/exceljs@4.4.0/dist/exceljs.min.js",
  PDFLib: "https://cdn.jsdelivr.net/npm/pdf-lib@1.17.1/dist/pdf-lib.min.js",
};
const MESES_L = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"];
/* v66 (Fer 31-dic): a qué mes va un ticket. Manda su fecha; si es de más de un mes antes de que se subió (se subió tarde o se leyó mal), va en el mes en que se subió */
function mesTicket(x) {
  const su = x.subido ? new Date(x.subido - 6 * 3600e3).toISOString().slice(0, 7) : "", f = /^\d{4}-\d{2}-\d{2}/.test(String(x.fecha || "")) ? String(x.fecha).slice(0, 7) : "";
  if (!f) return su; if (!su) return f;
  const n = (k) => Number(k.slice(0, 4)) * 12 + Number(k.slice(5, 7)), d = n(su) - n(f);
  return d > 1 || d < 0 ? su : f;
}
/* v66: un solo PDF por mes: el formato de reembolso al frente y atrás cada factura original, en el mismo orden */
async function reembolsoPdf(L, o) {   // o: { titulo, con, sin, pdf: Map(ticket → Uint8Array) }
  const doc = await L.PDFDocument.create(), F = await doc.embedFont(L.StandardFonts.Helvetica), B = await doc.embedFont(L.StandardFonts.HelveticaBold), N = L.rgb(0.1, 0.1, 0.1), G = L.rgb(0.45, 0.45, 0.45), LN = L.rgb(0.75, 0.75, 0.75);
  const W = 792, H = 612, MX = 36, ok = new Set(F.getCharacterSet()), T = (v) => [...String(v == null ? "" : v)].map((c) => (ok.has(c.codePointAt(0)) ? c : " ")).join("").replace(/\s+/g, " ").trim();
  const cabe = (t, f, z, w) => { t = T(t); if (f.widthOfTextAtSize(t, z) <= w) return t; while (t && f.widthOfTextAtSize(t + "...", z) > w) t = t.slice(0, -1); return t + "..."; };
  const mon = (v) => "$" + (Number(v) || 0).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 }), dia = (s) => { const q = String(s || "").slice(0, 10).split("-"); return q.length === 3 ? q[2] + "/" + q[1] + "/" + q[0].slice(2) : ""; };
  let pg = doc.addPage([W, H]), y = H - 42; const sig = (h) => { if (y - h < 36) { pg = doc.addPage([W, H]); y = H - 42; } };
  const tx = (t, x, f, z, c, w) => pg.drawText(w ? cabe(t, f, z, w) : T(t), { x, y, size: z, font: f, color: c || N }), der = (t, x, f, z) => { t = T(t); pg.drawText(t, { x: x - f.widthOfTextAtSize(t, z), y, size: z, font: f, color: N }); };
  tx(o.titulo, MX, B, 16); y -= 30;
  const fuera = [], malas = [], src = [], vistas = [];   // una factura que cubre varios tickets va una sola vez
  for (const x of o.con) { const b = o.pdf.get(x); if (!b) { fuera.push(x); continue; } if (vistas.some((v) => v.length === b.length && v.every((z, i) => z === b[i]))) continue; vistas.push(b); try { const d = await L.PDFDocument.load(b); src.push([x, d]); } catch (e) { malas.push(x); } }
  const bloque = (nom, xs, sinF) => {
    sig(60); tx(nom, MX, B, 11); y -= 16;
    [["FECHA", MX], ["ARTICULO", 178], ["EMISOR", 330], [sinF ? "SIN FACTURA PORQUE" : "FACTURA", 530]].forEach((c) => tx(c[0], c[1], B, 8, G)); der("MONTO", 168, B, 8); y -= 5;
    pg.drawLine({ start: { x: MX, y }, end: { x: W - MX, y }, thickness: 0.8, color: LN }); y -= 12;
    for (const x of xs) {
      sig(16); tx(dia(x.fecha), MX, F, 9); der(x.monto == null || x.monto === "" ? "falta" : mon(x.monto), 168, F, 9); tx(x.articulo || "", 178, F, 9, N, 146); tx(x.emisor || "", 330, F, 9, N, 194);
      const aviso = sinF ? String(x.motivo || "").replace(/^No se puede facturar:\s*/i, "").replace(/\s*\(Fer, [\d-]+\)\s*$/, "") : (x.factura || "") + (fuera.includes(x) ? "  (falta el PDF)" : malas.includes(x) ? "  (va aparte)" : "");
      if (!sinF) tx(aviso, 530, F, 9, N, W - MX - 530);
      else { const ps = T(aviso).split(" "); let l = ""; const ls = []; for (const q of ps) { if (F.widthOfTextAtSize((l + " " + q).trim(), 8) > W - MX - 530) { ls.push(l); l = q; } else l = (l + " " + q).trim(); } ls.push(l); ls.slice(0, 4).forEach((z, i) => { if (i) { y -= 10; sig(12); } tx(z, 530, F, 8); }); }
      y -= 5; pg.drawLine({ start: { x: MX, y }, end: { x: W - MX, y }, thickness: 0.4, color: LN }); y -= 11;
    }
    if (!xs.length) { tx("Ninguno", MX, F, 9, G); y -= 14; }
    sig(20); const t = xs.reduce((a, x) => a + (Number(x.monto) || 0), 0); tx("TOTAL", MX, B, 10); der(mon(t), 168, B, 10); y -= 30; return t;
  };
  const a = bloque("CON FACTURA", o.con, false), b = bloque("SIN FACTURA", o.sin, true);
  sig(30); tx("TOTAL A REEMBOLSAR", MX, B, 13); der(mon(a + b), W - MX, B, 13);
  for (const [x, d] of src) { try { (await doc.copyPages(d, d.getPageIndices())).forEach((q) => doc.addPage(q)); } catch (e) { malas.push(x); } }
  return { u8: await doc.save(), total: a + b, hojas: doc.getPageCount(), fuera, malas };
}
const PARTE = 1500000;                                   // tamaño de cada envío al servidor (caracteres base64)
const MESES = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];
const CSS = `
.trp{--trp-tx:var(--tx,#111);--trp-mu:var(--mu,#6e6e73);--trp-ln:var(--ln,#dce0e1);--trp-card:var(--card,#fff);--trp-ac:var(--accent,var(--marca,#1b9dda));--trp-soft:var(--sf2,#eff3f4);
  max-width:460px;margin:0 auto;padding:14px 32px 28px;display:flex;flex-direction:column;gap:12px;color:var(--trp-tx);font-size:16px}
.trp h2{font-size:22px;margin:4px 0 2px}
.trp .tb{display:flex;align-items:center;gap:12px;width:100%;min-height:64px;padding:12px 14px;border:1.5px solid var(--trp-ln);border-radius:14px;background:var(--trp-card);font:inherit;color:inherit;text-align:left;cursor:pointer}
.trp .tb b{display:block;font-size:17px}.trp .tb small{display:block;color:var(--trp-mu);font-size:13px;margin-top:2px}
.trp .tb .n{flex:none;width:32px;height:32px;border-radius:50%;display:grid;place-items:center;background:var(--trp-soft);font-weight:700}
.trp .tb.ok{border-color:var(--trp-ac)}.trp .tb.ok .n{background:var(--trp-ac);color:#fff}
.trp .tb:disabled{opacity:.45;cursor:default}
.trp .big{display:block;width:100%;min-height:54px;border:0;text-align:center;padding:0 16px;border-radius:12px;background:var(--trp-ac);color:#fff;font:inherit;font-size:17px;font-weight:700;cursor:pointer}
.trp .big:disabled{opacity:.5}
.trp .card{background:var(--trp-card);border:1px solid var(--trp-ln);border-radius:14px;padding:14px;display:flex;flex-direction:column;gap:12px}
.trp .mt b{display:block;font-size:28px;line-height:1.1;font-variant-numeric:tabular-nums}.trp .mt span{color:var(--trp-mu);font-size:14px}
.trp .lb{font-size:12px;font-weight:700;letter-spacing:.4px;color:var(--trp-mu);text-transform:uppercase;margin-bottom:6px}
.trp .ch{display:flex;flex-wrap:wrap;gap:8px}
.trp .ch button{min-height:42px;padding:0 14px;border:1.5px solid var(--trp-ln);border-radius:999px;background:var(--trp-card);font:inherit;font-size:15px;color:inherit;cursor:pointer;max-width:100%;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.trp .ch button[aria-pressed=true]{background:var(--trp-ac);border-color:var(--trp-ac);color:#fff}
.trp .tx{width:100%;height:46px;border:1.5px solid var(--trp-ln);border-radius:12px;padding:0 12px;font:inherit;font-size:16px;background:var(--trp-soft);color:inherit;box-sizing:border-box}
.trp .bar{height:5px;background:var(--trp-ln);border-radius:4px;overflow:hidden}.trp .bar i{display:block;height:100%;background:var(--trp-ac)}
.trp .err{color:#c2372b;font-weight:600;font-size:14px;margin:0;min-height:0}
.trp .lnk{align-self:center;background:none;border:0;color:var(--trp-mu);text-decoration:underline;font:inherit;font-size:14px;padding:8px;cursor:pointer}
.trp .msg{color:var(--trp-mu);font-size:14px;margin:0;text-align:center}
.trp .paso{font-size:13px;font-weight:700;color:var(--trp-ac);letter-spacing:.3px;margin:6px 0 -6px}
.trp .ar{display:flex;align-items:center;gap:10px}.trp .ar .cb{width:78px;text-align:right}
.trp .pl{flex:1;min-width:0;display:flex;align-items:center;gap:8px;min-height:56px;padding:0 12px;border:1.5px solid var(--trp-ln);border-radius:12px;background:var(--trp-card);font-size:17px;font-weight:600}
.trp .pl.ok{border-color:var(--trp-ac)}.trp .pl.no{border-style:dashed;color:var(--trp-mu);font-weight:500}
.trp .pl span{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.trp .pl i{flex:none;width:22px;height:22px;border-radius:50%;display:grid;place-items:center;font-style:normal;font-size:13px;background:var(--trp-soft);color:var(--trp-mu)}
.trp .pl.ok i{background:var(--trp-ac);color:#fff}
.trp .pl.inc{border:1.5px dashed #d9a400;background:#fff8e1;color:#7a5c00;cursor:pointer}.trp .pl.inc i{background:#f5c400;color:#fff}
.trp .incb{display:flex;gap:10px;justify-content:flex-end;margin:-4px 0 4px}
.trp .cb{flex:none;min-width:0;padding:0 2px 0 6px;min-height:56px;border:0;background:none;font:inherit;font-size:16px;font-weight:600;color:var(--trp-ac);cursor:pointer}
.trp .ls{display:flex;flex-direction:column;background:var(--trp-card);border:1px solid var(--trp-ln);border-radius:14px;overflow:hidden}
.trp .it{display:flex;align-items:center;gap:10px;width:100%;min-height:62px;padding:10px 14px;border:0;border-top:1px solid var(--trp-ln);background:none;font:inherit;color:inherit;text-align:left;cursor:pointer}
.trp .it:first-child{border-top:0}
.trp .it .tx1{flex:1;min-width:0}.trp .it b{display:block;font-size:16px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.trp .it small{display:block;color:var(--trp-mu);font-size:13px;margin-top:2px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.trp .it .fa{flex:none;font-size:12px;font-weight:700;color:#b45309;background:#fdf1dc;border-radius:999px;padding:4px 10px}
.trp .it .ed{flex:none;color:var(--trp-mu);font-size:20px}
.tkf{position:fixed;inset:0;z-index:99999;background:rgba(0,0,0,.9);display:flex;flex-direction:column;color:#fff;font:14px/1.4 system-ui,-apple-system,"Segoe UI",sans-serif}
.tkf .tkc{flex:1;min-height:0;overflow:auto;display:flex;padding:56px 12px 12px}.tkf .tkc>*{margin:auto}.tkf img{max-width:100%;max-height:100%;cursor:zoom-in;border-radius:4px}
.tkf.gr .tkc{display:block}.tkf.gr img{display:block;max-width:none;max-height:none;width:max(180%,900px);cursor:zoom-out}
.tkf small{flex:none;padding:10px 20px calc(14px + env(safe-area-inset-bottom));text-align:center;color:#d5dbe0;font-size:13px}
.tkf button{position:absolute;top:calc(8px + env(safe-area-inset-top));right:10px;width:44px;height:44px;border:0;border-radius:50%;background:rgba(255,255,255,.16);color:#fff;font-size:26px;line-height:1;cursor:pointer}
.trp .pie{position:sticky;bottom:0;padding:10px 0 4px;background:linear-gradient(to top,var(--bg,#f3f5f6) 75%,transparent)}
.trp .ch button.cb{border:0;background:none;color:var(--trp-ac);font-weight:600;padding:0 6px}
.trp.centro{min-height:calc(100vh - 40px);min-height:calc(100dvh - 40px);justify-content:center;box-sizing:border-box}
.trp button.pl{flex:none;min-height:64px;width:100%;font:inherit;font-size:17px;font-weight:600;color:inherit;cursor:pointer;text-align:left}
.trp .pl .dl{margin-left:auto;flex:none;color:var(--trp-ac);font-size:22px;font-weight:700}
.trp button:focus-visible,.trp input:focus-visible{outline:2px solid var(--trp-ac);outline-offset:2px}
.trp.ancho{max-width:none;padding:8px 10px 20px}
.trp .tw{overflow:auto;border:1px solid var(--trp-ln);border-radius:12px;background:var(--trp-card);max-height:calc(100vh - 230px);max-height:calc(100dvh - 230px)}
.trp .tg{border-collapse:separate;border-spacing:0;font-size:14px}
.trp .tg th{position:sticky;top:0;z-index:2;background:var(--trp-soft);color:var(--trp-mu);font-size:11px;font-weight:700;letter-spacing:.3px;text-transform:uppercase;text-align:left;padding:8px;white-space:nowrap}
.trp .tg td{border-top:1px solid var(--trp-ln);padding:5px 4px;vertical-align:top}
.trp .tg td.fx{padding:11px 8px;color:var(--trp-mu);white-space:nowrap;font-variant-numeric:tabular-nums}
.trp .tg td.fx b{display:block;color:var(--trp-tx)}.trp .tg td.fx small{font-size:12px}
.trp .tg th:first-child,.trp .tg td:first-child{position:sticky;left:0;z-index:1;background:var(--trp-card)}.trp .tg th:first-child{z-index:3;background:var(--trp-soft)}
.trp .tg input{height:38px;border:1.5px solid var(--trp-ln);border-radius:8px;padding:0 8px;font:inherit;font-size:16px;background:var(--trp-card);color:inherit;box-sizing:border-box}
.trp .tg input.falta{background:#fff6dc;border-color:#f0c36a}
.trp .ncf{align-self:center;text-align:center}.trp .ncf .lnk{color:#c2372b}.trp .ncf .ncl{font-size:13px;color:var(--trp-mu);line-height:1.8;font-variant-numeric:tabular-nums}.trp .ncf .ncl b{font-weight:600;color:var(--trp-tx)}
.trp .tg .ncn{display:block;color:#c2372b;font-size:11px;white-space:nowrap;padding:2px 2px 0}
.trp .tg .pl1{display:flex;gap:4px;align-items:center;margin-bottom:4px}.trp .tg .fxp{color:var(--trp-mu);white-space:nowrap;padding:4px 2px}
.trp .tg .mas,.trp .tg .x{border:0;background:none;color:var(--trp-ac);font:inherit;font-size:13px;font-weight:600;padding:2px 4px;cursor:pointer}.trp .tg .x{color:var(--trp-mu);font-size:18px}`;

function cargar(nombre) {
  if (root[nombre]) return Promise.resolve(root[nombre]);
  return new Promise((ok, mal) => { const s = document.createElement("script"); s.src = LIBS[nombre]; s.onload = () => (root[nombre] ? ok(root[nombre]) : mal(new Error("No cargó " + nombre))); s.onerror = () => mal(new Error("Sin conexión")); document.head.append(s); });
}
function h(tag, at, ...hijos) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(at || {})) { if (v === null || v === undefined || v === false) continue; if (k === "class") e.className = v; else if (k.startsWith("on")) e.addEventListener(k.slice(2), v); else e.setAttribute(k, v === true ? "" : v); }
  for (const x of hijos.flat()) if (x !== null && x !== undefined && x !== false) e.append(x.nodeType ? x : document.createTextNode(String(x)));
  return e;
}
const dinero = (x) => "$" + Math.round(x).toLocaleString("en-US");
const fechaCorta = (d) => `${d.getUTCDate()} ${MESES[d.getUTCMonth()]}`;
const aB64 = (u8) => { let s = ""; for (let i = 0; i < u8.length; i += 0x8000) s += String.fromCharCode.apply(null, u8.subarray(i, i + 0x8000)); return btoa(s); };
const deB64 = (b) => { const s = atob(b), u = new Uint8Array(s.length); for (let i = 0; i < s.length; i++) u[i] = s.charCodeAt(i); return u; };
const bonito = (t) => { const s = String(t).trim(); return s === s.toUpperCase() ? s.charAt(0) + s.slice(1).toLowerCase() : s; };

// ---- v34: aviso «Faltan N notas de crédito en SICAR». grupos = [{ nombre?, l: [{ folio, fecha, art, monto }] }]; tocar el aviso enseña cuáles ----
function ncAviso(grupos, abierto, alTocar) {
  const gs = (grupos || []).filter((g) => g && g.l && g.l.length), n = gs.reduce((s, g) => s + g.l.length, 0); if (!n) return null;
  const dia = (f) => { const d = root.TREPM.diaDe(f); return d ? fechaCorta(d) : ""; };
  return h("div", { class: "ncf" },
    h("button", { class: "lnk", type: "button", "aria-expanded": abierto ? "true" : "false", onclick: alTocar }, n === 1 ? "Falta 1 nota de crédito en SICAR" : `Faltan ${n} notas de crédito en SICAR`),
    abierto ? h("div", { class: "ncl" }, gs.flatMap((g) => [g.nombre ? h("div", {}, h("b", {}, g.nombre)) : null].concat(g.l.map((x) => h("div", {}, [x.folio, dia(x.fecha), bonito(x.art || ""), dinero(x.monto)].filter(Boolean).join(" · ")))))) : null);
}

// ---- copia de los archivos en el aparato (IndexedDB), compartida por Tramitar reporte y Juntar archivos ----
const cacheDb = () => new Promise((ok, no) => { try { const q = indexedDB.open("trp_juntar", 1); q.onupgradeneeded = () => q.result.createObjectStore("arch"); q.onsuccess = () => ok(q.result); q.onerror = () => no(q.error); } catch (e) { no(e); } });
const cacheGet = async (k) => { try { const d = await cacheDb(); return await new Promise((ok) => { const q = d.transaction("arch").objectStore("arch").get(k); q.onsuccess = () => ok(q.result || null); q.onerror = () => ok(null); }); } catch (e) { return null; } };
const cachePut = async (k, v) => { try { const d = await cacheDb(); await new Promise((ok) => { const t = d.transaction("arch", "readwrite"); t.objectStore("arch").put(v, k); t.oncomplete = ok; t.onerror = ok; }); } catch (e) { /* sin copia local */ } };

// v31: a veces una llamada al CRM se queda colgada sin contestar. Las de solo lectura se repiten solas a los 8 s (25 s si es un archivo grande) y gana la primera que conteste.
const LEE = /^(trep_info|trep_bajar|sicar_auto|sicar_bajar|jun_estado|nc_get|motos)$/;
function conRepuesto(api) {
  if (api._rep) return api;
  const f = (op, p) => {
    if (!LEE.test(op)) return api(op, p);
    return new Promise((ok, mal) => {
      let n = 1, mals = 0, fin = false, t = 0;
      const uno = () => api(op, p).then((r) => { if (!fin) { fin = true; clearTimeout(t); ok(r); } }, (e) => { mals++; if (!fin && mals >= n) { fin = true; clearTimeout(t); mal(e); } });
      t = setTimeout(() => { if (!fin) { n = 2; uno(); } }, op === "trep_bajar" ? 25000 : 8000);
      uno();
    });
  };
  f._rep = true; return f;
}
function montar(el, cfg) {
  cfg = Object.assign({}, cfg, { api: conRepuesto(cfg.api) });
  if (cfg.sucursales && !cfg.fija) {   // quien maneja varias sucursales: se queda en la última que eligió (v33: con cfg.fija ya no se elige; manda el perfil)
    let g = null; try { g = localStorage.getItem("trp_suc"); } catch (e) { /* sin almacenamiento */ }
    if (g && cfg.sucursales[g] && g !== cfg.sucursal) cfg = Object.assign({}, cfg, { sucursal: g, nombre: cfg.sucursales[g] });
  }
  if (!document.getElementById("trp-css")) document.head.append(h("style", { id: "trp-css" }, CSS));
  const NM = root.NM, M = root.TREPM, suc = cfg.sucursal, K = "trp_" + suc;
  const yo = {}; el._trp = yo;
  let mem = {}; try { mem = JSON.parse(localStorage.getItem(K) || "{}") || {}; } catch (e) { mem = {}; }
  const recordar = () => { try { localStorage.setItem(K, JSON.stringify(mem)); } catch (e) { /* sin almacenamiento */ } };
  const S = { ordenes: [], paso: "inicio", rep: null, repNombre: null, repDe: null, base: null, df: null, cat: null, movs: [], resp: {}, i: 0, err: "", msg: "", ocupado: false };

  // ---- servidor: guardar y traer el REPVENTAS por partes ----
  async function subirUnaVez(nombre, u8, tipo) {
    const b = aB64(u8), id = Date.now().toString(36), n = Math.ceil(b.length / PARTE), fids = [];
    for (let i = 0; i < n; i++) { const r = await cfg.api("trep_parte", { suc, id, i, n, parte: b.slice(i * PARTE, (i + 1) * PARTE) }); if (!r || r.ok === false) throw new Error((r && r.error) || "parte"); fids.push(r.fid || null); }
    const r = await cfg.api("trep_guardar", { suc, id, n, nombre, tipo, fids: fids.every(Boolean) ? fids : undefined });
    if (!r || r.ok === false) throw new Error((r && r.error) || "guardar");
    return r;
  }
  async function subir(nombre, u8, tipo) {
    let r; try { r = await subirUnaVez(nombre, u8, tipo); } catch (e) { await new Promise((ok) => setTimeout(ok, 2500)); r = await subirUnaVez(nombre, u8, tipo); }
    if (r && r.id) cachePut(suc, { id: r.id, nombre, u8 });
    return r;
  }
  async function bajar() {
    const tam = 6000000, p0 = await cfg.api("trep_bajar", { suc, i: 0, tam }); if (!p0 || !p0.n) return null;
    let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await cfg.api("trep_bajar", { suc, i, tam })).parte;
    return { nombre: p0.nombre, fecha: p0.fecha, u8: deB64(b) };
  }
  function descargar(nombre, u8) {
    if (cfg.descargar) return cfg.descargar(nombre, new Blob([u8], { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" }));
    const blob = new Blob([u8], { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" });
    const a = h("a", { href: URL.createObjectURL(blob), download: nombre }); document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 60000);
  }

  // ---- botón 1: REPVENTAS (el del CRM o uno nuevo) ----
  async function usarRep(u8, nombre, de) {
    const XLSX = await cargar("XLSX"), b = M.leerBase(XLSX, u8), mia = M.sucursalDe(cfg.nombre || suc);
    if (b.sucursal && mia && b.sucursal !== mia) throw new Error(`Ese Repventas es de ${bonito(b.sucursal.toUpperCase())}.` + (cfg.sucursales && !cfg.fija ? " Cambia la sucursal arriba." : ""));
    S.base = b; S.rep = u8; S.repNombre = nombre; S.repDe = de;
  }
  async function elegirRep(file) {   // v47 (Fer 15-dic): ya no se suben Repventas a mano; solo los automáticos (corte de SICAR)
    S.err = "Los reportes de ventas ya solo entran automáticos desde SICAR."; pintar(); return;
    await trabajar("Cargando…", async () => {
      const u8 = new Uint8Array(await file.arrayBuffer()); await usarRep(u8, file.name, "subido"); S.repSubido = M.hoyMx(); S.verRep = (S.verRep || 0) + 1;
      subir(file.name, u8, "subido").catch(() => { /* se vuelve a guardar al terminar */ });
    });
  }
  // ---- opcional: órdenes de servicio (Word) ----
  async function leerOrdenes(files) {
    const JSZip = await cargar("JSZip"); let n = 0;
    for (const f of files) {
      try { const z = await JSZip.loadAsync(await f.arrayBuffer()), d = z.file("word/document.xml"); if (!d) continue;
        const od = NM.leerOrden(await d.async("string")); if (od.nombre || od.trabajos.length) { S.ordenes.push(od); n++; } } catch (e) { /* no es Word */ }
    }
    return n;
  }
  async function agregarOrdenes(files) {
    await trabajar("Cargando…", async () => { if (!(await leerOrdenes(files))) throw new Error("Esa no es una orden de servicio."); });
  }
  // ---- botón 2: archivos de SICAR ----
  // cada cuadro acepta su reporte; si suben el otro, se acomoda solo en su cuadro
  async function elegirSicar(files, cual) {
    await trabajar("Cargando…", async () => {
      const XLSX = await cargar("XLSX"); const antes = { df: S.df, dfFecha: S.dfFecha, ing: S.ing };
      if (cual === "ing") { S.ing = null; S.ingAuto = null; } else { S.df = null; S.cat = null; S.dfAuto = null; }
      let otro = null, vino = false;
      const words = files.filter((f) => /\.docx$/i.test(f.name)); if (words.length) await leerOrdenes(words);
      for (const f of files.filter((x) => !/\.docx$/i.test(x.name))) {
        const wb = XLSX.read(new Uint8Array(await f.arrayBuffer()), { type: "array" });
        for (const nombre of wb.SheetNames) {
          const r = NM.hoja2d(XLSX, wb.Sheets[nombre]), arriba = r.slice(0, 8).map((x) => (x || []).join(" ")).join(" ").toUpperCase();
          if (/UTILIDADES POR VENTAS/.test(arriba)) { const { df } = NM.leerUtilidad(r); if (df.some((x) => x.doc === "Tickets")) { NM.ligarNC(df); S.df = df; S.dfFecha = df.reduce((m, x) => (x.fecha > m ? x.fecha : m), new Date(0)); vino = true; } break; }
          if (/UTILIDADES POR INGRESOS/.test(arriba)) { S.ing = NM.leerIngresos(r); vino = true; break; }
          if (/INVENTARIO\/UTILIDAD/.test(arriba)) { otro = "Ese es Inventario. Sube «Utilidades por ventas»."; break; }
          if (String((r[0] || [])[0] ?? "").trim().toUpperCase() === "CLAVE") { S.cat = NM.hojaObjetos(XLSX, wb.Sheets[nombre]).map((a) => ({ cod: String(a["CLAVE"] ?? "").trim(), desc: String(a["DESCRIPCION"] ?? "").trim(), costo: Number(a["PRECIO COMPRA"]) || 0, precio: Number(a["PRECIO 1"]) || 0 })).filter((a) => a.desc); break; }
          if (/REPORTE GENERAL DE COMPRAS|EXISTENCIAS/.test(arriba)) { otro = "Ese no es. Sube «Utilidades por ventas»."; break; }
        }
      }
      if (cual === "ing" && !S.ing && !vino) { S.ing = antes.ing; throw new Error("Ese no es. Sube «Utilidades por ingresos»."); }
      if (cual !== "ing" && !S.df && !vino) { if (otro) throw new Error(otro); throw new Error("Sube «Utilidades por ventas» de SICAR."); }
    });
  }
  // ---- «Rep ventas incompleto»: lo armó solo el corte de SICAR; le faltan datos (asesor, origen, cliente…) ----
  async function incDescargar() {
    await trabajar("Bajando…", async () => {
      const s2 = suc + "_inc", p0 = await cfg.api("trep_bajar", { suc: s2, i: 0, tam: 6000000 }); if (!p0 || !p0.n) { S.inc = null; throw new Error("Ya no está el incompleto."); }
      let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await cfg.api("trep_bajar", { suc: s2, i, tam: 6000000 })).parte;
      descargar(p0.nombre, deB64(b));
    });
  }
  // Si ya hay corte de SICAR (el del incompleto, o uno con ventas que el Repventas aún no trae), se carga solo en los dos cuadros con su hora (6:40 / 7:00)
  const horaCorte = (c) => { const m = /(\d{2})(\d{2})$/.exec(String(c || "")); if (!m) return ""; const hh = +m[1]; return `${hh > 12 ? hh - 12 : hh}:${m[2]} ${hh >= 12 ? "pm" : "am"}`; };
  async function esperaCorte(antes, hoyK, bueno) {
    S.pidiendoCorte = true; pintar();
    for (let k = 0; k < 8; k++) { await new Promise((ok) => setTimeout(ok, 5000)); if (S.paso !== "inicio" || (S.df && !S.dfAuto)) break;
      let c1 = null; try { c1 = await cfg.api("sicar_auto", { suc }); } catch (e) { c1 = null; }
      if (bueno(c1) && String(c1.corte || "") > antes && String(c1.corte).slice(0, 10) >= hoyK) { S.pidiendoCorte = false; S.df = null; S.ing = null; S.dfAuto = null; S.ingAuto = null; if (S.inc && S.inc.extra) S.inc.extra = null; return cargarCorte(); } }
    S.pidiendoCorte = false; pintar();
  }
  async function cargarCorte() {
    if (S.df || S.ing) return;   // v38: para todos los perfiles; sin pisar lo que se subió a mano
    for (let k = 0; S.trayendo && k < 120; k++) await new Promise((ok) => setTimeout(ok, 250));
    if (!S.base || S.df || S.ing || S.paso !== "inicio") return;
    let x = (S.inc && S.inc.extra) || null;
    // v38: el corte bueno más nuevo de Drive «SICAR automatico/<suc>» (trae todo el año hasta ese día). Sin corte válido: aviso y se suben a mano
    S.sinCorte = false;
    // v43: si el corte no es de hoy, se le pide uno nuevo a la compu de la sucursal (su programa lo sube en ~1 min) y se espera hasta 100 s
    const hoyK = M.hoyMx().toISOString().slice(0, 10), bueno = (c) => c && c.ok && c.ven && c.ing && !(c.estado && c.estado.estado === "error");
    if (!x || !x.ven) { S.cargandoCorte = true; pintar(); try { let c0 = null; try { c0 = await cfg.api("sicar_auto", { suc }); } catch (e) { c0 = null; }
        if (!(bueno(c0) && String(c0.corte || "").slice(0, 10) >= hoyK)) {
          // v44: se pide sin esperar; se usa de una vez el último corte bueno y, si la compu de la sucursal tiene su programa prendido, se cambia solo cuando llegue el nuevo
          if (!S.pidioCorte) { S.pidioCorte = 1; const antes = String((c0 && c0.corte) || "");
            Promise.resolve(cfg.api("sicar_pedir", { suc })).then((p) => { if (p && p.ok && p.agente) esperaCorte(antes, hoyK, bueno); }).catch(() => {}); } }
        const c = await cfg.api("sicar_auto", { suc, ultimoBueno: 1 }); const dC = c && M.diaDe(c.corte), dR = S.base.ultFecha instanceof Date ? S.base.ultFecha : null;
        x = c && c.ok && c.ven && c.ing && !(c.estado && c.estado.estado === "error") && (!dR || !dC || dC >= new Date(Date.UTC(dR.getUTCFullYear(), dR.getUTCMonth(), dR.getUTCDate()))) ? { ven: c.ven, ing: c.ing, corte: c.corte } : null; } catch (e) { x = null; } S.cargandoCorte = false; }
    if (!x || !x.ven) { if (!S.df && S.paso === "inicio") { S.sinCorte = true; pintar(); } return; }
    S.corteDe = x.corte || "";
    S.cargandoCorte = true; S.corteFalla = false; pintar();
    // v30: si falla (señal mala del cel), se intenta otra vez y, si tampoco, se avisa con «Reintentar»: antes los cuadros se quedaban vacíos sin decir nada
    let listo = false;
    for (let n = 0; n < 2 && !listo; n++) {
      try {
        const traer = async (fid) => { const p0 = await cfg.api("sicar_bajar", { suc, fid, i: 0 }); if (!p0 || !p0.ok) throw new Error("sicar");
          let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await cfg.api("sicar_bajar", { suc, fid, i })).parte; return deB64(b); };
        const XLSX = await cargar("XLSX"), rv = M.hojaCon(XLSX, await traer(x.ven), /UTILIDADES POR VENTAS/);
        const ri = x.ing ? M.hojaCon(XLSX, await traer(x.ing), /UTILIDADES POR INGRESOS/) : null;
        listo = true;
        if (S.df || S.ing || S.paso !== "inicio") break;   // mientras, subieron uno a mano
        if (rv) { const { df } = NM.leerUtilidad(rv); NM.ligarNC(df); S.df = df; S.dfFecha = df.reduce((m, y) => (y.fecha > m ? y.fecha : m), new Date(0)); S.dfAuto = horaCorte(x.corte) || "SICAR"; }
        if (ri) { S.ing = NM.leerIngresos(ri); S.ingAuto = horaCorte(x.corte) || "SICAR"; }
        if (!rv) listo = false;
      } catch (e) { if (!n) await new Promise((ok) => setTimeout(ok, 1500)); }
    }
    if (!S.df && !S.ing && S.paso === "inicio") S.corteFalla = !listo;
    S.cargandoCorte = false; pintar();
  }
  // v34: precios de Info (para ver a qué moto le falta la nota de crédito) y la lista de las que faltan
  function traerNc() {
    if (!S.precios) S.preciosP = cfg.api("motos").then((r) => { if (r && r.m && r.m.length) S.precios = r.m.filter((x) => x && x.p > 0).map((x) => ({ n: String(x.n), p: Number(x.p) })); }).catch(() => { /* sin precios: solo se detectan los vales */ });
    cfg.api("nc_get", {}).then((r) => { if (r && r.ok && r.nc) { S.ncf = (r.nc[suc] && r.nc[suc].l) || []; if (S.paso !== "tabla") pintar(); } }).catch(() => { /* sin aviso */ });
  }
  async function guardarNcf() {   // la lista se rehace con el Utilidad que se acaba de usar; uno viejo no pisa la del corte de hoy, y sin la lista anterior no se toca
    if (!S.df || !S.ing || !Array.isArray(S.ncf) || !S.dfFecha || S.dfFecha.getTime() < M.hoyMx().getTime() - 3 * 86400000) return;
    const l = M.ncFaltantes(S.df, S.ing, M.ncNuevas(S.movs, S.resp), S.ncf);
    try { const r = await cfg.api("nc_set", { suc, lista: l, corte: "CRM" }); if (r && r.ok) { S.ncf = l; pintar(); } } catch (e) { /* se actualiza en el siguiente corte */ }
  }
  async function empezar() {
    const mal = M.revisarUtilidad(S.df, S.base); if (mal) { S.err = mal; S.df = null; return pintar(); }
    if (!S.precios && S.preciosP) { S.ocupado = "Cargando…"; pintar(); await Promise.race([S.preciosP, new Promise((ok) => setTimeout(ok, 6000))]); S.ocupado = false; }
    S.movs = M.nuevos(S.df, S.base, S.ing, S.precios); if (S.ordenes.length) M.ligarOrdenes(S.movs, S.ordenes); S.i = 0;
    // Tabla: solo se llena lo seguro (SICAR y un artículo con el mismo precio y costo). Lo demás queda vacío y en amarillo.
    S.resp = M.respInicial(S.base, S.movs);
    if (!S.asig && S.asigP) await Promise.race([S.asigP, new Promise((ok) => setTimeout(ok, 4000))]);
    M.aplicarAsig(S.base, S.movs, S.resp, S.asig);   // v42: vendedor y origen del mensaje de garantía
    S.cola = S.movs.filter((o) => o.preguntas.length);
    if (!S.movs.length) { S.err = `No hay ventas nuevas después del folio ${S.base.maxFolio}.`; return pintar(); }
    S.paso = S.cola.length ? "tabla" : "fin"; pintar(); if (!S.cola.length) terminar();
  }
  async function terminar() {
    S.paso = "fin"; pintar();
    await trabajar("Generando…", async () => {
      const JSZip = await cargar("JSZip"), out = await M.escribir(JSZip, S.rep, S.base, S.movs, S.resp);
      const u = M.hoyMx(), nombre = M.nombreRep(cfg.nombre || suc, u);   // v27: día en que se generó
      S.salida = { nombre, u8: out, fecha: u }; descargar(nombre, out);
      await usarRep(out, nombre, "generado"); S.repSubido = u; S.verRep = (S.verRep || 0) + 1;
      await guardarSalida();
    });
    guardarNcf();
  }
  async function guardarSalida() {
    S.guardado = false;
    try { await subir(S.salida.nombre, S.salida.u8, "generado"); S.guardado = true; S.err = ""; } catch (e) { S.err = ""; }
    if (S.guardado && S.inc) {   // el bueno ya trae esos folios: el incompleto sobra
      const u = S.inc.extra && S.inc.extra.ult; if (!u || (S.base && S.base.maxFolio >= u)) { try { await cfg.api("trep_borrar", { suc: suc + "_inc" }); S.inc = null; } catch (e) { /* se borra en el siguiente corte */ } }
    }
  }
  async function trabajar(texto, fn) {
    S.ocupado = texto; S.err = ""; pintar();
    try { await fn(); } catch (e) { S.err = e && e.message ? e.message : String(e); }
    S.ocupado = false; pintar();
  }

  // ---- pantallas ----
  // se deja elegir cualquier archivo (en iPhone a veces sale gris el bueno); aquí se avisa si no es del tipo que sirve
  const tipoOk = (fs, re, que) => { const ok = fs.filter((f) => re.test(f.name || "")), mal = fs.length - ok.length; if (mal) { S.err = (mal === 1 && fs.length === 1 ? "Ese archivo no es " : "Algunos archivos no son ") + que + "."; pintar(); } return ok; };
  const P = {};
  P.inicio = () => {
    const f1 = h("input", { type: "file", hidden: true, onchange: (e) => { const fs = tipoOk([...e.target.files], /\.xls[xm]?$/i, "el Repventas en Excel"); e.target.value = ""; fs[0] && elegirRep(fs[0]); } });
    // «Otros (opcional)»: acepta cualquier archivo; las órdenes de Word se ligan a sus tickets
    const f3 = h("input", { type: "file", multiple: true, hidden: true, onchange: (e) => { const fs = [...e.target.files]; e.target.value = ""; const ws = fs.filter((f) => /\.docx$/i.test(f.name || "")); if (fs.length > ws.length) { S.err = (fs.length - ws.length === 1 ? "Ese archivo" : "Algunos archivos") + " todavía no los sé leer (solo órdenes de Word)."; pintar(); } ws.length && agregarOrdenes(ws); } });
    const f2 = h("input", { type: "file", multiple: true, hidden: true, onchange: (e) => { const fs = tipoOk([...e.target.files], /\.(xlsx?|xlsm|docx)$/i, "un reporte de SICAR (Excel o Word)"); e.target.value = ""; fs.length && elegirSicar(fs, "venta"); } });
    const f4 = h("input", { type: "file", multiple: true, hidden: true, onchange: (e) => { const fs = tipoOk([...e.target.files], /\.(xlsx?|xlsm)$/i, "un reporte de SICAR en Excel"); e.target.value = ""; fs.length && elegirSicar(fs, "ing"); } });
    const pedirSicar = () => (cfg.elegirSicar ? cfg.elegirSicar() : f2.click());
    const selector = cfg.sucursales && !cfg.fija ? h("select", { class: "tx", "aria-label": "Sucursal", onchange: (e) => { try { localStorage.setItem("trp_suc", e.target.value); } catch (x) { /* sin almacenamiento */ } montar(el, Object.assign({}, cfg, { sucursal: e.target.value, nombre: cfg.sucursales[e.target.value] })); } },
      Object.entries(cfg.sucursales).map(([k, n]) => h("option", { value: k, selected: k === suc }, n))) : null;
    const archivo = (listo, texto, vacio, accion, tocar) => h("div", { class: "ar" },
      h("div", Object.assign({ class: "pl" + (listo ? " ok" : " no") }, listo && tocar ? { title: "Descargar", style: "cursor:pointer", onclick: () => !S.ocupado && tocar() } : {}), h("span", {}, listo ? texto : vacio), h("i", { "aria-hidden": "true", style: "margin-left:auto" }, listo ? "✓" : "+")),
      accion ? h("button", { class: "cb", type: "button", disabled: !!S.ocupado, onclick: accion }, listo ? "Cambiar" : "Subir") : null);
    // el incompleto se ve en el cuadro del Repventas; tocar el nombre lo descarga
    const repCaja = S.inc && S.base ? h("div", { class: "ar" },
        h("div", { class: "pl ok", title: "Descargar", style: "cursor:pointer", onclick: () => !S.ocupado && incDescargar() }, h("span", {}, "RepVentas incompleto"), h("i", { "aria-hidden": "true", style: "margin-left:auto" }, "✓")),
        null)
      : archivo(!!S.base, S.base ? "RepVentas " + fechaCorta(S.repSubido || S.base.ultFecha) : "", S.trayendo ? "RepVentas…" : "RepVentas", null,
          () => S.rep && descargar(S.repNombre || M.nombreRep(cfg.nombre || suc, S.repSubido), S.rep));   // v27: tocar el archivo lo descarga
    // v38: sin botones de Utilidad: el corte de SICAR se jala solo; a mano solo si no hay corte (un link chico)
    const dc = M.diaDe(S.corteDe), cort = dc ? fechaCorta(dc) + (horaCorte(S.corteDe) ? " " + horaCorte(S.corteDe) : "") : "";
    const linea = S.df && S.ing ? h("p", { class: "msg", style: "font-size:13px;margin:10px 0 0;align-self:center" }, "SICAR " + (S.dfAuto ? cort || S.dfAuto : "subido") + " \u2713")
      : S.df && !S.ing ? h("button", { class: "lnk", type: "button", onclick: () => f4.click() }, "Falta «Utilidades por ingresos» · Subir")
      : null;
    // v40: sin corte no se dice nada arriba; «Subir a mano» va abajo de Otros (lo pidió Fer)
    const aMano = !S.df && S.sinCorte && !S.cargandoCorte ? h("button", { class: "lnk", type: "button", style: "align-self:center;margin-top:10px", onclick: pedirSicar }, "Subir a mano") : null;
    return [selector,
      repCaja, f1, f2, f4,
      h("div", { class: "ar" },
        h("div", { class: "pl" + (S.ordenes.length ? " ok" : " no") }, h("span", {}, S.ordenes.length ? `Otros · ${S.ordenes.length}` : "Otros (Opcional)"), h("i", { "aria-hidden": "true", style: "margin-left:auto" }, S.ordenes.length ? "✓" : "+")),
        h("button", { class: "cb", type: "button", disabled: !!S.ocupado, onclick: () => f3.click() }, "Subir")), f3, linea, aMano,
      S.ocupado ? h("p", { class: "msg" }, S.ocupado) : S.trayendo ? h("p", { class: "msg", style: "font-size:13px" }, S.base ? "Buscando uno más nuevo…" : "Trayendo Repventas…")
        // v45: ya no se dice «Buscando un corte más nuevo…»: se espera callado y, si llega, se cambia solo (Fer: se veía como que nunca terminaba)
        : S.cargandoCorte ? h("p", { class: "msg", style: "font-size:13px" }, "Trayendo corte de SICAR…")
        : S.corteFalla && !S.df ? h("button", { class: "lnk", type: "button", style: "color:#c2372b;align-self:center", onclick: () => cargarCorte() }, "No se pudo traer el corte de SICAR · Reintentar") : null, S.err ? h("p", { class: "err", role: "alert" }, S.err) : null,
      S.ocupado ? null : ncAviso([{ l: S.ncf }], S.ncVer, () => { S.ncVer = !S.ncVer; pintar(); }),
      h("button", { class: "big", type: "button", style: "width:auto;min-width:180px;align-self:center;padding:0 28px;margin-top:120px", disabled: !(S.base && S.df) || !!S.ocupado, onclick: empezar }, "Generar")];
  };
  // ---- tabla tipo Excel: un renglón por ticket; se escribe o se elige de la lista ----
  const cobra = (o) => !["TRASPASO", "REGALO", "CANCELADO"].includes(o.cat);
  const esMoto = (o) => o.cat === "MOTO";
  const lleno = (x) => x !== undefined && x !== null && String(x).trim() !== "";
  const netaDe = (o) => { const r = S.resp[o.id]; return cobra(o) ? o.bruto - (lleno(r.nc) && Number.isFinite(+r.nc) ? +r.nc : 0) : o.venta; };
  // qué falta en un ticket (lo que va en amarillo)
  const faltan = (o) => M.faltanDe(S.base, o, S.resp[o.id]);
  const totalFaltan = () => S.cola.reduce((n, o) => n + faltan(o).length, 0);
  P.tabla = () => {
    const b = S.base;
    const arts = [...new Set((b.historial || []).slice().reverse().map((a) => a.art))].slice(0, 400);
    const lista = (id, vals) => h("datalist", { id }, vals.map((v) => h("option", { value: v })));
    const listas = [lista("trp-v", b.opciones.asesores), lista("trp-p", b.opciones.pagos), lista("trp-o", b.opciones.origenes), lista("trp-f", (b.opciones.financieras || []).concat(b.fpEtq ? [b.fpEtq.TR] : []))];
    const boton = h("button", { class: "big", type: "button" });
    const revisar = () => { const n = totalFaltan(); boton.disabled = n > 0; boton.textContent = n ? `Faltan ${n}` : "Generar"; };
    boton.onclick = () => { if (!totalFaltan()) terminar(); };
    const marca = (inp, o, k) => { inp.classList.toggle("falta", faltan(o).includes(k)); revisar(); };
    const caja = (o, k, at, onval) => { const r = S.resp[o.id];
      const inp = h("input", Object.assign({ type: "text", value: r[k] ?? "", autocomplete: "off", "aria-label": k + " folio " + o.folio }, at));
      inp.addEventListener("input", () => { r[k] = inp.value.trim(); if (onval) onval(inp.value.trim()); marca(inp, o, k); });
      setTimeout(() => marca(inp, o, k)); return inp; };
    const filas = S.cola.map((o) => {
      const r = S.resp[o.id], td = (...x) => h("td", {}, ...x), fijo = (x) => h("td", { class: "fx" }, x);
      // artículo: se escribe o se elige; si existe en el historial, trae su código y su tipo
      let celArt;
      if (o.preguntas.includes("art")) {
        const dl = "trp-a-" + o.id, sug = M.sugerencias(b, o, S.cat, "").map((x) => x.art);
        celArt = td(caja(o, "art", { list: dl, placeholder: "Artículo", style: "width:200px" }, (v) => {
          const a = (b.historial || []).slice().reverse().find((x) => M.norm(x.art) === M.norm(v)) || (S.cat || []).map((x) => ({ art: x.desc, cod: x.cod })).find((x) => M.norm(x.art) === M.norm(v));
          r.art = v ? v.toUpperCase() === v ? v : v.toUpperCase() : ""; r.cod = a ? a.cod : null;
          if (a && ["MOTO", "ACCESORIO", "REFACCION", "SERVICIO"].includes(a.cat) && o.cat !== "GESTORIA") r.cat = a.cat;
        }), lista(dl, [...new Set(sug.concat(arts))]));
      } else celArt = fijo((o.art || (o.cat === "TRASPASO" ? "Traspaso" : o.cat === "REGALO" ? "Regalo" : "")) + (o.piezas ? " +" + (o.piezas.length - 1) : ""));
      // pagos: uno o varios (anticipo, financiera con ID, etc.)
      const pg = h("div", { class: "pg" });
      const pintaPagos = () => { pg.replaceChildren(...(r.pagos || []).map((x, i) => {
          const t = h("input", { type: "text", list: "trp-p", value: x.tipo, placeholder: "Pago", autocomplete: "off", "aria-label": "Pago folio " + o.folio, style: "width:130px" });
          const m = h("input", { type: "number", inputmode: "decimal", value: x.monto, "aria-label": "Monto folio " + o.folio, style: "width:92px" });
          t.addEventListener("input", () => { x.tipo = t.value.trim(); t.classList.toggle("falta", i === 0 && faltan(o).includes("pago")); revisar(); });
          m.addEventListener("input", () => { x.monto = m.value; x.editado = true; });
          setTimeout(() => t.classList.toggle("falta", i === 0 && faltan(o).includes("pago")));
          const quitar = i ? h("button", { type: "button", class: "x", "aria-label": "Quitar pago", onclick: () => { r.pagos.splice(i, 1); pintaPagos(); revisar(); } }, "×") : null;
          return h("div", { class: "pl1" }, t, m, quitar); }),
        h("button", { type: "button", class: "mas", onclick: () => { r.pagos.push({ tipo: "", monto: "" }); pintaPagos(); } }, "+ pago")); };
      // v34: con nota de crédito, la financiera se enseña ya neta (pagos + nota = factura)
      const fijos = h("div", { style: "display:contents" }), ncNum = () => (lleno(r.nc) && Number.isFinite(+r.nc) ? +r.nc : 0);
      const pintaFijos = () => { if (!o.pagosSicar) return; const neto = M.finNetos(o, ncNum());
        fijos.replaceChildren(...o.pagosSicar.map((x) => h("div", { class: "pl1 fxp" }, (x.fin ? "Financiera" : bonito(b.fpEtq[x.fp] || x.fp)) + " " + dinero(neto.has(x) ? neto.get(x) : x.monto)))); };
      let ncInp = null, venta = null;
      const ncNota = h("small", { class: "ncn" }, "Falta en SICAR"), ncMal = h("small", { class: "ncn", style: "white-space:normal;max-width:130px;display:none" }, "Es más de media venta: lo de la financiera no va aquí"),
        marcaNc = () => { ncNota.style.display = (o.ncFalta || o.ncSug) && ncNum() > 0.5 ? "block" : "none"; const mal = faltan(o).includes("nc"); ncMal.style.display = mal ? "block" : "none"; if (ncInp) ncInp.classList.toggle("falta", mal); };
      if (o.pagosSicar) {   // pagos que vienen de SICAR: fijos; si hubo financiera, se escribe cuál y su ID
        pintaFijos(); pg.append(fijos);
        if (o.preguntas.includes("fin")) {
          const idc = caja(o, "finId", { inputmode: "numeric", placeholder: "ID", style: "width:110px" }, (v) => { r.finId = v.replace(/\D/g, ""); });
          // si la «financiera» resultó ser transferencia del cliente, la nota calculada por precio ya no aplica (vuelve si se elige una financiera)
          const alFin = (v) => { if (!o.ncSug || r.ncTocada) return;
            r.nc = v && M.norm(v) !== M.norm(b.fpEtq.TR) ? o.ncSug.monto : ""; if (ncInp) ncInp.value = r.nc; if (venta) venta.textContent = dinero(netaDe(o)); pintaFijos(); marcaNc(); };
          pg.append(h("div", { class: "pl1" }, caja(o, "fin", { list: "trp-f", placeholder: "Financiera", style: "width:130px" }, alFin), idc));
        }
      } else if (cobra(o)) pintaPagos();
      venta = h("td", { class: "fx" }, dinero(netaDe(o)));
      ncInp = cobra(o) ? h("input", { type: "number", inputmode: "decimal", value: r.nc, placeholder: "0", "aria-label": "Nota de crédito folio " + o.folio, style: "width:84px",
        oninput: (e) => { r.nc = e.target.value; r.ncTocada = true; venta.textContent = dinero(netaDe(o)); pintaFijos(); marcaNc(); const p0 = (r.pagos || [])[0]; if (p0 && !p0.editado && r.pagos.length === 1) { p0.monto = netaDe(o); pintaPagos(); } revisar(); } }) : null;
      marcaNc();
      const nc = ncInp ? td(ncInp, ncNota, ncMal) : fijo("");
      return h("tr", {},
        fijo(h("b", {}, String(o.folio)), h("small", {}, fechaCorta(o.fecha))), venta,
        cobra(o) && o.cat !== "GESTORIA" ? td(caja(o, "cliente", { placeholder: "Cliente", style: "width:190px" })) : fijo(bonito(o.cliente || "")),
        celArt,
        b.opciones.asesores.length && o.preguntas.includes("asesor") ? td(caja(o, "asesor", { list: "trp-v", placeholder: esMoto(o) ? "Vendedor" : "", style: "width:120px" })) : fijo(""),
        cobra(o) ? td(pg) : fijo("—"), nc,
        esMoto(o) && b.opciones.origenes.length ? td(caja(o, "origen", { list: "trp-o", placeholder: "Cómo llegó", style: "width:130px" })) : fijo(""),
        esMoto(o) && !o.cod ? td(caja(o, "serie", { placeholder: "Serie", style: "width:150px" }, (v) => { r.serie = v.toUpperCase(); })) : fijo(esMoto(o) ? String(o.cod) : ""));
    });
    const tabla = h("div", { class: "tw" }, h("table", { class: "tg" },
      h("thead", {}, h("tr", {}, ["Folio", "Venta", "Cliente", "Artículo", "Vendedor", "Pago", "Nota créd.", "Cómo llegó", "Serie"].map((t) => h("th", {}, t)))),
      h("tbody", {}, filas)));
    setTimeout(revisar);
    return [...listas, tabla, h("div", { class: "pie" }, boton)];
  };
  P.fin = () => [S.ocupado ? h("p", { class: "msg" }, S.ocupado) :
      S.salida ? h("button", { class: "pl ok", type: "button", "aria-label": "Descargar " + S.salida.nombre, onclick: () => descargar(S.salida.nombre, S.salida.u8) },
        h("span", {}, "Repventas " + fechaCorta(S.salida.fecha)), h("span", { class: "dl", "aria-hidden": "true" }, "↓")) : null,
    !S.ocupado && S.salida ? h("button", { class: "big", type: "button", style: "width:auto;min-width:180px;align-self:center;padding:0 28px;margin-top:120px", onclick: () => descargar(S.salida.nombre, S.salida.u8) }, "Descargar") : null,
    !S.ocupado && S.salida && !S.guardado ? h("button", { class: "lnk", type: "button", style: "color:#c2372b", onclick: () => trabajar("Guardando…", guardarSalida) }, "No se guardó · Reintentar") : null,
    S.ocupado ? null : ncAviso([{ l: S.ncf }], S.ncVer, () => { S.ncVer = !S.ncVer; pintar(); }),
    S.err ? h("p", { class: "err", role: "alert" }, S.err) : null,
    h("button", { class: "lnk", type: "button", onclick: () => { Object.assign(S, { paso: "inicio", df: null, ing: null, dfAuto: null, ingAuto: null, ordenes: [], movs: [], err: "", msg: "", salida: null }); arranque(); } }, "Otro reporte")];

  function pintar() { if (el._trp !== yo) return;   // ya se cambió de sucursal: esta pantalla vieja ya no pinta
    el.replaceChildren(h("div", { class: "trp" + (S.paso === "inicio" || S.paso === "fin" ? " centro" : S.paso === "tabla" ? " ancho" : "") }, P[S.paso]())); }
  async function arranque() {
    pintar();
    const v0 = S.verRep || 0, mio = () => (S.verRep || 0) === v0;   // si suben uno a mano mientras, gana el suyo
    const poner = async (u8, nombre) => {
      const XLSX = await cargar("XLSX"), b = M.leerBase(XLSX, u8), mia = M.sucursalDe(cfg.nombre || suc);
      if (b.sucursal && mia && b.sucursal !== mia) return false;
      if (mio()) { await usarRep(u8, nombre, "crm"); pintar(); } return true;
    };
    S.trayendo = true; pintar();
    try {
      const c = await cacheGet(suc);
      if (c && c.u8 && mio()) { try { await poner(c.u8, c.nombre); } catch (e) { /* copia dañada */ } }
      let info; try { const r = await cfg.api("trep_info", { sucs: cfg.sucursales ? [suc, suc + "_inc"] : [suc] }); info = r && r.ok && r.info ? r.info[suc] || null : undefined; if (info && info.fecha && mio()) { S.repSubido = M.diaDe(info.fecha); pintar(); }
        if (r && r.ok && r.info && cfg.sucursales && mio()) { S.inc = r.info[suc + "_inc"] || null; pintar(); } } catch (e) { info = undefined; }
      if (info === null || (info && c && c.id === info.id) || !mio()) return;
      const r = await bajar(); if (!r || !mio()) return;
      if (await poner(r.u8, r.nombre)) cachePut(suc, { id: info ? info.id : "x", nombre: r.nombre, u8: r.u8 });
    } catch (e) { /* si no hay, se sube con el botón 1 */ }
    finally { S.trayendo = false; pintar(); cargarCorte(); }
  }
  traerNc();
  S.asigP = Promise.resolve(cfg.api("gar_asig", { suc })).then((r) => { S.asig = r && r.ok ? r.l : []; }).catch(() => { S.asig = []; });   // v42
  arranque();
  return { estado: () => S, subirRep: elegirRep, subirSicar: elegirSicar };
}
/* ---------------- Juntar archivos: último REPVENTAS de cada sucursal → libro maestro ----------------
 * TREP.juntar(elemento, { api, sucursales: { lerma: "Lerma", ... }, descargar? })
 * Todo se trae y se guarda en segundo plano: la pantalla nunca se traba.
 * Cada archivo se queda también en el aparato (IndexedDB); del CRM solo se baja si hay uno más nuevo (trep_info). */
function juntar(el, cfg) {
  cfg = Object.assign({}, cfg, { api: conRepuesto(cfg.api) });
  if (!document.getElementById("trp-css")) document.head.append(h("style", { id: "trp-css" }, CSS));
  const M = root.TREPM, SUCS = cfg.sucursales || { tenancingo: "Tenancingo", lerma: "Lerma", atlacomulco: "Atlacomulco", santiago: "Santiago", almoloya: "Almoloya", valle: "Valle de Bravo", aodes: "Aodes" };
  const S = { paso: "inicio", maestro: null, fechas: {}, reps: {}, ocupado: false, err: "", salida: null, resumen: [], para: null, carga: {}, guarda: {}, falla: {}, notra: {} };
  const pend = {}, ver = {};   // descargas en curso y versión local de cada archivo (para no pisar lo que se acaba de subir)
  // por pedazos: cada parte se convierte a texto solo cuando se manda (no se arma un texto de 20 MB) y van de 3 en 3
  const subirUna = async (suc, nombre, u8, tipo) => {
    const BYT = PARTE / 4 * 3, id = Date.now().toString(36), n = Math.ceil(u8.length / BYT), fids = new Array(n).fill(null);
    let sig = 0;
    const obrero = async () => { while (sig < n) { const i = sig++; const r = await cfg.api("trep_parte", { suc, id, i, n, parte: aB64(u8.subarray(i * BYT, (i + 1) * BYT)) }); if (!r || r.ok === false) throw new Error((r && (r.error || r.err)) || "parte"); fids[i] = r.fid || null; } };
    await Promise.all([obrero(), obrero(), obrero()]);
    const r = await cfg.api("trep_guardar", { suc, id, n, nombre, tipo, fids: fids.every(Boolean) ? fids : undefined }); if (!r || r.ok === false) throw new Error((r && (r.error || r.err)) || "guardar"); return r;
  };
  const subir = async (suc, nombre, u8, tipo) => { try { return await subirUna(suc, nombre, u8, tipo); } catch (e) { await new Promise((ok) => setTimeout(ok, 2500)); return subirUna(suc, nombre, u8, tipo); } };
  const bajar = async (suc, chico) => { const tam = suc === "maestro" && !chico ? 6000000 : undefined; const p0 = await cfg.api("trep_bajar", { suc, i: 0, tam }); if (!p0 || !p0.n) return null; let b = p0.parte; for (let i = 1; i < p0.n; i++) b += (await cfg.api("trep_bajar", { suc, i, tam })).parte; return { nombre: p0.nombre, u8: deB64(b) }; };
  const descargar = (nombre, u8) => { const blob = new Blob([u8], { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" }); if (cfg.descargar) return cfg.descargar(nombre, blob);
    const a = h("a", { href: URL.createObjectURL(blob), download: nombre }); document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 60000); };
  // ---- copia en el aparato ----
  const dbGet = cacheGet, dbPut = cachePut;
  const fechaDe = (u8) => { try { const b = M.leerBase(root.XLSX, u8); return { fecha: b.ultFila > b.ultFecha ? b.ultFila : b.ultFecha, suc: b.sucursal }; } catch (e) { return null; } };
  const fc = (d) => (d ? fechaCorta(d) : "—");
  const nuevo = (k) => S.reps[k] && (!S.fechas[k] || S.reps[k].fecha > S.fechas[k]);
  async function ponerMaestro(u8, nombre) {
    const JSZip = await cargar("JSZip");
    const f = await M.fechasMaestro(JSZip, u8);
    if (!Object.keys(f).length) throw new Error("Ese no es el maestro.");
    S.fechas = f; S.maestro = { nombre, u8 };
  }
  async function aplicar(k, u8, nombre) {
    if (k === "maestro") return ponerMaestro(u8, nombre);
    await cargar("XLSX"); const x = fechaDe(u8);
    if (x && (!x.suc || x.suc === k)) S.reps[k] = { nombre, u8, fecha: x.fecha };
  }
  // v27: día en que se subió cada Repventas (lo que se enseña y lo que fecha al maestro)
  const alDia = (k) => { const d = S.reps[k] && subido(k); return !!d && d.getTime() === M.hoyMx().getTime(); };   // v29: azul = Repventas de hoy
  // v32: un Repventas incompleto también cuenta como subido ese día (el robot lo mete al maestro como provisional)
  const subido = (k) => { const a = (S.subido && S.subido[k]) || (S.info && S.info[k] && M.diaDe(S.info[k].fecha)) || null, x = S.incs && S.incs[k + "_inc"], i = x && x.fecha ? M.diaDe(x.fecha) : null; return i && (!a || i > a) ? i : a; };
  // ---- guardar en segundo plano ----
  function guardar(k, nombre, u8, tipo) {
    S.guarda[k] = true; delete S.falla[k]; pintar();
    subir(k, nombre, u8, tipo || "subido")
      .then((r) => { dbPut(k, { id: (r && r.id) || "local" + Date.now(), nombre, u8 }); })
      .catch(() => { S.falla[k] = { nombre, u8, tipo }; })
      .finally(() => { delete S.guarda[k]; pintar(); });
  }
  // ---- traer en segundo plano: primero la copia del aparato; del CRM solo si hay otra más nueva ----
  function traer(k, info) {
    const v0 = ver[k] || 0;
    pend[k] = (async () => {
      const c = await dbGet(k);
      if (c && c.u8 && (ver[k] || 0) === v0) { try { await aplicar(k, c.u8, c.nombre); } catch (e) { /* copia dañada */ } pintar(); }
      if (info === null || (info && c && c.id === info.id)) return;   // el CRM no tiene otra
      S.carga[k] = true; delete S.notra[k]; pintar();
      // v29: si el CRM dice que hay uno más nuevo y no se pudo traer, se intenta otra vez (en partes chicas) y, si tampoco, se avisa: antes se quedaba el viejo sin decir nada
      let ok = false;
      for (let n = 0; n < 2 && !ok; n++) {
        try {
          const r = await bajar(k, n);
          if (!r) { ok = !info; continue; }
          if ((ver[k] || 0) === v0) { await aplicar(k, r.u8, r.nombre); dbPut(k, { id: info ? info.id : "x", nombre: r.nombre, u8: r.u8 }); }
          ok = true;
        } catch (e) { /* se reintenta */ }
      }
      if (!ok && info) S.notra[k] = true;
    })().finally(() => { delete S.carga[k]; delete pend[k]; pintar(); });
  }
  async function trabajar(texto, fn) { S.ocupado = texto; S.err = ""; pintar(); try { await fn(); } catch (e) { S.err = e && e.message ? e.message : String(e); } S.ocupado = false; pintar(); }
  async function elegirMaestro(f) {
    await trabajar("Cargando…", async () => {
      let u8 = new Uint8Array(await f.arrayBuffer());
      S.ocupado = "Preparando maestro…"; pintar();
      u8 = (await M.adelgazar(await cargar("JSZip"), u8)).u8;   // quita el millón de renglones vacíos: si no, el cel se queda sin memoria
      await ponerMaestro(u8, f.name);
      ver.maestro = (ver.maestro || 0) + 1; guardar("maestro", f.name, u8);
    });
  }
  async function elegirRep(f, para) {   // v47 (Fer 15-dic): solo Repventas automáticos
    S.err = "Los reportes de ventas ya solo entran automáticos desde SICAR."; pintar(); return;
    await trabajar("Cargando…", async () => {
      await cargar("XLSX"); const u8 = new Uint8Array(await f.arrayBuffer()), x = fechaDe(u8);
      if (!x) throw new Error("Ese no es un Repventas.");
      if (para && x.suc && x.suc !== para) throw new Error(`Ese Repventas es de ${SUCS[x.suc] || x.suc}.`);
      const k = para || x.suc; if (!k || !SUCS[k]) throw new Error("No sé de qué sucursal es.");
      S.reps[k] = { nombre: f.name, u8, fecha: x.fecha }; ver[k] = (ver[k] || 0) + 1; (S.subido = S.subido || {})[k] = M.hoyMx();
      guardar(k, f.name, u8);   // también lo usa Tramitar reporte de esa sucursal
    });
  }
  // v46: en el celular el maestro es muy pesado (Safari se queda sin memoria y recarga la página): sube lo pendiente y le pide al robot de GitHub que junte
  const CEL = !cfg.auto && typeof navigator !== "undefined" && (/iPhone|iPad|iPod|Android/i.test(navigator.userAgent || "") || (navigator.maxTouchPoints > 1 && /Macintosh/.test(navigator.userAgent || "")));
  async function hacerRobot() {
    await trabajar("Subiendo…", async () => {
      const espera = (ms) => new Promise((ok) => setTimeout(ok, ms)), t1 = Date.now() + 5 * 60e3;
      await Promise.allSettled(Object.values(pend));
      while (Object.keys(S.guarda).length && Date.now() < t1) await espera(1000);
      const fal = Object.keys(S.falla); if (fal.length) throw new Error("No se subió " + fal.map((k) => SUCS[k] || k).join(", ") + ". Intenta otra vez.");
      const f0 = async () => { try { const r = await cfg.api("trep_info", { sucs: ["maestro"] }); return r && r.ok && r.info && r.info.maestro && r.info.maestro.fecha ? String(r.info.maestro.fecha) : ""; } catch (e) { return null; } };
      const antes = (await f0()) || "";
      const d = await cfg.api("jun_disparar", {}).catch(() => null);
      if (d && d.err === "perm") throw new Error("Solo Fer puede juntar.");
      S.ocupado = "Juntando… (unos 5 min)"; pintar();
      const t2 = Date.now() + 15 * 60e3;
      while (Date.now() < t2) { await espera(20000); const f = await f0(); if (f && f > antes) { S.robotOk = f; S.resumen = []; S.salida = null; S.paso = "fin"; return; } }
      throw new Error("Sigue juntando. Revisa en unos minutos.");
    });
  }
  async function hacer() {
    if (CEL) return hacerRobot();
    await trabajar("Juntando…", async () => {
      if (Object.keys(pend).length) { S.ocupado = "Terminando de traer archivos…"; pintar(); await Promise.allSettled(Object.values(pend)); }
      if (!S.maestro) throw new Error("Falta el maestro.");
      const XLSX = await cargar("XLSX"), JSZip = await cargar("JSZip");
      const arch = Object.keys(S.reps).map((k) => ({ buf: S.reps[k].u8, nombre: S.reps[k].nombre }));
      if (!arch.length) throw new Error("Sube al menos un Repventas.");
      const r = await M.juntar(JSZip, XLSX, S.maestro.u8, arch, (s) => { S.ocupado = s === "guardando" ? "Generando…" : "Juntando " + (SUCS[s] || s) + "…"; pintar(); });
      const dm = M.diaMaestro(Object.keys(S.reps).map((k) => subido(k) || M.hoyMx())), nombre = M.nombreMaestro(dm);   // v27: día del Repventas más atrasado
      S.salida = { nombre, u8: r.u8, fecha: dm }; S.resumen = r.resumen; S.paso = "fin";
      descargar(nombre, r.u8);
      try { await ponerMaestro(r.u8, nombre); } catch (e) { /* ya se descargó */ }
      ver.maestro = (ver.maestro || 0) + 1; guardar("maestro", nombre, r.u8, "maestro");
      ejecutivo(r.u8);
    });
  }
  // ---- tablero Ejecutivo (conciliacion/): se arma con el maestro nuevo, se cifra con su contraseña y se guarda en el CRM ----
  // La contraseña se pide una sola vez en este aparato; se guarda la llave (no la contraseña).
  const EJ_DB = "trp_ejec";
  const ejDb = () => new Promise((ok, no) => { try { const q = indexedDB.open(EJ_DB, 1); q.onupgradeneeded = () => q.result.createObjectStore("k"); q.onsuccess = () => ok(q.result); q.onerror = () => no(q.error); } catch (e) { no(e); } });
  const ejGet = async () => { try { const d = await ejDb(); return await new Promise((ok) => { const q = d.transaction("k").objectStore("k").get("key"); q.onsuccess = () => { d.close(); ok(q.result || null); }; q.onerror = () => { d.close(); ok(null); }; }); } catch (e) { return null; } };
  const ejPut = async (v) => { try { const d = await ejDb(); await new Promise((ok) => { const t = d.transaction("k", "readwrite"); t.objectStore("k").put(v, "key"); t.oncomplete = t.onerror = () => { d.close(); ok(); }; }); } catch (e) { /* sin almacenamiento */ } };
  const ejCargar = () => (root.EJEC ? Promise.resolve(root.EJEC) : new Promise((ok, mal) => { const sc = document.createElement("script"); sc.src = "ejecutivo.js?v=3"; sc.onload = () => (root.EJEC ? ok(root.EJEC) : mal(new Error("ejecutivo.js"))); sc.onerror = () => mal(new Error("Sin conexión")); document.head.append(sc); }));
  const ejActual = async () => new Uint8Array(await (await fetch("conciliacion/data.enc?t=" + Date.now(), { cache: "no-store" })).arrayBuffer());
  async function ejecutivo(u8) {
    S.ej = { u8, msg: "Actualizando Ejecutivo…" }; pintar();
    try {
      const E = await ejCargar(), JSZip = await cargar("JSZip"), g = await E.generar(JSZip, u8);
      try { const rk = E.ranking && E.ranking(g.app); if (rk) await cfg.api("doc", { op: "doc_set", path: "torre/ranking", data: rk }); } catch (e) { /* el ranking no detiene al Ejecutivo */ }
      const k = await ejGet();
      if (!k) { S.ej = { u8, pide: true }; pintar(); return; }
      const plantilla = await (await fetch("conciliacion/plantilla.html?t=" + Date.now(), { cache: "no-store" })).text();
      const enc = await E.cifrar(k.key, k.salt, E.armar(plantilla, g.app, g.sheets));
      await subir("ejecutivo", "ejecutivo.enc", enc, "ejecutivo");
      S.ej = { ok: true };
    } catch (e) { S.ej = { u8, err: "No se actualizó el Ejecutivo." }; }
    pintar();
  }
  async function ejClave(pw) {
    S.ej = Object.assign({}, S.ej, { msg: "Revisando…", mal: false }); pintar();
    try {
      const E = await ejCargar(), act = await ejActual(), salt = act.slice(0, 16), key = await E.llave(pw, salt);
      try { await E.descifrar(key, act); } catch (e) { S.ej = Object.assign({}, S.ej, { msg: null, mal: true }); pintar(); return; }
      await ejPut({ key, salt });
      return ejecutivo(S.ej.u8);
    } catch (e) { S.ej = Object.assign({}, S.ej, { msg: null, err: "Sin conexión." }); pintar(); }
  }
  const ejLinea = () => {
    const x = S.ej; if (!x || S.ocupado) return null;
    if (x.ok) return h("p", { class: "msg", style: "font-size:13px" }, "Ejecutivo al día ✓");
    if (x.msg) return h("p", { class: "msg", style: "font-size:13px" }, x.msg);
    if (x.pide) {
      const inp = h("input", { class: "tx", type: "password", placeholder: "Contraseña del Ejecutivo", "aria-label": "Contraseña del Ejecutivo", autocomplete: "current-password", style: "margin-top:4px" });
      return h("form", { style: "display:flex;flex-direction:column;gap:8px;align-self:stretch", onsubmit: (e) => { e.preventDefault(); if (inp.value.trim()) ejClave(inp.value); } },
        inp, x.mal ? h("p", { class: "err", role: "alert", style: "margin:0" }, "Contraseña incorrecta") : null,
        h("button", { class: "cb", type: "submit", style: "align-self:center" }, "Actualizar Ejecutivo"));
    }
    if (x.err) return h("button", { class: "lnk", type: "button", style: "color:#c2372b", onclick: () => ejecutivo(x.u8) }, x.err + " · Reintentar");
    return null;
  };
  const estado = () => {   // una línea chica abajo: qué se está guardando o trayendo, sin trabar nada
    const g = Object.keys(S.guarda), c = Object.keys(S.carga), f = Object.keys(S.falla);
    const nom = (k) => (k === "maestro" ? "maestro" : SUCS[k] || k);
    if (f.length) return h("button", { class: "lnk", type: "button", style: "color:#c2372b", onclick: () => { for (const k of f) { const x = S.falla[k]; guardar(k, x.nombre, x.u8, x.tipo); } } }, `No se guardó ${f.map(nom).join(", ")} · Reintentar`);
    const nt = Object.keys(S.notra);
    if (nt.length && !c.length) return h("button", { class: "lnk", type: "button", style: "color:#c2372b", onclick: () => { for (const k of nt) traer(k, S.info ? S.info[k] || null : undefined); } }, `No se pudo traer ${nt.map(nom).join(", ")} · Reintentar`);
    if (g.length) return h("p", { class: "msg", style: "font-size:13px" }, "Guardando " + g.map(nom).join(", ") + "…");
    if (S.buscando && !c.length) return h("p", { class: "msg", style: "font-size:13px" }, "Buscando archivos…");
    if (c.length) return h("p", { class: "msg", style: "font-size:13px" }, "Trayendo " + c.map(nom).join(", ") + "…");
    return null;
  };
  // v36: si hay un «incompleto» más nuevo (el día que se enseña es el suyo), se descarga ese: trae el Repventas bueno más las ventas del último corte
  async function bajaRep(k, r) {
    const x = S.incs && S.incs[k + "_inc"], fi = x && x.fecha ? String(x.fecha) : "", fb = S.info && S.info[k] && S.info[k].fecha ? String(S.info[k].fecha) : "";
    if (fi && fi > fb) { try { const i = await bajar(k + "_inc"); if (i && i.u8 && i.u8.length) return descargar(i.nombre, i.u8); } catch (e) { /* se baja el bueno */ } }
    descargar(r.nombre, r.u8);
  }
  const P = {};
  P.inicio = () => {
    const fM = h("input", { type: "file", accept: ".xlsx", hidden: true, onchange: (e) => e.target.files[0] && elegirMaestro(e.target.files[0]) });
    const fR = h("input", { type: "file", accept: ".xlsx", hidden: true, onchange: (e) => e.target.files[0] && elegirRep(e.target.files[0], S.para) });
    const filas = Object.entries(SUCS).map(([k, n]) => {
      const r = S.reps[k], txt = r ? fc(subido(k) || r.fecha) : S.carga[k] ? "…" : "—";   // día en que se subió el Repventas (azul si es de hoy o trae algo nuevo)
      const baja = r ? { title: "Descargar", style: "cursor:pointer", onclick: () => !S.ocupado && bajaRep(k, r) } : {};   // v27: tocar la sucursal descarga su Repventas
      return h("div", { class: "it", style: "min-height:46px;padding:4px 0 4px 4px;cursor:default;gap:6px" },
        h("span", Object.assign({ class: "tx1" }, baja), h("b", { style: "font-weight:500" }, n)),
        h("small", Object.assign({}, baja, { style: "margin:0;flex:none;" + (r ? "cursor:pointer;" : "") + "color:" + (nuevo(k) || alDia(k) ? "var(--trp-ac);font-weight:700" : "var(--trp-mu)") }), txt),
        null);
    });
    const hay = Object.keys(S.reps).length > 0 || Object.keys(S.carga).length > 0;
    const listoM = !!S.maestro || !!S.carga.maestro || CEL;
    return [h("div", { class: "ar" },
        h("div", Object.assign({ class: "pl" + (S.maestro ? " ok" : " no") }, S.maestro ? { title: "Descargar", style: "cursor:pointer", onclick: () => !S.ocupado && descargar(S.maestro.nombre, S.maestro.u8) } : {}), h("span", {}, "Maestro" + (S.maestro && /(\d{1,2}) ([A-Za-z]{3})\.xlsx$/.test(S.maestro.nombre) ? " " + RegExp.$1 + " " + RegExp.$2.toLowerCase() : "")), h("i", { "aria-hidden": "true", style: "margin-left:auto" }, S.maestro ? "✓" : S.carga.maestro ? "…" : "+")),
        h("button", { class: "cb", type: "button", disabled: !!S.ocupado, onclick: () => { fM.value = ""; fM.click(); } }, S.maestro ? "Cambiar" : "Subir")), fM,
      h("div", { class: "ls", style: "padding:2px 12px" }, filas), fR,
      S.ocupado ? h("p", { class: "msg" }, S.ocupado) : estado(), S.err ? h("p", { class: "err", role: "alert" }, S.err) : null,
      S.ocupado ? null : ncAviso(Object.keys(SUCS).map((k) => ({ nombre: SUCS[k], l: S.ncf && S.ncf[k] && S.ncf[k].l })), S.ncVer, () => { S.ncVer = !S.ncVer; pintar(); }),
      h("button", { class: "big", type: "button", style: "width:auto;min-width:180px;align-self:center;padding:0 28px;margin-top:40px", disabled: !(listoM && hay) || !!S.ocupado, onclick: hacer }, "Juntar")];
  };
  P.fin = () => {
    const con = S.resumen.filter((x) => x.ventas || x.pagos || x.error);
    return [S.ocupado ? h("p", { class: "msg" }, S.ocupado) : null,
      S.salida ? h("button", { class: "pl ok", type: "button", "aria-label": "Descargar " + S.salida.nombre, onclick: () => descargar(S.salida.nombre, S.salida.u8) },
        h("span", {}, "Maestro " + fechaCorta(S.salida.fecha)), h("span", { class: "dl", "aria-hidden": "true" }, "↓")) : null,
      con.length ? h("div", { class: "ls", style: "padding:2px 12px" }, con.map((x) => h("div", { class: "it", style: "min-height:40px;padding:6px 4px;cursor:default" },
        h("span", { class: "tx1" }, h("b", { style: "font-weight:500" }, SUCS[x.suc] || x.archivo)),
        h("small", { style: "margin:0;color:" + (x.error || x.raros ? "#c2372b" : "inherit") }, x.error || `+${x.ventas} ventas` + (x.raros ? ` · ${x.raros} con falta` : ""))))) : h("p", { class: "msg" }, S.robotOk ? "Maestro actualizado ✓" : "Ya estaba al día."),
      con.length ? h("p", { class: "msg" }, "Lo nuevo va en amarillo.") : null,
      !S.ocupado && S.salida ? h("button", { class: "big", type: "button", style: "width:auto;min-width:180px;align-self:center;padding:0 28px;margin-top:40px", onclick: () => descargar(S.salida.nombre, S.salida.u8) }, "Descargar") : null,
      S.ocupado ? null : estado(), ejLinea(), S.err ? h("p", { class: "err", role: "alert" }, S.err) : null,
      !S.ocupado ? h("button", { class: "lnk", type: "button", onclick: () => { S.paso = "inicio"; S.salida = null; pintar(); } }, "Volver") : null];
  };
  function pintar() { if (!el.isConnected && S.paso) { /* la pantalla se cerró: lo de fondo sigue */ } el.replaceChildren(h("div", { class: "trp centro" }, P[S.paso]())); }
  async function arranque() {
    pintar();
    cargar("XLSX").catch(() => {}); cargar("JSZip").catch(() => {});
    const claves = ["maestro"].concat(Object.keys(SUCS));
    let info = null;
    S.buscando = true; pintar();
    try { const r = await cfg.api("trep_info", { sucs: claves }); if (r && r.ok && r.info) info = r.info; } catch (e) { info = null; }
    S.buscando = false; S.info = info;
    for (const k of claves) { if (k === "maestro" && CEL) continue; traer(k, info ? (info[k] || null) : undefined); }   // sin trep_info: se baja todo, también en segundo plano (v46: en el cel no se baja el maestro: no le alcanza la memoria)
    pintar();
    cfg.api("trep_info", { sucs: Object.keys(SUCS).map((k) => k + "_inc") }).then((r2) => { if (r2 && r2.ok && r2.info) { S.incs = r2.info; pintar(); } }).catch(() => { /* sin dato de incompletos */ });
    if (!cfg.auto) cfg.api("nc_get", { todas: 1 }).then((r3) => { if (r3 && r3.ok && r3.nc) { S.ncf = r3.nc; pintar(); } }).catch(() => { /* sin aviso */ });   // v34
    if (cfg.auto) automatico();
  }
  // modo automático (tarea diaria): espera a que todo esté cargado, junta, guarda el maestro y el Ejecutivo, y avisa el resultado
  async function automatico() {
    const espera = (ms) => new Promise((ok) => setTimeout(ok, ms)), fin = Date.now() + 15 * 60e3;
    try {
      // solo si llegó un Repventas después del último maestro (así se puede revisar cada hora sin juntar de más)
      const inf = S.info || {}, fm = inf.maestro && inf.maestro.fecha ? String(inf.maestro.fecha) : "";
      const nuevos = Object.keys(SUCS).filter((k) => inf[k] && inf[k].fecha && String(inf[k].fecha) > fm);
      if (S.info && fm && !nuevos.length) return cfg.auto({ estado: "sin cambios", maestro: fm });
      await Promise.allSettled(Object.values(pend));
      while (Object.keys(S.carga).length && Date.now() < fin) await espera(1000);
      if (!S.maestro) return cfg.auto({ estado: "error", motivo: "no hay maestro en el CRM" });
      if (!Object.keys(S.reps).length) return cfg.auto({ estado: "error", motivo: "no hay Repventas en el CRM" });
      await hacer();
      if (S.err) return cfg.auto({ estado: "error", motivo: S.err });
      while (Date.now() < fin && (Object.keys(S.guarda).length || (S.ej && S.ej.msg))) await espera(1000);
      cfg.auto({ estado: Object.keys(S.falla).length ? "error" : "listo", resumen: S.resumen.map((x) => ({ suc: x.suc, ventas: x.ventas, pagos: x.pagos, error: x.error })),
        maestro: Object.keys(S.falla).length ? "no se guardó" : "guardado", ejecutivo: !S.ej ? "sin cambio" : S.ej.ok ? "al día" : S.ej.pide ? "falta la contraseña del Ejecutivo en este aparato" : S.ej.err || "?" });
    } catch (e) { cfg.auto({ estado: "error", motivo: String(e && e.message || e) }); }
  }
  arranque();
  return { estado: () => S, subirMaestro: elegirMaestro, subirRep: elegirRep };
}
/* ---------------- Tramitar facturas: fotos de tickets → robot factura → XML/PDF desde el correo → reporte de reembolso ----------------
 * TREP.facturas(elemento, { api, nombre, fer, quien(n) }) · mismo estilo que Tramitar reporte. */
function facturas(el, cfg) {
  if (!document.getElementById("trp-css")) document.head.append(h("style", { id: "trp-css" }, CSS));
  const S = { t: [], robot: 0, sube: "", err: "", ocupado: false, gasto: null, cargando: true };
  const yo = {}; el._trp = yo;
  const fechaTxt = (s) => { if (!s) return ""; const d = new Date(String(s).slice(0, 10) + "T12:00:00"); return isNaN(d) ? "" : d.getDate() + " " + MESES[d.getMonth()]; };
  const bajar = (nombre, u8, mime) => { const url = URL.createObjectURL(new Blob([u8], { type: mime || "application/octet-stream" })); const a = h("a", { href: url, download: nombre }); document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(url), 60000); };
  // v51: en iPhone una descarga que llega después de esperar se pierde sin avisar: el archivo se queda listo y se baja (o se comparte) con un toque
  const IOS = typeof navigator !== "undefined" && (/iPhone|iPad|iPod/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1));
  // v53: el reembolso sale junto con sus facturas (mas = un archivo por factura)
  const bajarTodo = async (o) => { const xs = [o].concat(o.mas || []); for (let i = 0; i < xs.length; i++) { if (i) await new Promise((r) => setTimeout(r, 500)); bajar(xs[i].nombre, xs[i].u8, xs[i].mime); } };
  const entregar = (nombre, u8, mime, mas) => { S.salida = { nombre, u8, mime, mas: mas || [] }; if (!IOS) bajarTodo(S.salida); };
  // v62: en iPhone varias descargas seguidas se pierden; se comparten juntas y, si el teléfono no deja, cada archivo tiene su propio toque
  async function tomar(uno) {
    const o = S.salida; if (!o) return;
    const xs = uno && uno.u8 ? [uno] : [o].concat(o.mas || []);
    if (IOS) {
      if (navigator.canShare) {
        try { const fs = xs.map((x) => new File([x.u8], x.nombre, { type: x.mime })); if (navigator.canShare({ files: fs })) { await navigator.share({ files: fs }); return; } } catch (e) { if (e && e.name === "AbortError") return; }
      }
      if (xs.length > 1) { S.err = "Tócalos uno por uno."; pintar(); return; }
    }
    if (xs.length > 1) bajarTodo(o); else bajar(xs[0].nombre, xs[0].u8, xs[0].mime);
  }
  // v62: si el servidor no contesta en 40 s se intenta otra vez, en vez de quedarse esperando para siempre
  const conTope = (p, ms) => Promise.race([p, new Promise((ok) => setTimeout(() => ok(null), ms))]);
  // el archivo original de cada factura (PDF; si no hay, XML), tal cual llegó
  async function facturasDe(con) {
    const mas = [], faltan = [], usados = {}, hay = con.filter((x) => x.pdf || x.xml), res = new Map(); let sig = 0, ya = 0;
    const avisa = () => { S.ocupado = `Bajando facturas: ${ya} de ${hay.length}`; pintar(); };
    if (hay.length) avisa();
    // v62: de 4 en 4, en vez de una por una
    await Promise.all([0, 1, 2, 3].map(async () => {
      while (sig < hay.length) {
        const x = hay[sig++]; let r = null;
        for (let n = 0; n < 2 && !(r && r.ok && r.b); n++) r = await conTope(cfg.api("tfac_cfdi", { id: x.id, tipo: x.pdf ? "pdf" : "xml" }).catch(() => null), 40000);
        res.set(x, r); ya++; avisa();
      }
    }));
    for (const x of con) {
      const quien = x.emisor || "sin nombre", tipo = x.pdf ? "pdf" : "xml", r = res.get(x);
      if (!r || !r.ok || !r.b) { faltan.push(quien); continue; }
      const base = ["Factura", String(x.fecha || "").slice(0, 10), x.emisor || String(r.nombre || "").replace(/^[^_]*__/, "").replace(/\.[^.]+$/, ""), x.monto == null ? "" : Number(x.monto).toFixed(2)].join(" ").replace(/[^\p{L}\p{N} ._-]/gu, " ").replace(/\s+/g, " ").trim();
      usados[base] = (usados[base] || 0) + 1;
      mas.push({ x, nombre: base + (usados[base] > 1 ? " " + usados[base] : "") + "." + tipo, u8: deB64(r.b), mime: r.mime || (tipo === "pdf" ? "application/pdf" : "text/xml") });
    }
    return { mas, faltan };
  }
  const abierto = (x) => x.estado === "pendiente" || x.estado === "reintentar" || x.estado === "procesando";
  async function conectar() {
    const tok = (prompt("Pega el código de Ana") || "").trim(); if (!tok) return;
    const r = await cfg.api("tfac_robot_tok", { tok }).catch(() => null);
    alert(r && r.ok ? "Listo, Ana conectada." : "Ese código no sirvió.");
    cargarLista();
  }
  async function cargarLista() { try { const r = await cfg.api("tfac_lista", {}); if (r && r.ok) { S.t = r.t || []; S.salida = null; S.robot = r.robot || 0; S.conectar = !!r.conectar; } } catch (e) { /* sin conexión */ } S.cargando = false; pintar(); }
  const jpg = (f) => new Promise((ok, no) => { const im = new Image(); im.onload = () => { const k = Math.min(1, 1600 / Math.max(im.width, im.height)), c = document.createElement("canvas"); c.width = Math.round(im.width * k); c.height = Math.round(im.height * k); c.getContext("2d").drawImage(im, 0, 0, c.width, c.height); URL.revokeObjectURL(im.src); ok(c.toDataURL("image/jpeg", 0.8).split(",")[1]); }; im.onerror = no; im.src = URL.createObjectURL(f); });
  // cualquier archivo: las fotos van como tickets; XML/PDF/Excel como facturas que ya se tenían
  const esFoto = (f) => /^image\//.test(f.type || "") || /\.(jpe?g|png|heic|heif|webp|gif|bmp)$/i.test(f.name || "");
  async function repartir(fs) { if (!fs.length) return; const fo = fs.filter(esFoto), otros = fs.filter((f) => !esFoto(f)); if (fo.length) await subir(fo); if (otros.length) await agregarArchivos(otros); }
  async function subir(fs) {
    if (!fs.length || S.sube) return; let ok = 0; S.err = "";
    for (let n = 0; n < fs.length; n++) { S.sube = `Subiendo ${n + 1} de ${fs.length}`; pintar(); try { const r = await cfg.api("tfac_up", { b: await jpg(fs[n]) }); if (r && r.ok) ok++; } catch (e) { /* sigue con las demás */ } }
    S.sube = ""; S.salida = null; if (ok < fs.length) S.err = `${fs.length - ok} no se subieron. Intenta otra vez.`;
    await cargarLista();
  }
  // archivos que ya se tenían: XML/PDF de facturas (se juntan por nombre) o un reporte de reembolso en Excel
  const leerB64 = (f) => new Promise((ok, no) => { const r = new FileReader(); r.onload = () => ok(String(r.result).split(",")[1]); r.onerror = no; r.readAsDataURL(f); });
  async function agregarArchivos(fs) {
    S.err = ""; let n = 0, mal = 0;
    const base = (f) => f.name.replace(/\.[^.]+$/, "").toLowerCase(), grupos = new Map();
    for (const f of fs) {
      if (/\.xlsx?$/i.test(f.name)) { S.sube = "Leyendo " + f.name; pintar(); try { n += await importarExcel(f); } catch (e) { mal++; } continue; }
      if (!/\.(xml|pdf)$/i.test(f.name)) { mal++; S.raro = 1; continue; }
      const g = grupos.get(base(f)) || {}; g[/\.xml$/i.test(f.name) ? "xml" : "pdf"] = f; grupos.set(base(f), g);
    }
    let i = 0;
    for (const g of grupos.values()) {
      S.sube = `Subiendo ${++i} de ${grupos.size}`; pintar();
      try {
        const q = {}; if (g.xml) { q.xml = await leerB64(g.xml); q.nxml = g.xml.name; } if (g.pdf) { q.pdf = await leerB64(g.pdf); q.npdf = g.pdf.name; }
        if (!g.xml) { const m = prompt("Monto de " + g.pdf.name, ""); if (m === null) continue; q.monto = String(m).replace(/[^\d.]/g, ""); }
        const r = await cfg.api("tfac_cfdi_up", q); if (r && r.ok) n++; else mal++;
      } catch (e) { mal++; }
    }
    S.sube = ""; S.salida = null; if (mal) S.err = `${mal} archivo${mal > 1 ? "s" : ""} no se pudo${mal > 1 ? "eron" : ""} agregar.` + (S.raro ? " Sirven fotos de tickets, XML, PDF o el Excel de reembolso." : ""); S.raro = 0;
    await cargarLista();
  }
  // reporte de reembolso (el mismo formato): CON FACTURA -> facturado, SIN FACTURA -> sin factura con su motivo
  async function importarExcel(f) {
    const XLSX = await cargar("XLSX"), wb = XLSX.read(new Uint8Array(await f.arrayBuffer()), { type: "array" });   // fechas como número de Excel (sin corrimiento de zona)
    const rows = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { header: 1, raw: true, defval: null });
    let modo = null, n = 0;
    for (const r of rows) {
      const txt = r.map((x) => String(x ?? "")).join(" ").toUpperCase();
      if (/CON FACTURA/.test(txt) && !/SIN FACTURA:/.test(txt)) { modo = "facturado"; continue; }
      if (/^\s*SIN FACTURA\s*$/.test(r.filter((x) => x !== null).map(String).join(" ").toUpperCase())) { modo = "no"; continue; }
      if (!modo || /^\s*(FECHA|TOTAL|TOTALES)\b/i.test(String(r[0] ?? ""))) continue;
      const monto = r.slice(1, 4).find((x) => typeof x === "number");
      if (monto === undefined || typeof r[0] !== "number") continue;
      const fecha = new Date(Math.round((Math.floor(r[0] + 1e-6) - 25569) * 864e5));
      const nums = r.findIndex((x) => x === monto), txtc = r.slice(nums + 1).map((x) => (x === null ? "" : String(x).trim()));
      const nota = txtc.find((x) => /^SIN FACTURA:/i.test(x)) || "";
      const q = { estado: modo, fecha: fecha.toISOString().slice(0, 10), monto, articulo: txtc[0] || "", factura: modo === "facturado" ? txtc[1] || "" : "", emisor: txtc[2] || "", motivo: nota.replace(/^SIN FACTURA:\s*/i, "") };
      const x = await cfg.api("tfac_add", q).catch(() => null); if (x && x.ok) n++;
    }
    if (!n) throw new Error("vacio");
    return n;
  }
  async function guardarGasto(g) {
    const monto = String(g.monto || "").replace(/[^\d.]/g, "");
    if (!monto || !(+monto > 0)) { S.err = "Pon el monto."; pintar(); return; }
    S.ocupado = "Guardando…"; S.err = ""; pintar();
    const r = await cfg.api("tfac_add", { estado: "no", monto, fecha: g.fecha, articulo: g.articulo, emisor: g.emisor, motivo: g.motivo || "Sin comprobante" }).catch(() => null);
    S.ocupado = false; if (r && r.ok) { S.gasto = null; S.salida = null; await cargarLista(); } else { S.err = "No se guardó. Intenta otra vez."; pintar(); }
  }
  async function archivoDe(id, tipo) {
    try { const r = await cfg.api("tfac_cfdi", { id, tipo }); if (!r || !r.ok) throw 0; S.err = ""; entregar(r.nombre, deB64(r.b), r.mime); pintar(); } catch (e) { S.err = "No se pudo bajar."; pintar(); }
  }
  // v551 (Fer 29-dic: «que se pueda ver la foto al picar el ticket»): se abre ahí mismo, ya no se descarga. Un toque la agranda, otro la regresa
  const fotos = {};
  async function verFoto(x) {
    const cierra = () => { f.remove(); document.removeEventListener("keydown", tecla); }, tecla = (e) => { if (e.key === "Escape") cierra(); };
    const cuerpo = h("div", { class: "tkc" }, h("p", {}, "Cargando…")), f = h("div", { class: "tkf", role: "dialog", "aria-modal": "true", "aria-label": "Foto del ticket" }, cuerpo,
      x.estado === "cerrado" && x.motivo ? h("small", {}, String(x.motivo)) : null, h("button", { type: "button", "aria-label": "Cerrar", onclick: cierra }, "×"));
    f.addEventListener("click", (e) => { if (e.target === f || e.target === cuerpo) cierra(); }); document.addEventListener("keydown", tecla); document.body.append(f);
    let r = fotos[x.id]; for (let n = 0; n < 2 && !(r && r.ok && r.b); n++) r = await conTope(cfg.api("tfac_cfdi", { id: x.id, tipo: "foto" }).catch(() => null), 30000);
    if (!f.isConnected) return;
    if (!r || !r.ok || !r.b) { cuerpo.replaceChildren(h("p", {}, "No se pudo abrir la foto.")); return; }
    fotos[x.id] = r; const im = h("img", { alt: "Ticket " + (x.emisor || ""), src: "data:" + (r.mime || "image/jpeg") + ";base64," + r.b }); im.addEventListener("click", () => f.classList.toggle("gr")); cuerpo.replaceChildren(im);
  }
  // v27: factura hecha por fuera (XML y/o PDF) para un ticket de la lista
  async function subirFactura(id, fs) {
    if (!id || !fs.length || S.sube) return; S.err = ""; S.sube = "Subiendo factura"; pintar();
    try {
      const q = { id };
      for (const f of fs) { if (/\.xml$/i.test(f.name)) { q.xml = await leerB64(f); q.nxml = f.name; } else if (/\.pdf$/i.test(f.name) || f.type === "application/pdf") { q.pdf = await leerB64(f); q.npdf = f.name; } }
      if (!q.xml && !q.pdf) throw 0;
      const r = await cfg.api("tfac_cfdi_up", q); if (!r || !r.ok) throw 0;
    } catch (e) { S.err = "No se subió la factura. Sirve el XML o el PDF."; }
    S.sube = ""; await cargarLista();
  }
  async function quitar(id) { if (!confirm("¿Quitar este ticket?")) return; await cfg.api("tfac_borrar", { id }).catch(() => null); cargarLista(); }
  // v61 (Fer 27-dic: «ver reportes anteriores… al picar el reporte se descargue el reporte y las facturas»): cada reporte es el grupo de tickets que se marcaron juntos
  // v66 (Fer 31-dic): un reporte por mes, siempre completo; se puede volver a sacar las veces que sea
  const meses = () => { const g = new Map(); S.t.forEach((x) => { const k = mesTicket(x); if (k) g.set(k, (g.get(k) || []).concat(x)); }); return [...g].sort((a, b) => (a[0] < b[0] ? 1 : -1)).map(([k, xs]) => { const l = xs.filter((x) => !abierto(x)); return { k, l, faltan: xs.length - l.length, n: l.length, tot: l.reduce((s, x) => s + (Number(x.monto) || 0), 0), fac: l.filter((x) => x.pdf || x.xml).length }; }).filter((m) => m.n || m.faltan); };
  const mesTxt = (k) => MESES_L[Number(k.slice(5, 7)) - 1] + (k.slice(0, 4) === new Date(Date.now() - 6 * 3600e3).toISOString().slice(0, 4) ? "" : " " + k.slice(0, 4));
  async function reporte(k, soloExcel) {
    const M = meses().find((m) => m.k === k); if (!M || !M.n) return; const lista = M.l;
    S.salida = null;
    S.err = ""; S.ocupado = "Armando reporte…"; pintar();
    try {
      const X = await cargar("ExcelJS"), wb = new X.Workbook(), ws = wb.addWorksheet("Reembolso", { pageSetup: { orientation: "landscape", fitToPage: true, fitToWidth: 1, fitToHeight: 0 } });
      ws.columns = [{ width: 11 }, { width: 3 }, { width: 11 }, { width: 22 }, { width: 26 }, { width: 30 }, { width: 70 }];
      const borde = { top: { style: "thin" }, left: { style: "thin" }, bottom: { style: "thin" }, right: { style: "thin" } }, mon = "#,##0.00", f9 = { size: 9 };
      const ord = (a, b) => String(a.fecha).localeCompare(String(b.fecha));
      const con = lista.filter((x) => x.estado === "facturado").sort(ord), sin = lista.filter((x) => x.estado !== "facturado").sort(ord);
      const fecha = (s) => { const d = new Date(String(s).slice(0, 10) + "T12:00:00"); return isNaN(d) ? "" : d; };
      let r = 1;
      const bloque = (titulo, xs, nota) => {
        ws.getCell(r, 2).value = titulo; ws.getCell(r, 2).font = f9; r++;
        ["FECHA", "", "MONTO", "ARTICULO", "FACTURA", "EMISOR"].forEach((t, i) => { const c = ws.getCell(r, i + 1); c.value = t; c.font = f9; c.border = { bottom: { style: "thin" } }; }); r++;
        const ini = r;
        xs.forEach((x) => {
          [fecha(x.fecha), "$", x.monto == null ? 0 : Number(x.monto), x.articulo || "", nota ? "NO" : x.factura || "", x.emisor || ""].forEach((v, i) => {
            const c = ws.getCell(r, i + 1); c.value = v; c.border = borde; c.font = f9;
            if (i === 0) { c.numFmt = "dd/mm/yy"; c.alignment = { horizontal: "right" }; } if (i === 2) c.numFmt = mon; if (i === 3 || i === 4) c.alignment = { horizontal: "center" };
          });
          if (nota) { const c = ws.getCell(r, 7); c.value = "SIN FACTURA: " + String(x.motivo || "").toUpperCase(); c.font = f9; }
          r++;
        });
        if (!xs.length) { for (let i = 1; i <= 6; i++) ws.getCell(r, i).border = borde; r++; }
        const tot = r; ws.getCell(r, 1).value = "TOTAL"; ws.getCell(r, 2).value = "$";
        ws.getCell(r, 3).value = { formula: `SUM(C${ini}:C${r - 1})`, result: xs.reduce((s, x) => s + (Number(x.monto) || 0), 0) }; ws.getCell(r, 3).numFmt = mon;
        [1, 2, 3].forEach((i) => { ws.getCell(r, i).border = borde; ws.getCell(r, i).font = f9; }); r += 3; return tot;
      };
      const t1 = bloque("CON FACTURA", con, false), t2 = bloque("SIN FACTURA", sin, true);
      r -= 1; const tot = con.concat(sin).reduce((s, x) => s + (Number(x.monto) || 0), 0), pesos = '"$"#,##0.00;-"$"#,##0.00;"$ -"';
      ws.getCell(r, 1).value = "TOTALES"; ws.getCell(r, 2).value = "$"; ws.getCell(r, 3).value = { formula: `C${t1}+C${t2}`, result: tot }; ws.getCell(r, 3).numFmt = mon;
      ws.getCell(r - 1, 5).value = "FONDO"; ws.getCell(r - 1, 6).value = 0; ws.getCell(r - 1, 6).numFmt = pesos;
      ws.getCell(r, 5).value = "DISPONIBLE"; ws.getCell(r, 6).value = { formula: `F${r - 1}-C${r}`, result: -tot }; ws.getCell(r, 6).numFmt = pesos;
      [[r - 1, 5], [r - 1, 6], [r, 5], [r, 6]].forEach(([y, x]) => { const c = ws.getCell(y, x); c.border = borde; c.font = f9; c.alignment = { horizontal: "center" }; });
      [1, 2, 3].forEach((i) => { ws.getCell(r, i).font = f9; });
      const buf = await wb.xlsx.writeBuffer();
      const nom = `Reembolso gastos ${cfg.nombre || ""} ${MESES_L[Number(k.slice(5, 7)) - 1]} ${k.slice(0, 4)}`.replace(/\s+/g, " ");
      if (soloExcel) { entregar(nom + ".xlsx", new Uint8Array(buf), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"); S.ocupado = false; pintar(); return; }
      const res = await facturasDe(con), L = await cargar("PDFLib");
      S.ocupado = "Juntando en un archivo…"; pintar();
      const P = await reembolsoPdf(L, { titulo: nom, con, sin, pdf: new Map(res.mas.filter((m) => m.mime === "application/pdf").map((m) => [m.x, m.u8])) });
      const sueltas = res.mas.filter((m) => m.mime !== "application/pdf" || P.malas.includes(m.x));   // la que no se pudo juntar sale aparte, no se pierde
      entregar(nom + ".pdf", P.u8, "application/pdf", sueltas);
      S.salida.fac = con.length - P.fuera.length - P.malas.length;
      const av = []; if (res.faltan.length) av.push("Falta la factura de: " + res.faltan.join(", ")); const sm = lista.filter((x) => x.monto == null || x.monto === "").map((x) => x.emisor || "un ticket"); if (sm.length) av.push("Falta el monto de: " + sm.join(", ")); if (M.faltan) av.push(M.faltan === 1 ? "Falta 1 ticket por facturar" : `Faltan ${M.faltan} tickets por facturar`);
      S.err = av.join(". ");
      S.ocupado = false; pintar();
      const bt = el.querySelector("[data-baja]"); if (bt && bt.scrollIntoView) bt.scrollIntoView({ block: "center" });
    } catch (e) { S.ocupado = false; S.err = "No se pudo armar el reporte."; pintar(); }
  }
  function pintar() {
    if (el._trp !== yo) return;
    const ms = meses(), m0 = ms.find((m) => m.n), nuevos = S.t.filter((x) => abierto(x) || (ms[0] && mesTicket(x) === ms[0].k && x.estado !== "cerrado"));
    const fi = h("input", { type: "file", multiple: true, hidden: true, onchange: (e) => repartir([...e.target.files]) });
    const n = nuevos.length, otros = ms.filter((m) => m.n && m !== m0);
    const dis = !!S.sube || !!S.ocupado;
    const caja = h("div", { class: "ar" },
      h("div", { class: "pl" + (n ? " ok" : " no") }, h("span", {}, S.sube || "Fotos de tickets"), h("i", { "aria-hidden": "true", style: "margin-left:auto" }, S.sube ? "…" : n ? "✓" : "+")),
      h("button", { class: "cb", type: "button", disabled: dis, onclick: () => { fi.value = ""; fi.click(); } }, "Subir"));
    const caja2 = h("div", { class: "ar" },
      h("div", { class: "pl" + (S.gasto ? " ok" : " no") }, h("span", {}, "Anotar a mano"), h("i", { "aria-hidden": "true", style: "margin-left:auto" }, S.gasto ? "✎" : "+")),
      h("button", { class: "cb", type: "button", disabled: dis, onclick: () => { S.gasto = S.gasto ? null : { fecha: new Date(Date.now() - 6 * 3600e3).toISOString().slice(0, 10) }; pintar(); } }, S.gasto ? "Cerrar" : "Escribir"));
    let forma = null;
    if (S.gasto) {
      const g = S.gasto, inp = (k, ph, tipo) => h("input", { type: tipo || "text", value: g[k] || "", placeholder: ph, "aria-label": ph, inputmode: k === "monto" ? "decimal" : null, style: "width:100%;font-size:16px;padding:10px;border:1px solid var(--trp-ln);border-radius:10px;background:var(--trp-card);color:inherit", oninput: (e) => { g[k] = e.target.value; } });
      forma = h("div", { class: "ls", style: "padding:12px;display:flex;flex-direction:column;gap:8px" },
        inp("monto", "Monto"), inp("articulo", "Qué fue (ej. GASOLINA)"), inp("emisor", "Dónde (ej. FLETERO)"), inp("fecha", "Fecha", "date"), inp("motivo", "Por qué no hay factura"),
        h("button", { class: "big", type: "button", style: "min-height:46px;margin-top:4px", disabled: !!S.ocupado, onclick: () => guardarGasto(g) }, "Guardar"));
    }
    const mini = (txt, on) => h("button", { class: "cb", type: "button", style: "min-height:36px;font-size:13px;padding:0 0 0 8px", onclick: on }, txt);
    const estado = (x) => x.estado === "facturado"
      ? (x.pdf || x.xml ? [h("small", { style: "margin:0;color:#1f9d55;font-weight:700" }, "✓"), x.pdf ? mini("PDF", () => archivoDe(x.id, "pdf")) : null, x.xml ? mini("XML", () => archivoDe(x.id, "xml")) : null]
        : [h("small", { style: "margin:0;color:var(--trp-mu)" }, "✓ En camino")])
      : x.estado === "cerrado" ? [h("small", { style: "margin:0;color:var(--trp-mu);cursor:pointer", title: x.motivo || "", onclick: () => alert(x.motivo || "No se pudo facturar") }, "Archivado")]
      : x.estado === "no" ? [h("small", { style: "margin:0;color:#c2372b;max-width:96px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;cursor:pointer", title: x.motivo || "", onclick: () => alert(x.motivo || "No se pudo facturar") }, "✕ " + (x.motivo || "No se pudo"))]
      : [h("small", { style: "margin:0;color:var(--trp-mu)" }, x.estado === "procesando" ? "Facturando…" : "En fila")];
    const fx = h("input", { type: "file", multiple: true, accept: ".xml,.pdf,application/pdf,text/xml", hidden: true, onchange: (e) => subirFactura(fx._id, [...e.target.files]) });
    const conFactura = (x, partes) => (x.estado !== "procesando" && !x.xml && !x.pdf ? partes.concat([h("button", { class: "cb", type: "button", "aria-label": "Subir factura", title: "Subir factura", disabled: dis, style: "min-height:36px;font-size:18px;padding:0 0 0 8px;color:var(--trp-mu)", onclick: () => { fx._id = x.id; fx.value = ""; fx.click(); } }, "↑")]) : partes);
    const conQuitar = (x, partes) => (x.estado !== "procesando" && x.estado !== "cerrado" ? partes.concat([h("button", { class: "cb", type: "button", "aria-label": "Quitar", style: "min-height:36px;font-size:20px;padding:0 0 0 8px;color:var(--trp-mu)", onclick: () => quitar(x.id) }, "×")]) : partes);
    const deQuien = (x) => (fechaTxt(x.fecha) || fechaTxt(new Date(x.subido).toISOString())) + (x.monto != null && !isNaN(x.monto) ? " · $" + Number(x.monto).toFixed(2) : "") + (cfg.fer && cfg.quien && x.por !== "Fer" ? " · " + cfg.quien(x.por) : "");
    const archivados = S.t.filter((x) => x.estado === "cerrado").sort((a, b) => b.subido - a.subido);
    const filas = nuevos.map((x) => h("div", { class: "it", style: "min-height:52px;padding:6px 0 6px 4px;cursor:default;gap:6px" },
      h("span", { class: "tx1", style: x.foto ? "cursor:pointer" : null, onclick: () => x.foto && verFoto(x) },
        h("b", { style: "font-weight:500" }, x.emisor || "Ticket"),
        h("small", { style: "display:block;margin:0;color:var(--trp-mu);white-space:nowrap" }, deQuien(x))),
      ...conQuitar(x, conFactura(x, estado(x)))));
    el.replaceChildren(h("div", { class: "trp centro" },
      caja, fi, fx, caja2, forma,
      S.ocupado ? h("p", { class: "msg" }, S.ocupado) : S.cargando ? h("p", { class: "msg", style: "font-size:13px" }, "Cargando facturas…") : null, S.err ? h("p", { class: "err", role: "alert" }, S.err) : null,
      S.salida && !S.ocupado ? h("div", { style: "display:flex;flex-direction:column;align-items:center;gap:8px;margin-top:80px" },
        h("p", { class: "msg", style: "font-size:13px;overflow-wrap:anywhere;text-align:center;margin:0" }, S.salida.nombre + (S.salida.fac ? ` · con ${S.salida.fac} factura${S.salida.fac > 1 ? "s" : ""}` : "")),
        h("button", { class: "big", type: "button", "data-baja": "1", style: "width:auto;min-width:180px;padding:0 28px", onclick: () => tomar() }, "Descargar"),
        IOS && S.salida.mas && S.salida.mas.length ? h("div", { class: "ls", style: "width:100%" }, [S.salida].concat(S.salida.mas).map((x) => h("button", { class: "it", type: "button", style: "min-height:48px", onclick: () => tomar(x) },
          h("span", { class: "tx1" }, h("b", { style: "font-weight:500;font-size:14px;overflow-wrap:anywhere" }, x.nombre)), h("span", { "aria-hidden": "true", style: "color:var(--trp-mu);font-size:18px" }, "↓")))) : null,
        null)
        : h("button", { class: "big", type: "button", style: "width:auto;min-width:180px;align-self:center;padding:0 28px;margin-top:80px", disabled: !m0 || !!S.ocupado, onclick: () => reporte(m0.k) }, m0 ? "Reporte de " + mesTxt(m0.k) : "Reporte"),
      filas.length || m0 || archivados.length ? h("button", { class: "lnk", type: "button", "aria-expanded": S.ver ? "true" : "false", style: "align-self:center;background:none;border:0;color:var(--trp-mu);font-size:13px;padding:8px;margin-top:12px;cursor:pointer", onclick: () => { S.ver = !S.ver; pintar(); } }, S.ver ? "Menos" : "Más") : null,
      S.ver && filas.length ? h("div", { class: "ls", style: "padding:2px 12px" }, filas) : null,
      S.ver && m0 ? h("div", { class: "ls" }, otros.map((m) => h("button", { class: "it", type: "button", style: "min-height:52px", disabled: dis, onclick: () => reporte(m.k) },
        h("span", { class: "tx1" }, h("b", { style: "font-weight:500" }, "Reporte de " + mesTxt(m.k)), h("small", {}, `${m.n} ticket${m.n > 1 ? "s" : ""} · $${m.tot.toFixed(2)}`)), h("span", { "aria-hidden": "true", style: "color:var(--trp-mu);font-size:18px" }, "↓"))).concat(h("button", { class: "it", type: "button", style: "min-height:52px", disabled: dis, onclick: () => reporte(m0.k, 1) },
        h("span", { class: "tx1" }, h("b", { style: "font-weight:500" }, "Excel de " + mesTxt(m0.k))), h("span", { "aria-hidden": "true", style: "color:var(--trp-mu);font-size:18px" }, "↓")))) : null,
      S.ver && archivados.length ? h("div", { class: "ls" }, archivados.map((x) => h("button", { class: "it", type: "button", style: "min-height:52px", onclick: () => verFoto(x) },
        h("span", { class: "tx1" }, h("b", { style: "font-weight:500" }, x.emisor || "Ticket"), h("small", {}, "Sin factura · " + deQuien(x))), h("span", { "aria-hidden": "true", style: "color:var(--trp-mu);font-size:18px" }, "›")))) : null,
      S.conectar ? h("button", { class: "cb", type: "button", style: "min-height:36px;align-self:center;font-size:13px", onclick: conectar }, "Conectar a Ana") : null));
  }
  pintar(); cargarLista();
  return { estado: () => S };
}
root.TREP = { montar, juntar, facturas, conRepuesto, reembolsoPdf, mesTicket };
})(typeof window !== "undefined" ? window : globalThis);
