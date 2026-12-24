import http.server,json,base64,sys,time
LOG=sys.argv[1];S={'q':0,'n':0,'fallas':1}
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        r=json.loads(s.rfile.read(int(s.headers['Content-Length'])))['req'];o={'ok':True}
        if r['op']=='vta_quien' and S['fallas']:          # la primera vez se cae el internet: debe reintentar
            S['fallas']-=1;s.send_response(500);s.end_headers();return
        open(LOG,'a',encoding='utf-8').write(json.dumps(r,ensure_ascii=False)+'\n')
        if r['op']=='vta_on': o={'ok':True,'vta':1}
        if r['op']=='vta_pend': o={'ok':True,'nc':1,'qj':14,'pr':None,'es':-1,'in':6,'ci':5}
        if r['op']=='vta_quien': S['q']=time.time()
        if r['op']=='vta_compra' and r.get('id')=='C1766540077777':
            if r['st']=='resp': S['resp']=1
            if r['st']=='vigila': o={'ok':True,'fin':0,'voy':'' if S.get('resp') else '1 MH 125, serie …1371\nCosto $20,900'}
        if r['op']=='vta_fac' and r['st']=='vigila':
            S['f']=S.get('f',0)+1;o={'ok':True,'fin':1 if S['f']>2 else 0,'pide':'Resuelve el captcha en Chrome y pica OK'}
        if r['op']=='vta_rep':
            S['n']+=1;D=b'PK'+b'0'*3000000;b=base64.b64encode(D).decode();T=2000000;n=-(-len(b)//T);i=int(r.get('i') or 0)
            o={'ok':True,'listo':0} if not S['q'] or S['n']<3 else {'ok':True,'listo':1,'nombre':'REPVENTAS LERMA SIMULADO.xlsx','n':n,'i':i,'b64':b[i*T:(i+1)*T]}
        b=json.dumps(o).encode();s.send_response(200);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(s,*a): pass
http.server.HTTPServer(('127.0.0.1',8124),H).serve_forever()
