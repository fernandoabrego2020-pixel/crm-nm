# servidor inventado: contesta como ana_resp y anota lo que se pego en la pagina
import http.server,json,sys,time,base64,os,urllib.parse
D=sys.argv[1];S={'n':0}
def an(f,t): open(os.path.join(D,f),'a',encoding='utf-8').write(t+'\n')
PAG='''<!doctype html><meta charset=utf-8><title>(3) WhatsApp</title><style>body{margin:0;display:flex;height:100vh;font:16px sans-serif}#a{width:24%;background:#fff}#b{flex:1;background:#efeae2;display:flex;flex-direction:column}header{padding:14px;background:#fff}.g{margin:8px 16px;padding:10px 14px;border-radius:10px;max-width:60%;background:#fff;align-self:flex-start}.v{background:#d9fdd3;align-self:flex-end}textarea{margin:auto 14px 14px;height:70px;font:16px sans-serif}</style>
<div id=a><h3>Chats</h3><p>OTRO CLIENTE PRIVADO</p></div><div id=b><header>Luis Prueba</header><div class="g v">Hola, soy Abel de Novamotos</div><div class=g>Cuanto cuesta la XPR150?</div><textarea autofocus></textarea></div>
<script>const t=document.querySelector('textarea');t.focus();t.oninput=()=>fetch('/pegado?x='+encodeURIComponent(t.value));t.onkeydown=e=>{if(e.key==='Enter')fetch('/enter')}</script>'''
class H(http.server.BaseHTTPRequestHandler):
    def sale(s,b,c='application/json'): s.send_response(200);s.send_header('Content-Type',c);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def do_GET(s):
        u=urllib.parse.urlparse(s.path)
        if u.path=='/pegado': an('pegado.txt',json.dumps(urllib.parse.parse_qs(u.query)['x'][0],ensure_ascii=True))
        if u.path=='/enter': an('enter.txt','1')
        s.sale(PAG.encode() if u.path=='/wa' else b'<!doctype html><title>Galgo</title>x' if u.path=='/galgo' else b'ok','text/html; charset=utf-8')
    def do_POST(s):
        r=json.loads(s.rfile.read(int(s.headers['Content-Length'])))['req'];o={'ok':True}
        if r['op']=='ana_resp':
            S['n']+=1; open(os.path.join(D,'foto%d.jpg'%S['n']),'wb').write(base64.b64decode(r['img'])); an('pedidos.txt',json.dumps({'n':S['n'],'impr':r.get('impr'),'antes':r.get('antes')},ensure_ascii=True)); time.sleep(1.5)
            o={1:{'ok':True,'cliente':'Luis Prueba','ultimo':'Cuanto cuesta la XPR150?','mejor':'¡Hola, Luis! La XPR150 está en $18,900.\n\n¿Qué día te acomoda venir a probarla?','corta':'x','ojo':''},2:{'ok':True,'cliente':'Luis Prueba','ultimo':'Cuanto cuesta la XPR150?','mejor':'Claro, Luis. ¿La quieres de contado o a crédito?','corta':'x','ojo':'Revisa si todavía la tienes en piso.'},3:{'err':'nada','msg':'se ve la lista, no un chat'}}.get(S['n'],{'err':'ia'})
        s.sale(json.dumps(o).encode())
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8131),H).serve_forever()
