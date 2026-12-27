import http.server,json,sys,os
L,E,R=sys.argv[1:4]; DICHO=[]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a):pass
    def out(s,b,c=200):s.send_response(c);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def do_GET(s):
        p=os.path.join(R,*s.path.split('?')[0].replace('/crm-nm/','').split('/'))
        s.out(open(p,'rb').read()) if os.path.isfile(p) else s.out(b'',404)
    def do_POST(s):
        d=json.loads(s.rfile.read(int(s.headers['Content-Length'])).decode('utf-8')); q=d.get('req',d); open(L,'a',encoding='utf-8').write(json.dumps(q,ensure_ascii=False)+'\n'); e=json.load(open(E,encoding='utf-8')); o=q.get('op')
        if o=='pnd_ofi_dice' and all(x['id']!=q['id'] for x in DICHO): DICHO.append({'id':q['id'],'s':1,'x':q['x'],'t':int(q['id'][1:])})
        r={'pnd_pide':{'ok':True,'id':'id-1'},'pnd_aprobado':{'ok':True,'tok':'k'*40} if e['aprobada'] else {'ok':True,'espera':1},'pnd_aqui':{'ok':True,'act':1},'pnd_act':{'ok':True},'pnd_ofi_ve':{'ok':True,'c':e.get('c',[])+DICHO},'pnd_ofi_visto':{'ok':True},'pnd_ofi_sale':{'ok':True},'pnd_ofi_dice':{'ok':True}}.get(o,{'err':'op'})
        s.out(json.dumps(r).encode())
http.server.ThreadingHTTPServer(('127.0.0.1',8126),H).serve_forever()
