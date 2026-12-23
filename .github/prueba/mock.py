import http.server,json,base64,sys
LOG=sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        r=json.loads(s.rfile.read(int(s.headers['Content-Length'])))['req'];open(LOG,'a',encoding='utf-8').write(json.dumps(r,ensure_ascii=False)+'\n')
        o={'ok':True}
        if r['op']=='vta_rep':
            s.server.n=getattr(s.server,'n',0)+1
            if s.server.n>1: o={'ok':True,'listo':1,'nombre':'REPVENTAS LERMA SIMULADO.xlsx','b64':base64.b64encode(b'PK'+b'0'*3000000).decode()}
        b=json.dumps(o).encode();s.send_response(200);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(s,*a): pass
http.server.HTTPServer(('127.0.0.1',8124),H).serve_forever()
