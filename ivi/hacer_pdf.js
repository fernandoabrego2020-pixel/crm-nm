/* El Claude de las 7:20: node hacer_pdf.js datos.json carpeta_salida  (datos.json = respuesta del boleto con que=datos; necesita `npm i pdf-lib@1.17.1`) */
const fs = require('fs'), path = require('path'), L = require(process.env.PDFLIB || 'pdf-lib'), { ivirPdf } = require('./ivi_pdf.js');
(async () => {
  const [, , de, a] = process.argv, d = JSON.parse(fs.readFileSync(de, 'utf8')); if (!d.ok) throw new Error('datos: ' + d.err);
  const u = b => new Uint8Array(Buffer.from(b, 'base64'));
  const todo = await ivirPdf(L, d.informe, { factura: d.factura ? u(d.factura) : null, ine: d.ine.map(u), chats: d.chats }), copia = await ivirPdf(L, d.informe, { camb: 1 });
  for (const [n, r] of [['todo', todo], ['copia', copia]]) { fs.writeFileSync(path.join(a, n + '.pdf'), r.bytes); fs.writeFileSync(path.join(a, n + '.b64'), Buffer.from(r.bytes).toString('base64')); console.log(n, r.paginas, 'hojas', r.bytes.length, 'bytes'); }
})().catch(e => { console.error(e.message); process.exit(1); });
