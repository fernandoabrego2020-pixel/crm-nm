import http.server,json,sys,base64,os
D=sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        r=json.loads(s.rfile.read(int(s.headers['Content-Length'])))['req'];o={'ok':True}
        if r['op']=='ivi_falta': o={'ok':True,'l':json.load(open(os.path.join(D,'falta.json')))}
        if r['op']=='ivi_ine': open(os.path.join(D,'%s-%s.jpg'%(r['folio'],r['n'])),'wb').write(base64.b64decode(r['b64']))
        open(os.path.join(D,'pedidos.txt'),'a').write(json.dumps({k:(v if k!='b64' else len(v)) for k,v in r.items()})+'\n')
        b=json.dumps(o).encode();s.send_response(200);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8133),H).serve_forever()
