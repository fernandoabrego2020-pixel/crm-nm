import http.server,json,sys
L=sys.argv[1];S={'pr':[['Winmex 250/MH 250CC','Atlacomulco la vendió en $53,000. Ana la da en $52,900.','','','pok',53000,52900],['Winmex MH50','Lerma la vendió en $11,500. Ana la da en $12,900.','','','pok',11500,12900],['AODES Workcross 1000 X3 (HVAC)','Aquí se vendió en $1,409,900. Ana la da en $1,409,000.','','','pok',1409900,1409000]]}
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        r=json.loads(s.rfile.read(int(s.headers['Content-Length'])))['req'];o={'ok':True}
        open(L,'a',encoding='utf-8').write(json.dumps(r,ensure_ascii=False)+'\n')
        if r['op']=='vta_on': o={'ok':True,'vta':1}
        if r['op']=='pnd_ver': o={'ok':True,'suc':'lerma','rol':'g','k':{'nc':{'n':0,'l':[]},'qj':{'n':0,'l':[]},'pr':{'n':len(S['pr']),'l':S['pr']}}}
        if r['op'] in ('pnd_prc','pnd_pok'):
            if r['m'].startswith('AODES') and not S.get('f'): S['f']=1;o={'err':'ya no está'}
            else: S['pr']=[x for x in S['pr'] if x[0]!=r['m']]
        b=json.dumps(o).encode();s.send_response(200);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8124),H).serve_forever()
