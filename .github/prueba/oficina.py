import http.server,json,sys,os,time,base64
L,E,R=sys.argv[1:4]; DICHO=[]; HECHO=[]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(s,*a):pass
    def out(s,b,c=200):s.send_response(c);s.send_header('Content-Length',str(len(b)));s.end_headers();s.wfile.write(b)
    def do_GET(s):
        p=os.path.join(R,*s.path.split('?')[0].replace('/crm-nm/','').split('/'))
        s.out(open(p,'rb').read()) if os.path.isfile(p) else s.out(b'',404)
    def do_POST(s):
        e=json.load(open(E,encoding='utf-8')); n=int(s.headers['Content-Length']); b=b''; pr=lambda x:n>300000 and open(L,'a',encoding='utf-8').write('{"paso": "%s %s %d"}\n'%(time.strftime('%H:%M:%S'),x,len(b))); pr('empieza')
        try:
            while len(b)<n:
                x=s.rfile.read(min(65536,n-len(b)))
                if not x: raise OSError('cortado')
                b+=x
                if len(b)//1000000!=(len(b)-len(x))//1000000: pr('va')
                if n>300000:
                    try: v=json.load(open(E,encoding='utf-8')).get('lento')   # el internet puede mejorar a la mitad
                    except Exception: v=0
                    if v: time.sleep(v)
        except OSError: open(L,'a',encoding='utf-8').write('{"cortado": %d}\n'%len(b)); s.close_connection=True; return
        d=json.loads(b.decode('utf-8')); q=d.get('req',d); o=q.get('op'); b64=q.pop('b64',None); q['peso']=len(b64) if b64 else 0; open(L,'a',encoding='utf-8').write(json.dumps(q,ensure_ascii=False)+'\n')
        if e.get('sin') and o in('pnd_ofi_sube','pnd_ofi_baja'): s.close_connection=True; s.connection.close(); return
        cu={'a':'g','b':'v'}.get(str(q.get('impr',''))[:1]) if len(set(str(q.get('impr',''))))==1 else None; dq={'q':cu,'_pc':q.get('pc'),'_cta':q.get('cta')} if cu else {}   # de cual compu de la agencia
        if e.get('perm') and cu=='v' and str(o).startswith('pnd_ofi_'): return s.out(b'{"err":"perm"}')   # el servidor de antes
        if o=='pnd_ofi_sube':
            if e.get('no'): return s.out(json.dumps({'err':e['no']}).encode())
            ya=any(x['id']==q['id'] for x in DICHO); f=base64.b64decode(b64)
            if not ya: os.makedirs(E+'.d',exist_ok=True); open(os.path.join(E+'.d',q['id']+'_'+q['n']),'wb').write(f); DICHO.append({'id':q['id'],'s':1,'x':'Archivo: '+q['n'],'t':int(time.time()*1000),'a':{'n':q['n'],'z':len(f),'s':1},**dq})
            if e.get('corta'): s.close_connection=True; s.connection.close(); return
            return s.out(json.dumps({'ok':True,'ya':1} if ya else {'ok':True}).encode())
        if o=='pnd_ofi_baja':
            f=e.get('arch',{}).get(q['id']); return s.out(json.dumps({'ok':True,'n':f[0],'b64':base64.b64encode(open(f[1],'rb').read()).decode()} if f else {'err':'falta'}).encode())
        if o=='pnd_ofi_dice' and all(x['id']!=q['id'] for x in DICHO): DICHO.append({'id':q['id'],'s':1,'x':q['x'],'t':int(q['id'][1:14]),**dq})
        if o=='imp_hecho': HECHO.append(q.get('j')); return s.out(b'{"ok":true}')
        if o=='imp_cola' and e.get('hoja') and e['hoja'] not in HECHO: return s.out(json.dumps({'ok':True,'j':e['hoja'],'n':1,'b64':base64.b64encode(b'%PDF-1.4 hoja de ejemplo').decode()}).encode())
        cta=str(q.get('cta') or ''); corto=lambda c:c[6:] if str(c or '').startswith('Valle ') else ''   # aqui la agencia siempre es Valle
        c0=e.get('c',[])+DICHO if cu else [z for z in e.get('c',[])+DICHO if not z.get('cp')]
        ve=[]
        for z in c0:
            if z.get('cp') and z['cp']!=cta: continue
            w={k:v for k,v in z.items() if k[0]!='_' and k!='cp'}
            if z.get('cp'): w['pe']=1
            if corto(z.get('_cta')): w['qn']=corto(z['_cta'])
            if z.get('_pc') and z['_pc']!=q.get('pc'): w['ot']=1
            ve.append(w)
        rv={'ok':True,'c':ve}
        if not e.get('sinti'): rv.update({'ti':(corto(cta)+', Valle' if corto(cta) else 'Valle, vendedores' if cu=='v' else 'Valle, gerente') if cu else 'Sergio','cta':cta if corto(cta) else ''})
        if any(z.get('cp') and z['cp']!=cta for z in c0): rv['pn']=1
        r={'pnd_pide':{'ok':True,'id':'id-1'},'pnd_aprobado':{'ok':True,'tok':'k'*40} if e['aprobada'] else {'ok':True,'espera':1},'pnd_aqui':{'ok':True,'act':1},'pnd_act':{'ok':True},'pnd_ofi_ve':rv,'pnd_ofi_visto':{'ok':True},'pnd_ofi_sale':{'ok':True},'pnd_ofi_dice':{'ok':True}}.get(o,{'err':'op'})
        s.out(json.dumps(r).encode())
http.server.ThreadingHTTPServer(('127.0.0.1',8126),H).serve_forever()
