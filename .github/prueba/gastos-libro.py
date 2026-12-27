import openpyxl,sys,datetime as D,random,json
random.seed(7); wb=openpyxl.Workbook(); wb.remove(wb.active); esp={}
RU=[('EGRESO','COMISION'),('EGRESO ','Nominas'),('EGRESO','COMPRAS'),('EGRESO','FLETES '),('INGRESO','VENTA'),('PROPIAS','PROPIAS'),('EGRESO','SAT'),('EGRESO',None)]
for k,h in enumerate(['TEN BAZ ','LER BAZ','ATL BAZ','SAN BAZ','ALM BAZ','VBR BAZ','Off RoadBAZ']):
    ws=wb.create_sheet(h); fac=k<3; ws['C2']='DEPOSITO'; ws['I4']=83096385.37
    H=['Operación','Tipo','Rubro','Fecha','Mes ','Concepto ']+(['Factura',' Importe ','Saldo'] if fac else [' Importe ','Saldo'])
    if k==3: H=['Operación','Tipo','Rubro','Fecha','Mes ','Concepto ','Factura',' Importe ']   # encabezado corrido: el importe de verdad esta en H
    for i,x in enumerate(H): ws.cell(5,2+i,x)
    sal=1000.0; r=6; T={}
    for d in range(-40,361):
        f=D.date(2026,1,1)+D.timedelta(days=d)
        for j in range(3):
            t,ru=random.choice(RU); imp=round(random.uniform(5,90000)*(1 if t=='INGRESO' else -1),2); sal=round(sal+imp,2); mes=D.date(f.year,f.month,1)
            ws.cell(r,2,r); ws.cell(r,3,t); ws.cell(r,4,ru); ws.cell(r,5,D.datetime(f.year,f.month,f.day)); ws.cell(r,7,'CONCEPTO PRIVADO & <x>')
            z=random.random(); ws.cell(r,6,D.datetime(mes.year,mes.month,1) if z<.9 else ('dic-26' if mes.month==12 and mes.year==2026 else D.datetime(mes.year,mes.month,1)))
            c=9 if fac else 8; ws.cell(r,c,imp); ws.cell(r,c+1,sal); r+=1
            if f.year==2026: q=(f'{mes:%Y-%m}',' '.join(t.split()).upper(),' '.join((ru or '').split()).upper()); T[q]=[T.get(q,[0,0])[0]+1,T.get(q,[0,0])[1]+imp]
    if k==0:
        for q in range(r,r+120000): ws.cell(q,3).number_format='0.00'   # miles de renglones vacios con formato
    esp[h.strip()]=sorted([a,b,c,v[0],round(v[1],2)] for (a,b,c),v in T.items())
wb.create_sheet('TEN VTAS')['A1']='no'; wb.save(sys.argv[1]); json.dump(esp,open(sys.argv[2],'w'))
