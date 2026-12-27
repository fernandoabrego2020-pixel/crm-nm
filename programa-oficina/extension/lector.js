(() => {
  const PROHIBIDO = /\b(nip|contrasena|password|pass|usuario|curp|rfc|clabe|cuenta|tarjeta|ingresos?|sueldo|salario|codigo|token|otp|cp|serie|vin|ocr|cic|clave)\b/;
  const REF = /\b(ref|referencias?|familiar(es)?|aval|conocidos?|amigos?|emergencias?|recados?)\b/;
  const TEL = /\b(tel|tels|telefonos?|telefonica|cel|celular(es)?|movil|whatsapp|phone)\b/;
  const llano = s => (s || '').replace(/([a-z])([A-Z])/g, '$1 $2').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
  const visible = e => !!(e.offsetWidth || e.offsetHeight) && getComputedStyle(e).visibility !== 'hidden';
  const CAMPOS = 'input,select,textarea';

  function etiqueta(e) {
    const p = [e.name, e.id, e.placeholder, e.getAttribute('aria-label'), e.title];
    for (const l of e.labels || []) p.push(l.textContent);
    let n = e;
    for (let i = 0; i < 3 && n; i++, n = n.parentElement) {
      if (n !== e && n.querySelectorAll(CAMPOS).length > 1) break; // ya abarca otros campos
      const a = n.previousElementSibling;
      if (a && !a.matches(CAMPOS) && !a.querySelector(CAMPOS) && a.textContent.trim() && a.textContent.trim().length < 60) { p.push(a.textContent); break; }
    }
    return llano(p.filter(Boolean).join(' '));
  }
  // Título más cercano arriba del campo ("Datos Personales", "Trabajo"...).
  function seccion(e) {
    let t = '';
    for (const h of document.querySelectorAll('h1,h2,h3,h4,h5,h6,legend')) {
      if (!(h.compareDocumentPosition(e) & 4)) break;
      if (visible(h)) t = h.textContent;
    }
    return llano(t);
  }
  function clasificar(e) {
    if (['password', 'hidden', 'file', 'checkbox', 'radio', 'email', 'date'].includes(e.type)) return null;
    const t = etiqueta(e);
    if (PROHIBIDO.test(t)) return null;
    const s = seccion(e);
    if (/\b(trabajo|empresa|laboral|empleo|domicilio)\b/.test(s + ' ' + t)) return null; // teléfono del trabajo: no se guarda
    if (REF.test(t) || REF.test(s)) return { clase: 'referencia', t };
    return { clase: TEL.test(t) ? 'celular' : 'sin clasificar', t };
  }
  function telefono(v) {
    if (/[a-z@$.]/i.test(v)) return null;
    const crudo = v.replace(/\D/g, '');
    let n = crudo;
    if (n.length === 13 && n.startsWith('521')) n = n.slice(3);
    else if (n.length === 12 && n.startsWith('52')) n = n.slice(2);
    return n.length === 10 && !/^(\d)\1+$/.test(n) && n[0] !== '0' ? { tel: n, crudo } : null;
  }
  // Ficha de un cliente que ya existe: su celular viene bloqueado y manda sobre la sesión.
  function clienteFicha() {
    for (const e of document.querySelectorAll('input')) {
      if (!(e.disabled || e.readOnly) || !visible(e)) continue;
      const n = telefono(e.value), c = n && clasificar(e);
      if (c && c.clase === 'celular') return n.tel;
    }
    return '';
  }
  const nuevoSid = () => { const s = crypto.randomUUID(); sessionStorage.setItem('_nm_sid', s); return s; };
  const sid = () => { const c = clienteFicha(); return c ? 'ficha-' + c : sesion(); };
  const sesion = () => sessionStorage.getItem('_nm_sid') || nuevoSid();
  const sucursal = () => ((document.body.innerText.match(/Sucursal:\s*([^\n]+)/) || [])[1] || '').trim();

  function datos() {
    const d = {}, partes = {};
    for (const e of document.querySelectorAll(CAMPOS)) {
      if (!visible(e) || !e.value) continue;
      const c = clasificar(e);
      if (!c || c.clase === 'referencia') continue;
      const v = (e.tagName === 'SELECT' ? (e.selectedOptions[0] || {}).text : e.value || '').trim().slice(0, 80);
      if (!v || /^(selecc|elige|--)/i.test(v)) continue;
      if (/\bapellidos?\b|\b(paterno|materno)\b/.test(c.t)) partes[/materno/.test(c.t) ? 'z' : 'y'] = v;
      else if (/\bnombres?\b/.test(c.t) && !/(busca|escribe|calle|colonia|empresa)/.test(c.t)) partes[/segundo/.test(c.t) ? 'x' : 'a'] = v;
      else if (/\b(modelo|marca|moto|motocicleta)\b/.test(c.t) && !/precio|enganche/.test(c.t)) d.moto = [d.moto, v].filter(Boolean).join(' ');
      else if (/\bprecio\b/.test(c.t)) d.precio = v;
      else if (/\benganche\b/.test(c.t)) d.enganche = v;
    }
    const n = Object.keys(partes).sort().map(k => partes[k]).join(' ');
    if (n) d.nombre = n;
    return d;
  }

  // Si el formulario ya muestra a otra persona (o el nombre vacío), es otra solicitud.
  function otraPersona() {
    if (clienteFicha()) return;
    const antes = sessionStorage.getItem('_nm_nom') || '', ahora = datos().nombre || '';
    const campo = [...document.querySelectorAll('input')].some(e => { if (!visible(e)) return false; const c = clasificar(e); return c && c.clase !== 'referencia' && /\bnombres?\b/.test(c.t) && !/(busca|escribe)/.test(c.t); });
    if (antes && campo) {
      const A = llano(antes).split(' '), B = llano(ahora).split(' ').filter(Boolean);
      if (!A.some(a => B.some(b => a.startsWith(b) || b.startsWith(a)))) { nuevoSid(); sessionStorage.removeItem('_nm_nom'); }
    }
    if (ahora) sessionStorage.setItem('_nm_nom', ahora);
  }

  let aviso, reloj;
  function decir(txt, mal) {
    if (window !== top) return;
    if (!aviso || !aviso.isConnected) {
      aviso = document.createElement('div');
      aviso.id = 'nm-aviso';
      aviso.style.cssText = 'position:fixed;left:12px;bottom:12px;z-index:2147483647;padding:8px 14px;border-radius:18px;font:600 13px system-ui,sans-serif;color:#fff;pointer-events:none';
      document.body.appendChild(aviso);
    }
    aviso.textContent = txt;
    aviso.style.background = mal ? '#b42318' : '#14532d';
    clearTimeout(reloj);
    if (txt !== REPOSO) reloj = setTimeout(() => decir(REPOSO), 6000);
  }
  const REPOSO = 'Registro Novamotos activo';
  async function enviar(m) {
    try { const r = await chrome.runtime.sendMessage(m); return !!(r && r.ok); }
    catch { decir('Registro detenido: recarga la página', true); return false; }
  }

  const vistos = new Set();
  async function revisar(e, modo) {
    if (!e || !e.matches || !e.matches('input,textarea')) return;
    const n = telefono(e.value || '');
    if (!n) return;
    const c = clasificar(e);
    if (!c || (e.disabled || e.readOnly) || (modo === 'precargado' && c.clase === 'sin clasificar')) return;
    otraPersona();
    const k = sid() + n.crudo + c.clase;
    if (vistos.has(k)) return;
    vistos.add(k);
    const ok = await enviar({ tipo: 'telefono', sid: sid(), ...n, clase: c.clase, campo: c.t.slice(0, 60), modo, cliente: clienteFicha(), datos: datos(), sucursal: sucursal() });
    if (!ok) { vistos.delete(k); decir('No se guardó el número', true); return; }
    decir(c.clase === 'referencia' ? 'Referencia anotada ✓' : 'Número guardado ✓ …' + n.tel.slice(-4));
  }
  for (const ev of ['input', 'change', 'paste']) document.addEventListener(ev, x => {
    const e = x.composedPath()[0];
    ev === 'paste' ? setTimeout(() => revisar(e, 'escrito'), 0) : revisar(e, 'escrito');
  }, true);

  document.addEventListener('click', x => {
    const b = x.target.closest && x.target.closest('button,a,input[type=submit],input[type=button]');
    if (!b || !/siguiente|continuar|enviar|guardar|aceptar/i.test(b.textContent + ' ' + (b.value || ''))) return;
    for (const e of document.querySelectorAll('input')) {
      if (!visible(e)) continue;
      const c = clasificar(e);
      if (c && c.clase === 'celular' && e.value && !telefono(e.value)) decir('No pude leer el celular', true);
    }
  }, true);

  // Listas de Maxikash: liga folio, nombre, teléfono y etapa.
  let anterior = '';
  function tarjetas() {
    if (!/Etapa:/.test(document.body.textContent) || !/Cliente:/.test(document.body.textContent)) return;
    const t = document.body.innerText, i = t.indexOf('Etapa:');
    if (i < 0) return;
    const etapa = (t.slice(0, i).split('\n').map(s => s.trim()).filter(Boolean).pop() || 'sin etapa').slice(0, 80);
    const L = [];
    for (const b of t.slice(i).split(/(?=Etapa:)/)) {
      const g = r => ((b.match(r) || [])[1] || '').trim();
      const folio = g(/\bID:\s*(\d+)/), nombre = g(/Cliente:\s*([^\n]+)/);
      if (folio && nombre) L.push({ folio, nombre, tel: (telefono(g(/Tel[eé]fono:\s*([\d ]+)/)) || {}).tel, fecha: g(/Fecha de Ofert?a:\s*([\d-]+)/), precio: g(/Precio de la moto:\s*([^\n]+)/), enganche: g(/Enganche:\s*([^\n]+)/) });
    }
    const h = etapa + JSON.stringify(L);
    if (!L.length || h === anterior) return;
    anterior = h;
    enviar({ tipo: 'tarjetas', etapa, tarjetas: L, sucursal: sucursal() }).then(ok => ok ? decir(`${L.length} solicitudes leídas ✓`) : (anterior = ''));
  }

  document.addEventListener('visibilitychange', () => decir(REPOSO));
  let inicio = false, ultimos = '';
  setInterval(() => {
    if (!aviso || !aviso.isConnected) decir(REPOSO); // Maxikash cambia la página sin recargar
    const enInicio = [...document.querySelectorAll('input[type=file]')].some(e => e.form && visible(e.form)) || (/Toma una foto de tu INE/.test(document.body.textContent) && /Toma una foto de tu INE/.test(document.body.innerText));
    if (enInicio && !inicio) { nuevoSid(); sessionStorage.removeItem('_nm_nom'); ultimos = ''; }   // empieza otra solicitud
    inicio = enInicio;
    for (const e of document.querySelectorAll('input')) if (visible(e) && e !== document.activeElement) revisar(e, 'precargado');
    otraPersona();
    const d = datos(), h = sid() + JSON.stringify(d);
    if (Object.keys(d).length && h !== ultimos && [...vistos].some(k => k.startsWith(sid()))) { ultimos = h; enviar({ tipo: 'datos', sid: sid(), datos: d }); }
    tarjetas();
  }, 1000);
  decir(REPOSO);
})();
