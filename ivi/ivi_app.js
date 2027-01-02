/* IVI: identificador de ventas instantáneo. Un cuadro por venta de la agencia, con su PDF adentro. Se carga solo al abrirlo (index.html: iviView).
 * El PDF se arma aquí, en el aparato, con lo que da el servidor (ivi_hoja_get); no se guarda en ningún lado. */
(function(){
const X={l:null,f:'',err:'',ab:null,hojas:{}},H='https:\x2F\x2F';
const css='.ivg2{display:grid;grid-template-columns:repeat(auto-fill,minmax(158px,1fr));gap:12px;margin:12px 0 100px}.ivq{border:1px solid var(--ln);border-radius:18px;background:var(--card);color:inherit;font-family:inherit;text-align:left;padding:0;overflow:hidden;cursor:pointer;display:flex;flex-direction:column;min-width:0}.ivq i{height:104px;background:#fff;display:flex;align-items:center;justify-content:center;overflow:hidden;margin:8px 8px 0;border-radius:12px}.ivq i img{max-width:100%;max-height:100%;object-fit:contain}.ivq i.no{background:var(--bg,#eef1f3);opacity:.5}.ivq span{padding:9px 12px 12px;display:block;min-width:0}.ivq b{display:block;font-size:15px;line-height:1.2;overflow-wrap:anywhere}.ivq small{display:block;font-size:13px;color:var(--mu);margin-top:3px}.ivp{display:inline-block;margin-top:8px;border-radius:20px;padding:3px 10px;font-size:12px;font-weight:700;color:#fff;background:#d9690b;font-style:normal}.ivp.ok{background:#1a7f4b}'
 +'.ivsel{width:100%;min-height:46px;border:1px solid var(--ln);border-radius:14px;background:var(--card);color:inherit;font:600 16px inherit;font-family:inherit;padding:0 12px;margin-top:10px}.ivo{position:fixed;inset:0;z-index:9000;background:#5b6268;display:flex;flex-direction:column}.ivo header{display:flex;align-items:center;gap:8px;padding:calc(env(safe-area-inset-top,0px) + 8px) 10px 8px;background:#111c22;color:#fff}.ivo header b{flex:1;font-size:16px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.ivo header button{width:44px;height:44px;border:0;background:none;color:#fff;cursor:pointer}.ivo header svg{width:24px;height:24px;fill:none;stroke:currentColor;stroke-width:2.2;stroke-linecap:round;stroke-linejoin:round}.ivh{flex:1;overflow:auto;-webkit-overflow-scrolling:touch;padding:10px 8px 20px;touch-action:pan-x pan-y pinch-zoom}.ivh canvas{display:block;width:100%;max-width:900px;margin:0 auto 10px;background:#fff;border-radius:4px}.ivh.z canvas{width:210%;max-width:none}.ivh p{color:#fff;text-align:center;margin-top:34vh;font-size:16px}.ivo footer{padding:10px 14px calc(env(safe-area-inset-bottom,0px) + 10px);background:#111c22}.ivb{width:100%;min-height:50px;border:0;border-radius:15px;background:var(--marca,#1687c7);color:#fff;font:700 17px inherit;font-family:inherit;cursor:pointer}.ivb[disabled]{opacity:.55}'
 +'.ive{position:fixed;inset:0;z-index:9100;background:rgba(0,0,0,.5);display:flex;align-items:flex-end;justify-content:center}.ive>div{background:var(--card,#fff);color:var(--tx,inherit);width:100%;max-width:560px;border-radius:22px 22px 0 0;padding:18px 16px calc(env(safe-area-inset-bottom,0px) + 16px)}.ive h3{margin:0 0 12px;font-size:18px}.ive textarea{width:100%;box-sizing:border-box;min-height:96px;border:1px solid var(--ln);border-radius:14px;background:transparent;color:inherit;font:16px inherit;font-family:inherit;padding:12px;resize:vertical}.ive label{display:flex;align-items:center;justify-content:center;min-height:50px;border:1.5px dashed var(--ln);border-radius:14px;margin:10px 0;font-size:16px;font-weight:600;cursor:pointer;text-align:center;padding:4px 10px;overflow-wrap:anywhere}.ivm{text-align:center;margin-top:60px}.ivm p{font-size:16px;margin:0 0 18px}';
const js=u=>new Promise((ok,no)=>{if(js[u]){js[u].then(ok,no);return}js[u]=new Promise((a,b)=>{const s=document.createElement('script');s.src=u;s.onload=a;s.onerror=()=>{delete js[u];b(new Error('red'))};document.head.appendChild(s)});js[u].then(ok,no)});
const limpia=s=>String(s||'').replace(/\b(MOTOCICLETA|MOTONETA|CUATRIMOTO)\b ?/gi,'').replace(/\bSERIE\b.*$/i,'').replace(/\s+/g,' ').trim();
const nomSuc=s=>({aodes:'Off Road',almoloya:'Zinacantepec',valle:'Valle'})[s]||s.charAt(0).toUpperCase()+s.slice(1);
const fch=d=>{const p=String(d||'').split('-');return p.length===3?(+p[2])+' '+['ene','feb','mar','abr','may','jun','jul','ago','sep','oct','nov','dic'][p[1]-1]:''};
const mia=()=>ME==='Fer'?(typeof pfl==='function'&&pfl()!=='Fer'?mSucKey(pfl()):X.f):'';
async function pide(op,p){   // toda consulta lleva la llave de este aparato; si ya no sirve, se pide otra una vez
  for(let i=0;i<2;i++){const ik=await iviKey();if(!ik)return{err:'aparato'};const r=await api(op,Object.assign({ik:ik},p||{}));if(r&&r.err==='aparato'){lset('crm-ik-'+ME,'');lset('crm-ikno-'+ME,'');continue}return r}return{err:'aparato'}}
function foto(m){try{if(!MV.d||!MV.d.m)return'';const n=invMatch(m),z=n&&MV.d.m.find(y=>y.n===n);return z?mFirst(z,400):''}catch(e){return''}}
function pinta(){
  const w=document.getElementById('ivw');if(!w)return;
  if(X.err==='aparato'){w.innerHTML='<div class="ivm"><p>Este aparato todavía no tiene acceso.</p><button type="button" class="ivb" id="ivpd">Mandármelo por WhatsApp</button></div>';return}
  if(!X.l){w.innerHTML='<p class="note" style="text-align:center;margin-top:40px">'+(X.err?'Sin conexión':'Cargando…')+'</p>';return}
  const s=mia(),L=X.l.filter(v=>!s||v.suc===s),sel=ME==='Fer'&&pfl()==='Fer';
  w.innerHTML=(sel?'<select class="ivsel" id="ivsf" aria-label="Agencia"><option value="">Todas las agencias</option>'+[...new Set(X.l.map(v=>v.suc))].sort().map(z=>'<option value="'+esc(z)+'"'+(z===X.f?' selected':'')+'>'+esc(nomSuc(z))+'</option>').join('')+'</select>':'')
   +(L.length?'<div class="ivg2">'+L.map(v=>{const f=foto(v.moto);return '<button type="button" class="ivq" data-ivx="'+esc(v.suc+'~'+v.folio)+'"><i'+(f?'><img src="'+esc(f)+'" alt="" loading="lazy" referrerpolicy="no-referrer" onerror="this.remove()">':' class="no">')+'</i><span><b>'+esc(limpia(v.moto).slice(0,40))+'</b><small>'+esc([fch(v.fecha),sel&&!X.f?nomSuc(v.suc):'',v.atr].filter(Boolean).join(' · '))+'</small><em class="ivp'+(v.pre?'':' ok')+'">'+(v.pre?'Preliminar':'Revisado')+'</em></span></button>'}).join('')+'</div>':'<p class="note" style="text-align:center;margin-top:40px">Todavía no hay ventas</p>');
}
async function trae(){
  try{const r=await pide('ivi_lista_get');if(r&&r.ok){const n=v=>+(/(\d+)$/.exec(v.folio)||[0,0])[1];X.l=r.ventas.sort((a,b)=>String(b.fecha).localeCompare(String(a.fecha))||a.suc.localeCompare(b.suc)||n(b)-n(a));X.err=''}else X.err=r&&r.err==='aparato'?'aparato':'red'}catch(e){X.err=X.l?'':'red'}pinta();
  if(!MV.d||!MV.d.m){try{const r=await api('motos');if(r&&r.ok&&r.m&&r.m.length){MV.d=r;MV.t=Date.now();pinta()}}catch(e){}}
}
const bin=b=>{const s=atob(b),u=new Uint8Array(s.length);for(let i=0;i<s.length;i++)u[i]=s.charCodeAt(i);return u};
async function arma(suc,folio){
  const [r]=await Promise.all([pide('ivi_hoja_get',{suc:suc,folio:folio}),js(H+'cdn.jsdelivr.net/npm/pdf-lib@1.17.1/dist/pdf-lib.min.js'),js('ivi/ivi_pdf.js?v='+APPV),sgPdfJs()]);
  if(!r||!r.ok)throw new Error(r&&r.err||'red');
  const z=await window.ivirPdf(window.PDFLib,r.informe,{pre:r.pre,atr:r.atr,factura:r.factura?bin(r.factura):null,ine:(r.ine||[]).map(bin)});return z.bytes;
}
async function dibuja(b,caja){
  const d=await window.pdfjsLib.getDocument({data:b.slice()}).promise;caja.innerHTML='';const an=Math.min(900,caja.clientWidth-16),k=Math.min(3,Math.max(2,window.devicePixelRatio||1));
  for(let i=1;i<=d.numPages;i++){const p=await d.getPage(i),v0=p.getViewport({scale:1}),v=p.getViewport({scale:an*k/v0.width}),c=document.createElement('canvas');c.width=Math.round(v.width);c.height=Math.round(v.height);caja.appendChild(c);await p.render({canvasContext:c.getContext('2d'),viewport:v}).promise;if(!caja.isConnected)return}
}
function cierra(){const o=document.querySelector('.ivo');if(o)o.remove();X.ab=null}
async function abre(suc,folio){
  cierra();const v=(X.l||[]).find(z=>z.suc===suc&&z.folio===folio),o=document.createElement('div');o.className='ivo';X.ab=suc+'~'+folio;
  o.innerHTML='<header><button type="button" data-a="x" aria-label="Volver"><svg viewBox="0 0 24 24"><path d="M15 5l-7 7 7 7"/></svg></button><b>'+esc(v?limpia(v.moto):folio)+'</b><button type="button" data-a="s" aria-label="Guardar o compartir" hidden><svg viewBox="0 0 24 24"><path d="M12 15V3M8 7l4-4 4 4M5 13v6a2 2 0 002 2h10a2 2 0 002-2v-6"/></svg></button></header><div class="ivh"><p>Armando el informe…</p></div><footer><button type="button" class="ivb" data-a="e">Adjuntar evidencia</button></footer>';
  document.body.appendChild(o);let b=null;
  o.onclick=async e=>{if(e.target.tagName==='CANVAS'){const h=o.querySelector('.ivh'),r=e.target.getBoundingClientRect(),fx=(e.clientX-r.left)/r.width,fy=(e.clientY-r.top)/r.height,z=h.classList.toggle('z'),q=e.target,hb=h.getBoundingClientRect();h.scrollLeft=z?fx*q.offsetWidth-h.clientWidth/2:0;h.scrollTop=q.offsetTop-h.offsetTop+fy*q.offsetHeight-(e.clientY-hb.top);return}   // un toque acerca, otro aleja
    const a=e.target.closest('[data-a]');if(!a)return;if(a.dataset.a==='x')cierra();else if(a.dataset.a==='e')evid(suc,folio);else if(b){const n='IVI '+folio+'.pdf',f=new File([b],n,{type:'application/pdf'});if(navigator.canShare&&navigator.canShare({files:[f]})&&/iPhone|iPad|Android/.test(navigator.userAgent)){try{await navigator.share({files:[f]})}catch(x){}}else{const l=document.createElement('a');l.href=URL.createObjectURL(f);l.download=n;l.click();setTimeout(()=>URL.revokeObjectURL(l.href),9e3)}}};
  const c=o.querySelector('.ivh');
  try{b=await arma(suc,folio);if(!o.isConnected)return;await dibuja(b,c);o.querySelector('[data-a="s"]').hidden=false}
  catch(e){if(o.isConnected)c.innerHTML='<p>'+(/armada/.test(e.message)?'Se está armando. Vuelve en unos minutos.':e.message==='perm'?'Esta venta es de otra agencia.':e.message==='aparato'?'Este aparato todavía no tiene acceso.':'No se pudo abrir. Intenta de nuevo.')+'</p>'}
}
const chica=f=>new Promise(ok=>{if(!/^image\//.test(f.type)||/gif/.test(f.type)){ok(f);return}const u=URL.createObjectURL(f),m=new Image();m.onload=()=>{const k=Math.min(1,2000/Math.max(m.width,m.height)),c=document.createElement('canvas');c.width=Math.round(m.width*k);c.height=Math.round(m.height*k);c.getContext('2d').drawImage(m,0,0,c.width,c.height);URL.revokeObjectURL(u);c.toBlob(b=>ok(b?new File([b],String(f.name||'foto').replace(/\.[^.]*$/,'')+'.jpg',{type:'image/jpeg'}):f),'image/jpeg',.86)};m.onerror=()=>{URL.revokeObjectURL(u);ok(f)};m.src=u});
const b64=f=>new Promise((ok,no)=>{const r=new FileReader();r.onload=()=>ok(String(r.result).split(',')[1]||'');r.onerror=no;r.readAsDataURL(f)});
function evid(suc,folio){
  const o=document.createElement('div');o.className='ive';o.innerHTML='<div><h3>Adjuntar evidencia</h3><textarea placeholder="¿Qué pasó?"></textarea><label><span>Agregar fotos o archivos</span><input type="file" multiple hidden></label><button type="button" class="ivb">Enviar</button></div>';document.body.appendChild(o);
  const i=o.querySelector('input'),s=o.querySelector('label span'),b=o.querySelector('.ivb'),t=o.querySelector('textarea');i.onchange=()=>{s.textContent=i.files.length?[...i.files].map(f=>f.name).join(', ').slice(0,80):'Agregar fotos o archivos'};
  o.onclick=e=>{if(e.target===o&&!b.disabled)o.remove()};
  b.onclick=async()=>{const F=[...i.files],x=t.value.trim();if(!x&&!F.length){toast('Escribe algo o agrega un archivo',1);return}
    b.disabled=true;let n=0,mal='';
    try{const Q=F.length?F:[null];for(const f0 of Q){b.textContent=Q.length>1?'Enviando '+(n+1)+' de '+Q.length+'…':'Enviando…';const p={suc:suc,folio:folio,texto:n?'':x};if(f0){const f=await chica(f0);if(f.size>8e6){mal=f0.name+' pesa más de 8 MB';continue}p.nombre=f.name;p.b64=await b64(f);if(!p.texto)p.texto=x?'(mismo mensaje)':''}const r=await pide('ivi_evid_set',p);if(!r||!r.ok){mal=r&&r.err==='tipo de archivo'?'No se puede leer '+(f0?f0.name:''):'No se pudo enviar';if(!f0)break;continue}n++}}catch(e){mal='Sin conexión'}
    b.disabled=false;b.textContent='Enviar';if(mal){toast(mal,1);if(!n)return}
    o.remove();if(!mal)toast('Enviada. Se revisa a las 7 pm.',1);trae();if(X.ab===suc+'~'+folio)abre(suc,folio)};
}
window.IVIX={
  ver(){const m=document.getElementById('menu');if(!document.getElementById('ivcss2')){const st=document.createElement('style');st.id='ivcss2';st.textContent=css;document.head.appendChild(st)}
    m.innerHTML='<div class="in"><div class="mh2" style="justify-content:flex-start"><button class="bk" data-nv="mas" aria-label="Volver"><svg viewBox="0 0 24 24"><path d="M15 5l-7 7 7 7"/></svg></button><b style="font-size:18px;line-height:1.15">Identificador de ventas instantáneo</b></div><div id="ivw"></div></div>';m.style.display='block';m.scrollTop=0;
    const w=document.getElementById('ivw');w.onclick=async e=>{const k=e.target.closest('[data-ivx]');if(k){const a=k.dataset.ivx.split('~');abre(a[0],a[1]);return}if(e.target.id==='ivpd'){const b=e.target;b.disabled=true;let r=null;try{r=await api('ivi_pide')}catch(x){}w.innerHTML='<div class="ivm"><p>'+(r&&r.ok?'Te llegó al WhatsApp que termina en '+esc(r.fin)+'. Ábrelo desde ahí.':r&&r.err==='limite'?'Ya te lo mandamos. Revisa tu WhatsApp.':'Pídele el acceso a Fer.')+'</p></div>'}};
    w.onchange=e=>{if(e.target.id==='ivsf'){X.f=e.target.value;pinta()}};X.err='';pinta();trae();
    clearInterval(X.tm);X.tm=setInterval(()=>{if(!document.getElementById('ivw')){clearInterval(X.tm);return}if(!document.hidden&&!X.ab)trae()},60000)},
  abre:abre,X:X,chica:chica};
})();
