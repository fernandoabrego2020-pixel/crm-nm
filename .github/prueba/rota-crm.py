import http.server,json,sys,os
L,M=sys.argv[1:3];S={'tok':'v'*44,'n':'00000000-2222-3333-4444-000000000001','viejas':[]}
def modo(): return open(M).read().strip() if os.path.exists(M) else ''
class H(http.server.BaseHTTPRequestHandler):
    def manda(s,o,c=200):
        b=json.dumps(o).encode();s.send_response(c);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def do_GET(s): s.manda({'no':1},404)
    def do_POST(s):
        r=json.loads(s.rfile.read(int(s.headers['Content-Length'])))['req'];k=str(r.get('impr') or '');op=r['op'];m=modo()
        q='buena' if k==S['tok'] else ('vieja' if k in S['viejas'] else 'otra')
        o={'ok':True} if q=='buena' else {'err':'auth'}
        if q=='buena' and op=='imp_cola' and r.get('rot') and m in('abre','corta'): o['rota']=S['n']
        if q=='buena' and op=='imp_rota':
            nu=r.get('nuevo','');bien=r['n']==S['n'] and r.get('pc')==os.environ['COMPUTERNAME'] and len(nu)==64
            o={'ok':True} if bien else {'err':'otra compu'}
            if bien: S['viejas'].append(S['tok']);S['tok']=nu;open(M,'w').write('')
        open(L,'a').write(json.dumps({'op':op,'q':q,'v':r.get('v'),'r':list(o)})+'\n')
        if op=='imp_rota' and m=='corta': s.connection.close();return   # el CRM si la guardo pero la respuesta nunca llego
        s.manda(o)
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8128),H).serve_forever()
