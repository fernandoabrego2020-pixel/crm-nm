# Financieras de mentira para probar asistente.ps1: paginas con React y pasos como las de verdad. Anota en un archivo cada dato y cada boton.
import sys,json,http.server,urllib.parse
LOG=sys.argv[1]; R=sys.argv[2]
H='''<!doctype html><html lang=es><meta charset=utf-8><title>%s</title><style>body{font:16px sans-serif;padding:20px}label{display:block;margin:8px 0}[role=option]{padding:6px;border:1px solid #ccc}</style><div id=r></div><script src=/react.js></script><script src=/react-dom.js></script><script>
const e=React.createElement,S=React.useState,di=(k,v)=>fetch('/log',{method:'POST',body:JSON.stringify({f:F,k,v})});
const F=location.host.includes('maxikash')?'MAXI':location.host.includes('galgo')?'GALGO':'ATRATO';
function T({k,l,ph,id,tipo,ini}){const[v,s]=S(ini||'');V[k]=v;return e('label',null,l||'',e('input',{id,placeholder:ph,type:tipo||'text',value:v,onChange:x=>{s(x.target.value);V[k]=x.target.value;di(k,x.target.value);pinta()}}))}
function Sel({k,l,ops}){const[v,s]=S('');V[k]=v;return e('label',null,l,e('select',{value:v,onChange:x=>{s(x.target.value);V[k]=x.target.value;di(k,x.target.value);pinta()}},e('option',{value:''},'Selecciona'),ops.map(o=>e('option',{key:o,value:o},o))))}
function Lis({k,l,ops}){const[v,s]=S(''),[a,b]=S(false);V[k]=v;return e('div',null,e('div',{id:'l'+k},l),e('button',{role:'combobox','aria-expanded':a,'aria-labelledby':'l'+k,onClick:()=>b(!a)},v||'Selecciona'),a?e('div',{role:'listbox'},ops.map(o=>e('div',{role:'option',key:o,'aria-selected':o===v,onClick:()=>{s(o);V[k]=o;di(k,o);b(false);pinta()}},o))):null)}
function Rad({k,l,ops}){const[v,s]=S('');V[k]=v;return e('fieldset',null,e('legend',null,l),ops.map(o=>e('label',{key:o},e('input',{type:'radio',name:k,checked:v===o,onChange:()=>{s(o);V[k]=o;di(k,o);pinta()}}),o)))}
let V={};const pinta=()=>setTimeout(()=>dispatchEvent(new Event('pinta')),0);
const B=(t,f,q)=>e(Bt,{key:t,t,f,q});function Bt({t,f,q}){const[,s]=S(0);React.useEffect(()=>{const g=()=>s(x=>x+1);addEventListener('pinta',g);return()=>removeEventListener('pinta',g)},[]);return e('button',{disabled:q?q.some(k=>!V[k]):false,onClick:()=>{di('boton',t+' @'+location.pathname);f()}},t)}
function Pag({t,h,b}){return e('div',null,e('h2',null,t),h,b)}
const root=ReactDOM.createRoot(document.getElementById('r'));let N=0;
function ve(p,ruta){V={};if(F==='GALGO')document.title=p==='gtab'?'Solicitudes | Dealer | Galgo | Galgo':'Seller';if(ruta)history.pushState(null,'',ruta);const x=P[p]();setTimeout(()=>root.render(e(Pag,{key:++N,t:x[0],h:e('div',null,...x[1]),b:e('p',null,...x[2])})),400);di('pagina',p)}
const P={
 mtab:()=>['Velocimetro',[],[B('Nueva solicitud',()=>ve('mine'))]],
 mine:()=>['Toma una foto de tu INE',[],[B('Omitir',()=>ve('mdat'))]],
 mdat:()=>['Verifica tu información',[e(T,{key:1,k:'nombres',l:'Nombre(s)'}),e(T,{key:2,k:'paterno',l:'Apellido paterno'}),e(T,{key:3,k:'materno',l:'Apellido materno'}),e(T,{key:4,k:'curp',l:'CURP',id:'curp'}),e(T,{key:5,k:'dir',l:'Calle y número',id:'inputDireccion'}),e(T,{key:6,k:'cp',l:'Código postal',id:'cp'}),e(T,{key:7,k:'tel',l:'Celular',id:'formularioSolicitudTelefonoCelular'}),e(T,{key:8,k:'alt',l:'Teléfono alterno',id:'formularioSolicitudTelefonoAlterno'}),e(T,{key:9,k:'correo',l:'Correo',id:'email'})],[B('Siguiente',()=>ve('mnip'))]],
 mnip:()=>['Enviamos el NIP a tu WhatsApp',[],[]],
 gent:()=>['Inicia sesión',[e(T,{key:1,k:'cel',l:'Código por WhatsApp'})],[B('Entrar',()=>ve('gtab','/mx/dealer/deals'))]],
 gtab:()=>['Negocios',[],[B('Crear negocio',()=>ve('gtip'))]],
 gtip:()=>['Nuevo',[],[B('Negocio estándar',()=>ve('gemp'))]],
 gemp:()=>['Listo',[],[B('Empezar solicitud',()=>window.open('/mx/checkout-dealer/abc/enter-dni'))]],
 gcurp:()=>['Tu CURP',[e(T,{key:1,k:'curp',l:'CURP'})],[B('Continuar',()=>ve('glead','/mx/checkout-dealer/abc/enter-lead-info'),['curp'])]],
 glead:()=>['Contacto',[e(T,{key:1,k:'tel',l:'Número de celular'}),e(T,{key:2,k:'correo',l:'Correo electrónico'}),e(Lis,{key:3,k:'cuando',l:'¿Cuándo planeas comprar tu moto?',ops:['En menos de una semana','Entre una semana y un mes','Más de un mes']}),e(Rad,{key:4,k:'uso',l:'¿Para qué la usarás?',ops:['Para transportarme','Para generar ingresos']})],[B('Continuar',()=>ve('gprod','/mx/checkout-dealer/abc/enter-product-preferences'),['tel','correo','cuando','uso'])]],
 gprod:()=>['Tu moto',[e(T,{key:1,k:'precio',l:'Valor de la moto'}),e(T,{key:2,k:'enganche',l:'Enganche'})],[B('Continuar',()=>ve('glab','/mx/checkout-dealer/abc/labor-info'),['precio','enganche'])]],
 glab:()=>['Trabajo',[e(Sel,{key:1,k:'ocupacion',l:'Ocupación',ops:['Empleado','Negocio propio']}),e(T,{key:2,k:'ingreso',l:'Ingreso mensual'})],[B('Continuar',()=>ve('gdom','/mx/checkout-dealer/abc/confirm-address-with-summary'),['ocupacion','ingreso'])]],
 gdom:()=>['Domicilio',[e(T,{key:1,k:'cp',l:'Código postal'}),e(T,{key:2,k:'calle',l:'Calle'}),e(T,{key:3,k:'numext',l:'Número exterior'}),e(T,{key:4,k:'numint',l:'Número interior (opcional)'})],[B('Continuar',()=>ve('gmapa','/mx/checkout-dealer/abc/enter-address-in-map'),['cp','calle','numext'])]],
 gmapa:()=>['Confirma en el mapa',[],[B('Confirmar',()=>ve('gpin','/mx/checkout-dealer/abc/enter-pin'))]],
 gpin:()=>['Código',[],[]],
 areg:()=>['Crea tu cuenta',[e('p',{key:8},'Tu número de teléfono'),e('span',{key:9},'+52'),e(T,{key:1,k:'tel'}),e('p',{key:7},'Tu correo electrónico'),e(T,{key:2,k:'correo',ph:'juan@mail.com'}),e(T,{key:3,k:'clave',l:'Contraseña',tipo:'password'})],[B('Crear mi cuenta',()=>ve('acom','/v3/checkout/compra'))]],
 acom:()=>['Detalles de compra',[e(Lis,{key:3,k:'comercio',l:'En el comercio',ops:['Novamotos']}),e(Lis,{key:4,k:'sucursal',l:'Con sucursal',ops:['Novamotos Lerma','Novamotos Atlacomulco','Novamotos Valle de Bravo']}),e(T,{key:1,k:'monto',l:'Monto de compra',ini:'0'}),e(T,{key:2,k:'enganche',l:'Enganche',ini:'0'})],[B('Continuar',()=>ve('afor','/v3/checkout/forma'),['comercio','sucursal'])]],
 afor:()=>['¿Cómo quieres llenar tu solicitud?',[],[B('Con mi INE',()=>{}),B('Manualmente',()=>ve('aper','/v3/checkout/perfil'))]],
 aper:()=>['Completa tu perfil',[e(T,{key:1,k:'curp',l:'CURP'})],[B('Continuar',()=>ve('adom','/v3/checkout/domicilio'),['curp'])]],
 adom:()=>['Ingresa tu domicilio',[e(T,{key:1,k:'calle',l:'Calle'}),e(T,{key:2,k:'numext',l:'Número'}),e(T,{key:3,k:'cp',l:'Código postal'})],[B('Continuar',()=>ve('anip'))]],
 anip:()=>['Autoriza para continuar',[],[]]};
ve(F==='MAXI'?'mtab':F==='ATRATO'?'areg':location.pathname.includes('enter-dni')?'gcurp':'gent',F==='GALGO'&&!location.pathname.includes('enter-dni')?'/mx/dealer/auth':'');
</script></html>'''
class M(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a): pass
    def o(s,b,t='text/html; charset=utf-8'): s.send_response(200); s.send_header('Content-Type',t); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
    def do_GET(s):
        if s.path in('/react.js','/react-dom.js'): return s.o(open(R+s.path,'rb').read(),'text/javascript')
        if s.path=='/favicon.ico': return s.o(b'')
        s.o((H.replace('%s',s.headers['Host'].split(':')[0],1)).encode())
    def do_POST(s):
        d=json.loads(s.rfile.read(int(s.headers['Content-Length']))); open(LOG,'a',encoding='utf-8').write('%s|%s|%s\n'%(d['f'],d['k'],d['v'])); s.o(b'ok')
http.server.ThreadingHTTPServer(('127.0.0.1',8182),M).serve_forever()
