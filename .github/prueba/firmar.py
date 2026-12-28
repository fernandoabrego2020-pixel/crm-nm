"""Firma lo que bajan las compus. Uso, desde la raiz de crm-nm ya con sus huellas: python3 firmar.py <llave.pem>
Deja programa/version.firma y sicar-subir.firma. Sin esto las compus (1.15.0 en adelante) NO se actualizan. La llave no va en GitHub.
python3 firmar.py nueva <llave.pem>: hace una llave y ensena su parte publica y la firma de prueba para agente.ps1."""
import sys,base64,json,hashlib
from cryptography.hazmat.primitives import hashes,serialization as S
from cryptography.hazmat.primitives.asymmetric import rsa,padding
b=lambda n:base64.b64encode(n.to_bytes((n.bit_length()+7)//8,'big')).decode()
def lee(f): return S.load_pem_private_key(open(f,'rb').read(),None)
def firma(k,d): return base64.b64encode(k.sign(d,padding.PKCS1v15(),hashes.SHA256())).decode()
def publica(k): n=k.public_key().public_numbers(); return f'<RSAKeyValue><Modulus>{b(n.n)}</Modulus><Exponent>{b(n.e)}</Exponent></RSAKeyValue>'
def nueva(f):
    import os
    k=rsa.generate_private_key(65537,3072); fd=os.open(f,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600); os.write(fd,k.private_bytes(S.Encoding.PEM,S.PrivateFormat.PKCS8,S.NoEncryption())); os.close(fd)
def main(a):
    if a[0]=='nueva': nueva(a[1]); k=lee(a[1]); print(publica(k)); print(firma(k,b'novamotos')); return
    k=lee(a[0]); v=open('programa/version.json','rb').read()
    ag=open('programa/agente.ps1',encoding='utf-8-sig').read(); assert publica(k) in ag,'esta llave no es la que traen las compus'
    for n,h in json.loads(v)['archivos'].items(): assert hashlib.sha256(open('programa/'+n,'rb').read()).hexdigest()==h,('huella',n)
    open('programa/version.firma','w').write(firma(k,v)); open('sicar-subir.firma','w').write(firma(k,open('sicar-subir.ps1','rb').read())); print('firmado',json.loads(v)['version'])
if __name__=='__main__': main(sys.argv[1:])
