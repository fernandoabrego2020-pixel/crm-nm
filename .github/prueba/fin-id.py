# Galgo y Atrato de mentira, con la forma de las paginas de verdad (letreros y rutas; todos los datos son inventados), y un CRM de mentira que anota lo que le llega
import sys,json,http.server,html
LOG=sys.argv[1]
def P(tit,b,js=''): return '<!doctype html><html lang=es><meta charset=utf-8><title>%s</title><style>body{font:15px sans-serif}.c{display:inline-block;border:1px solid #ccc;margin:4px;padding:6px;width:180px}[role=dialog]{position:fixed;right:0;top:0;width:480px;height:100%%;background:#fff;border-left:2px solid #999;padding:16px}button{display:block;width:100%%;text-align:left;margin:8px 0;padding:8px}</style><body>%s<script>%s</script></body></html>'%(tit,b,js)
# los datos van en pedazos separados, como los deja React: «Id: » y el numero son dos textos
def S(*x): return "".join('<!-- -->'.join(x) for x in [x])
TAB='<h1>Solicitudes</h1><button>Crear negocio</button><h2>1. Propuesta comercial</h2><div>14</div>'+''.join('<div class=c><p>Cliente Ejemplo %s</p><p>Winmex 250/MH 2026</p><span>Aprobado</span><p>0 de 2</p></div>'%chr(65+i%26) for i in range(140))
def ficha(id,nombre,abierta=False,trozos=None,boton=True):
    n=trozos or [nombre]; T='button aria-expanded=%s'%('true' if abierta else 'false') if boton else 'div'; C='button' if boton else 'div'
    a='<%s><span>Información del cliente</span>%s</%s>'%(T,'' if abierta else '<div>'+S(*n)+'</div>',C)
    if abierta: a+='<div><span>Cliente</span><p>%s</p><span>Teléfono</span><p>+52%s</p><span>Identificación (CURP)</span><p>XXXX000000HMCXXX00</p></div>'%(S(*n),'7225550'+id[-3:])
    return '<div role=dialog aria-modal=true aria-label=Detalle><p>Validaciones</p><p>1 de 6 tareas completadas</p><p>%s</p><span>Aprobado</span>%s<%s><span>Moto y oferta</span><div>Treck • raven300 • Precio $39,300</div></%s><%s><span>Gestión de venta</span><div>VENDEDOR EJEMPLO</div></%s><h3>Tus tareas</h3><button>Subir factura</button></div>'%(S('Id: ',id),a,T,C,T,C)
def va(t,u): return "setTimeout(()=>{location.href='%s'},%d)"%(u,t)
CONS='<h1>Autoriza para continuar</h1><p>Enviamos un código por WhatsApp</p><button>Enviar código</button><p>Titular</p><p>Por este conducto autorizo expresamente a </p><b>Atrato</b><p>para que consulte mi historial. Texto legal de ejemplo, largo, para que haya letras de sobra en la pagina.</p><button>Confirmar código</button>'
G='Solicitudes | Dealer | Galgo | Galgo'
def pagina(p,q):
    if p=='/mx/dealer/deals':
        d=q.get('dealId','')
        if d=='u0': return P(G,TAB+ficha('68900000100','CONTROL PRUEBA CERO',boton=False))      # control: letreros como texto normal
        if d=='u1': return P(G,TAB+ficha('68900000101','ANA PRUEBA UNO'))                       # ficha cerrada: el letrero y el nombre van en un boton
        if d=='u2': return P(G,TAB+ficha('68900000102','BETO PRUEBA DOS',True))                 # ficha desplegada
        if d=='u3': return P(G,TAB+ficha('68900000103','',trozos=['CARLA',' ','PRUEBA TRES'],boton=False))   # nombre en pedazos
        if d=='u4': return P('Seller',TAB+ficha('68900000104','DELIA PRUEBA CUATRO'))          # la pestana no dice Galgo
        return P(G,TAB)
    if p=='/mx/checkout-dealer/abc/raro': return P('Seller','<h1>Felicidades, tu cliente fue aprobado</h1><p>Sigue estos pasos para imprimir el contrato de EMILIO PRUEBA CINCO</p><p>Tel 7225550105</p><p>68900000105</p><a href="/mx/dealer/deals?dealId=68900000105">Ver negocio</a>')
    if p=='/v3/accounts/register': return P('Atrato Pago','<h1>Crea tu cuenta</h1><p>Tu número de teléfono</p><span>+52</span><input id=t><p>Tu correo electrónico</p><input placeholder="juan@mail.com"><script>setTimeout(()=>{t.value="7225550201"},800)</script>',va(9000,'/v3/checkout/3900201/perfil'))
    if p.endswith('/perfil'): return P('Atrato Pago','<h1>Completa tu perfil</h1><label>Nombre(s) <input value="FIDEL"></label><label>Apellido paterno <input value="PRUEBA"></label><label>Apellido materno <input value="SEIS"></label><label>CURP <input value="XXXX000000HMCXXX00"></label><button>Continuar</button>',va(9000,'/v3/checkout/3900201/autoriza'))
    if p.endswith('/autoriza'): return P('Atrato Pago',CONS)
    return P('x','x')
class M(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a): pass
    def o(s,b,t='text/html; charset=utf-8'): s.send_response(200); s.send_header('Content-Type',t); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
    def do_GET(s):
        from urllib.parse import urlsplit,parse_qsl
        u=urlsplit(s.path); s.o(pagina(u.path,dict(parse_qsl(u.query))).encode())
    def do_POST(s):
        b=s.rfile.read(int(s.headers['Content-Length'])).decode()
        open(LOG,'a',encoding='utf-8').write(json.dumps({'host':s.headers['Host'].split(':')[0],'ruta':s.path,'req':json.loads(b).get('req')},ensure_ascii=False)+'\n'); s.o(b'{"ok":true,"n":1}','application/json')
http.server.ThreadingHTTPServer(('127.0.0.1',8181),M).serve_forever()
