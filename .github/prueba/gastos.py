import http.server,json,sys,os
L,E,R=sys.argv[1:4]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a):pass
    def out(s,b,c=200):s.send_response(c);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def do_GET(s):
        p=os.path.join(R,*s.path.split('?')[0].replace('/crm-nm/','').split('/')); s.out(open(p,'rb').read()) if os.path.isfile(p) else s.out(b'',404)
    def do_POST(s):
        q=json.loads(s.rfile.read(int(s.headers['Content-Length'])).decode())['req']; e=json.load(open(E)); open(L,'a',encoding='utf-8').write(json.dumps(q,ensure_ascii=False)+'\n'); o=q['op']
        r={'err':'perm'} if o=='pnd_gastos' and e.get('perm') else {'ok':True,'tok':'k'*40,'id':'x','c':[],'act':0}; s.out(json.dumps(r).encode())
http.server.ThreadingHTTPServer(('127.0.0.1',8127),H).serve_forever()
