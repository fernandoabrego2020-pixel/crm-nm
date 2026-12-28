import http.server,sys,urllib.parse
L=sys.argv[1]
P='''<!doctype html><meta charset=utf-8><title>Portal de prueba</title><body style="font:20px sans-serif;padding:40px"><h2>Factura tu ticket</h2>
Folio<br><input id=folio autofocus value="viejo"><br>RFC<br><input id=rfc><br><script>
for(const k of ['folio','rfc'])document.getElementById(k).oninput=e=>{fetch('/dato?'+k+'='+encodeURIComponent(e.target.value));if(k=='folio'&&e.target.value=='881198')document.getElementById('rfc').focus()};fetch('/abrio')</script>'''.encode()
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        if s.path!='/favicon.ico': open(L,'a',encoding='utf-8').write(urllib.parse.unquote(s.path)+'\n')
        s.send_response(200);s.send_header('Content-Type','text/html; charset=utf-8');s.send_header('Content-Length',str(len(P)));s.end_headers();s.wfile.write(P)
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8126),H).serve_forever()
