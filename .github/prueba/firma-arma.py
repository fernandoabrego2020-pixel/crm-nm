"""arma un sitio de mentira. firma-arma.py <repo> <sitio> <llaves> <version> <caso>"""
import sys,os,shutil,json,hashlib
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__))); import firmar as F
R,S,K,V,C=sys.argv[1:6]; A,B=K+'/a.pem',K+'/b.pem'
os.makedirs(K,exist_ok=True)
for f in (A,B):
    if not os.path.exists(f): F.nueva(f)
ka,kb=F.lee(A),F.lee(B); P=S+'/programa'; shutil.rmtree(P,ignore_errors=True); shutil.copytree(R+'/programa',P); shutil.copy(R+'/sicar-subir.ps1',S)
def cam(f,g):
    x=open(P+'/'+f,encoding='utf-8-sig',newline='').read(); y=g(x); assert x!=y; open(P+'/'+f,'w',encoding='utf-8-sig',newline='').write(y)
import re
cam('agente.ps1',lambda x:re.sub(r"\$FirmaT = '[^']*'","$FirmaT = '"+F.firma(kb if C=='nosabe' else ka,b'novamotos')+"'",re.sub(r"\$FIRMAS = @\('[^']*'\)","$FIRMAS = @('"+F.publica(ka)+"')",x)))
if V!='1.15.0': cam('horario.ps1',lambda x:x+'\r\n# '+V+'\r\n')
def ver():
    j=json.load(open(P+'/version.json',encoding='utf-8')); j['version']=V; j['autoprueba']=''; j['archivos']={n:hashlib.sha256(open(P+'/'+n,'rb').read()).hexdigest() for n in j['archivos']}; open(P+'/version.json','w',encoding='utf-8',newline='').write(json.dumps(j,indent=1))
ver(); v=lambda:open(P+'/version.json','rb').read(); w=lambda f,t:open(f,'w').write(t); sic=lambda:open(S+'/sicar-subir.ps1','rb').read()
w(P+'/version.firma',F.firma(ka,v())); w(S+'/sicar-subir.firma',F.firma(ka,sic()))
if C=='sinfirma': os.remove(P+'/version.firma')
if C=='otrallave': w(P+'/version.firma',F.firma(kb,v()))
if C=='basura': w(P+'/version.firma','esto no es una firma')
if C=='archivo': open(P+'/ventanas.ps1','ab').write(b'\r\n# malo\r\n')
if C=='lista': open(P+'/ventanas.ps1','ab').write(b'\r\n# malo\r\n'); ver()   # cambia el archivo y su huella, con la firma de antes
if C in('sicmalo','sicbueno'): open(S+'/sicar-subir.ps1','ab').write(b'\r\n# otro\r\n')
if C=='sicbueno': w(S+'/sicar-subir.firma',F.firma(ka,sic()))
print(V,C)
