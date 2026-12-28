"""la prueba usa su propia llave: firma-cambia.py llave <sitio> <llaves> (se la pone al agente) | firma <sitio> <llaves> (firma lo que haya)"""
import sys,os,re,json,hashlib
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import firmar as F
C,S,K=sys.argv[1:4]; os.makedirs(K,exist_ok=True); A=K+'/a.pem'; P=S+'/programa'
if not os.path.exists(A): F.nueva(A)
k=F.lee(A)
if C=='llave':
    x=open(P+'/agente.ps1',encoding='utf-8-sig',newline='').read(); y=re.sub(r"\$FirmaT = '[^']*'",lambda m:"$FirmaT = '"+F.firma(k,b'novamotos')+"'",re.sub(r"\$FIRMAS = @\('[^']*'\)",lambda m:"$FIRMAS = @('"+F.publica(k)+"')",x)); assert x!=y
    open(P+'/agente.ps1','w',encoding='utf-8-sig',newline='').write(y); j=json.load(open(P+'/version.json',encoding='utf-8-sig')); j['archivos']['agente.ps1']=hashlib.sha256(open(P+'/agente.ps1','rb').read()).hexdigest(); open(P+'/version.json','w',encoding='utf-8',newline='').write(json.dumps(j,indent=1))
open(P+'/version.firma','w').write(F.firma(k,open(P+'/version.json','rb').read()))
