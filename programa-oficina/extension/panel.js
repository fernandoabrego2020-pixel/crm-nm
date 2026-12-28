const $ = i => document.getElementById(i);
const leer = () => chrome.storage.local.get({ solicitudes: {}, folios: {} });
async function pintar() {
  const S = Object.values((await leer()).solicitudes).filter(s => s.telefonos.length).sort((a, b) => b.ultima.localeCompare(a.ultima));
  $('n').textContent = S.length + ' capturados';
  $('l').replaceChildren(...S.slice(0, 20).map(s => {
    const li = document.createElement('li'), b = document.createElement('b');
    b.textContent = s.telefonos.map(t => t.tel).join(' · ');
    li.append(b, s.datos.nombre || 'Sin nombre'); return li;
  }));
}
const celda = v => { v = String(v ?? ''); if (/^[=+\-@\t]/.test(v)) v = "'" + v; return '"' + v.replace(/"/g, '""') + '"'; };
$('bajar').onclick = async () => {
  const d = await leer(), F = [['origen', 'folio', 'telefono', 'clase', 'nombre', 'moto', 'precio', 'enganche', 'referencias (4 últimos)', 'etapa', 'venta', 'sucursal', 'hora']];
  for (const s of Object.values(d.solicitudes)) for (const t of s.telefonos) F.push([t.modo, '', t.tel, t.clase, s.datos.nombre, s.datos.moto, s.datos.precio, s.datos.enganche, s.referencias.join(' '), '', '', s.sucursal, t.hora]);
  for (const [k, f] of Object.entries(d.folios)) F.push(['lista', k, f.tel, f.telPorNombre ? 'por nombre' : '', f.nombre, '', f.precio, f.enganche, '', f.etapa, f.venta ? 'SI' : '', f.sucursal, f.etapas[f.etapa]]);
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob(['\ufeff' + F.map(r => r.map(celda).join(',')).join('\r\n')], { type: 'text/csv' }));
  a.download = 'registro-novamotos.csv'; a.click();
};
let seguro = false;
$('borrar').onclick = async () => {
  if (!seguro) { seguro = true; $('borrar').textContent = '¿Seguro?'; return; }
  await chrome.storage.local.clear(); chrome.action.setBadgeText({ text: '' }); seguro = false; $('borrar').textContent = 'Borrar'; pintar();
};
pintar();
