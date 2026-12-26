import http.server,json,base64,sys,time
LOG=sys.argv[1];S={'q':0,'n':0,'fallas':1}
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        r=json.loads(s.rfile.read(int(s.headers['Content-Length'])))['req'];o={'ok':True}
        if r['op']=='vta_quien' and S['fallas']:          # la primera vez se cae el internet: debe reintentar
            S['fallas']-=1;s.send_response(500);s.end_headers();return
        open(LOG,'a',encoding='utf-8').write(json.dumps(r,ensure_ascii=False)+'\n')
        if r['op']=='vta_on': o={'ok':True,'vta':1}
        if r['op']=='pnd_qcom': o={'ok':True,'c':[['Compu Lerma · 24/12 · 9:00','Comentario guardado']]}
        V=str(r.get('impr','')).startswith('vend')
        if r['op']=='imp_pide': o={'ok':True,'id':'P2'}
        if r['op']=='imp_aprobado': o={'ok':True,'tok':'gte-'+'y'*44,'suc':r.get('suc','')}
        if r['op']=='pnd_aqui': o={'ok':True,'act':1}
        if r['op']=='pnd_pide': o={'ok':True,'id':'P1'}
        if r['op']=='pnd_aprobado': S['ap']=S.get('ap',0)+1;o={'ok':True,'espera':1} if S['ap']<2 else {'ok':True,'tok':'vend-'+'x'*40,'suc':'lerma'}
        if r['op']=='pnd_ver' and not V: o={'ok':True,'suc':'lerma','rol':'g','k':{'nc':{'n':1,'l':[['Winmex Classic 190','Ticket 1204 · 22 dic','','$3,200']]},'qj':{'n':42,'l':[{'k':'U|%d|x'%i,'m':'Lerma · 23 dic · 9:0%d'%(i%10),'n':'Queja de prueba %d'%i,'ch':[['abierto','r'],['rojo',''],['garantia','']],'x':'Resumen','d':[['Qué hacer','Llamarle']],'tel':'72200000%02d'%i,'c':[]} for i in range(40)]},'pr':{'n':None,'l':[]}}}
        if r['op']=='pnd_ver' and V: o={'ok':True,'suc':'lerma','rol':'v','k':{'es':{'n':-1,'l':[]},'in':{'n':1,'l':[['Juan Falso','No contestó la cotización','7220000088','Zayuri']]},'ci':{'n':2,'l':[['María Falsa','Viene a ver la moto · Leo','7220000077','Hoy'],['Pedro Falso','Trae sus papeles','7220000078','Mañana']]}}}
        if r['op']=='vta_quien': S['q']=time.time()
        if r['op']=='vta_compra' and r.get('id')=='C1766540077777':
            if r['st']=='resp': S['resp']=1
            if r['st']=='vigila': o={'ok':True,'fin':0,'voy':'' if S.get('resp') else '1 MH 125, serie …1371\nCosto $20,900'}
        if r['op']=='vta_fac' and r['st']=='vigila':
            S['f']=S.get('f',0)+1;o={'ok':True,'fin':1 if S['f']>2 else 0,'pide':'Resuelve el captcha en Chrome y pica OK'}
        if r['op']=='vta_fac' and r.get('id')=='ab12cd99' and r['st']=='vigila': o={'ok':True,'fin':0,'pide':'' if S.get('li') else 'Resuelve el captcha en Chrome'}
        if r['op']=='vta_fac' and r.get('id')=='ab12cd99' and r['st']=='listo': S['li']=1
        if r['op']=='vta_fac' and r.get('id')=='ab12cd98' and r['st']=='vigila': S['z']=S.get('z',0)+1;o={'ok':True,'fin':1,'paso':1} if S['z']>1 else {'ok':True,'fin':0,'pide':'Escribe el folio del ticket'}
        if r['op']=='vta_fac' and r.get('id')=='ab12cd97' and r['st']=='vigila': o={'ok':True,'fin':0,'pide':'Crea la cuenta de G500'}
        if r['op']=='vta_rep':
            S['n']+=1;D=b'PK'+b'0'*3000000;b=base64.b64encode(D).decode();T=2000000;n=-(-len(b)//T);i=int(r.get('i') or 0)
            o={'ok':True,'listo':0} if not S['q'] or S['n']<3 else {'ok':True,'listo':1,'nombre':'REPVENTAS LERMA SIMULADO.xlsx','n':n,'i':i,'b64':b[i*T:(i+1)*T]}
        b=json.dumps(o).encode();s.send_response(200);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def log_message(s,*a): pass
http.server.HTTPServer(('127.0.0.1',8124),H).serve_forever()
