import http.server,sys,os,urllib.parse
M=sys.argv[1]   # archivo con el modo
P='''<!doctype html><meta charset=utf-8><title>Claude</title><body><div id=r></div><script>
const m="%s",u=new URL(decodeURIComponent(location.search.slice(3))||'claude://x'),q=u.searchParams.get('q')||'';
const r=document.getElementById('r');let env=0;
function caja(){r.innerHTML='<div id=c contenteditable role=textbox aria-multiline=true aria-label="Write your prompt to Claude" style="border:1px solid;padding:9px;white-space:pre-wrap"></div>'+(m=='enter'||m=='mano'?'<button aria-label="Otra cosa">x</button>':'<button id=s aria-label="'+(m=='es'?'Enviar mensaje':'Send message')+'">^</button>')+(m=='mano'?'<button id=x>manual</button>':'');
 const c=document.getElementById('c');c.textContent=q;const f=()=>{env++;fetch('/enviado?m='+m+'&t='+encodeURIComponent(c.textContent));history.pushState(0,'','/chat/123');r.innerHTML='<div role=textbox contenteditable aria-label="Reply" style="padding:9px"></div><p>'+q+'</p>';if(m=='permiso')setTimeout(()=>{r.innerHTML+='<div><p>Claude wants to use Google Drive</p><button id=ok aria-label="Allow once" onclick="fetch(\\'/permitido\\')">Allow once</button><button>Deny</button></div>'},2500)};
 if(document.getElementById('s'))document.getElementById('s').onclick=f;if(m=='enter')c.onkeydown=e=>{if(e.key=='Enter'){e.preventDefault();f()}};if(m=='mano')document.getElementById('x').onclick=f;c.focus()}
if(m=='login'){r.innerHTML='<button>Continue with Google</button>';setTimeout(()=>{fetch('/modo?m=normal');},14000)}else if(m=='nada'){r.innerHTML='<p>cargando</p>'}else setTimeout(caja,m=='lento'?9000:900);
</script>'''
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        a=urllib.parse.urlparse(s.path);b=b'ok'
        if a.path=='/c': b=(P%open(M).read().strip()).encode()
        elif a.path=='/modo': open(M,'w').write(urllib.parse.parse_qs(a.query)['m'][0])
        elif a.path!='/favicon.ico': open(M+'.log','a',encoding='utf-8').write(urllib.parse.unquote(s.path)+'\n')
        s.send_response(200);s.send_header('Content-Type','text/html; charset=utf-8');s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8125),H).serve_forever()
