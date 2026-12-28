import http.server,json,sys
L=sys.argv[1];S={}
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        r=json.loads(s.rfile.read(int(s.headers['Content-Length'])))['req'];o={'ok':True}
        open(L,'a',encoding='utf-8').write(json.dumps(r,ensure_ascii=False)+'\n')
        if r['op']=='vta_on': o={'ok':True,'vta':1}
        if r['op']=='vta_fac':
            i=r['id']
            if r['st']=='listo': S[i]=1
            if r['st']=='vigila': o={'ok':True,'fin':1,'ya':1} if S.get(i) else {'ok':True,'fin':0}
        b=json.dumps(o).encode();s.send_response(200);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8124),H).serve_forever()
