$ErrorActionPreference='Stop'; $script:mal=0; trap { try{ (Reg) -split "`n"|Select-Object -Last 60|ForEach-Object{ Write-Host "  $($_.Trim())" } }catch{}; Write-Host "TRONO: $($_.Exception.Message) linea $($_.InvocationInfo.ScriptLineNumber): $($_.InvocationInfo.Line.Trim())"; exit 1 }
function Ok($c,$t){ if($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
$R=$env:GITHUB_WORKSPACE; $B=Join-Path $env:RUNNER_TEMP 'cola'; $PX=Join-Path $B 'programa'; New-Item -ItemType Directory -Force $PX,"$B\sicar-trabajo\pdf","$B\papeles","$PX\ventas"|Out-Null; Copy-Item (Join-Path $R 'programa\*') $PX -Recurse -Force
$zu=Join-Path $env:RUNNER_TEMP 'su.zip'; Invoke-WebRequest 'https://www.sumatrapdfreader.org/dl/rel/3.5.2/SumatraPDF-3.5.2-64.zip' -OutFile $zu -UseBasicParsing; Expand-Archive $zu (Join-Path $env:RUNNER_TEMP 'su') -Force; Copy-Item (Get-ChildItem (Join-Path $env:RUNNER_TEMP 'su') -Filter *.exe|Select-Object -First 1 -Expand FullName) "$B\SumatraPDF.exe"
[IO.File]::WriteAllText("$B\cfg.json",'{"suc":"santiago","tok":"'+('a'*40)+'","rol":"gerente","url":"http://127.0.0.1:9/"}')
# impresora de mentira, con cola de verdad: lo impreso cae en un archivo y Windows anota cada trabajo
wevtutil sl Microsoft-Windows-PrintService/Operational /e:true; $Sal=Join-Path $B 'salida.pdf'; Add-PrinterPort -Name $Sal; Add-Printer -Name 'Brother PRUEBA' -DriverName 'Microsoft Print To PDF' -PortName $Sal
function Impresos { @(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-PrintService/Operational';Id=307} -EA SilentlyContinue | Sort-Object TimeCreated | ForEach-Object { [pscustomobject]@{doc=[string]$_.Properties[1].Value;pg=[int]$_.Properties[7].Value;t=$_.TimeCreated} }) }
# hojas de ejemplo: el numero de hojas dice cual es
@'
import sys,os
from reportlab.pdfgen import canvas
from reportlab.lib.utils import ImageReader
from PIL import Image
d=sys.argv[1]; im=Image.effect_noise((900,700),60).convert('RGB')
def h(n,k,t):
    c=canvas.Canvas(os.path.join(d,n),pagesize=(612,792))
    for i in range(k):
        c.setFont('Helvetica',18); c.drawString(60,740,f'{t} hoja {i+1} de {k}')
        for r in range(40): c.setFont('Helvetica',9); c.drawString(60,700-r*8,'Renglon inventado de la prueba 0123456789 abcdefghijklmnopqrstuvwxyz '*1)
        c.drawImage(ImageReader(im),60,60,480,300); c.showPage()
    c.save()
for p,a in (('1',0),('2',1)):
    h(p+'_prim.pdf',2,'primero'); h(p+'_junto.pdf',4+a,'junto'); h(p+'_medio.pdf',2+a,'medio'); h(p+'_final.pdf',10+a,'final'); h(p+'_todo.pdf',12+2*a,'todo')
h('nombre.pdf',7,'con nombre'); h('folio.pdf',9,'folio bueno'); h('otro.pdf',1,'ajeno')
'@ | Set-Content "$B\hojas.py" -Encoding UTF8; pip install --quiet reportlab pillow 2>&1|Out-Null; $Mues="$B\muestra"; New-Item -ItemType Directory -Force $Mues|Out-Null; python "$B\hojas.py" $Mues; if($LASTEXITCODE){throw 'hojas'}
. (Join-Path $PX 'papeles.ps1') -SoloFunciones; $ErrorActionPreference='Stop'
$GuF=Join-Path $PX 'guardia.ps1'; $er=$null; $ast=[Management.Automation.Language.Parser]::ParseFile($GuF,[ref]$null,[ref]$er); foreach($n in 'ImpCola','ImpPor','ImpDecide','ImpQuita'){ . ([scriptblock]::Create($ast.Find({param($z) $z -is [Management.Automation.Language.FunctionDefinitionAst] -and $z.Name -eq $n}.GetNewClosure(),$true).Extent.Text)) }
$Modo='si'; $script:Viejo=$false; $script:Tarda=2
$script:Lento=$false; $script:Tcs=@{}; $Bien='{"ok":true,"rf":"000001","fin":"MAXIKASH"}'
$ApReal=${function:ApartaPide}
function ApartaPide($fo,$x){ $c=New-Object 'Threading.Tasks.TaskCompletionSource[string]'; if($script:Lento){ $script:Tcs[$fo]=$c }else{ $c.SetResult($Bien) }; return $c.Task }
function Arma($fo,$v,$pre,$eng,$rf,$fin,$hoy,$tel,$sub){ $dir=Join-Path $Tra $fo; $k=((Clave $pre $eng) -replace '\|','-')+$sub; $out=Join-Path $dir "$k\x"; New-Item -ItemType Directory -Force $out|Out-Null; $m=$(if($pre -eq 200){'2'}else{'1'}); $script:Rf=$rf; $mf=$(if($sub){'folio'}else{"${m}_final"})
  $c="Start-Sleep -Milliseconds 700; Copy-Item '$Mues\${m}_prim.pdf' '$out\0_PRIMERO.pdf'; Start-Sleep $($script:Tarda); "; if(-not $script:Viejo){ foreach($q in 'junto','medio'){ $c+="Copy-Item '$Mues\${m}_$q.pdf' '$out\A_$($q.ToUpper()).pdf'; " }; $c+="Copy-Item '$Mues\$mf.pdf' '$out\A_FINAL.pdf'; " }; $c+="Copy-Item '$Mues\${m}_todo.pdf' '$out\1_IMPRIMIR_TODO_hoja_blanca.pdf'"
  $i=New-Object Diagnostics.ProcessStartInfo; $i.FileName='powershell.exe'; $i.Arguments="-NoProfile -EncodedCommand "+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($c)); $i.UseShellExecute=$false; $i.CreateNoWindow=$true; $i.RedirectStandardOutput=$true; $i.RedirectStandardError=$true; $p=[Diagnostics.Process]::Start($i)
  return @{p=$p;so=$p.StandardOutput.ReadToEndAsync();se=$p.StandardError.ReadToEndAsync();out=(Split-Path $out);ped="$dir\no.json";k=(Clave $pre $eng);tel=[string]$tel;t=Get-Date;prim=$null;fin=$null;ok=$false} }
function Vendedor($s,$w,$fo,$ruta){ if($w.vend){ return "$Mues\nombre.pdf" }; return $ruta }
$script:V=@()
function Factura($fo){ [IO.File]::WriteAllText("$B\sicar-trabajo\pdf\$fo factura.pdf","%PDF-1.4 inventada $('x'*200)`n%%EOF"); $script:V+=@{factura=@{serie_folio=$fo;fecha=(Get-Date).ToString('yyyy-MM-dd HH:mm:ss');total=100};serie_vin='X';cliente=@{nombre='X'};sugerido=@{enganche=10;financiera=90}}; [IO.File]::WriteAllText($LocF,(@{ventas=$script:V}|ConvertTo-Json -Depth 8)); Cuadro $fo 100 'no' '' }
function Cuadro($fo,$pre,$paq,$vend){ [IO.File]::WriteAllText("$PX\ventas\$fo.json",(@{precio=$pre;enganche=10;paquete=$paq;vend=$vend}|ConvertTo-Json)) }
function Vuelta { LeeVentas; Nuevas; foreach($f in @($script:J.Keys)){ Paso $f }; CargaBasura }
function Anda([scriptblock]$c,$s){ $t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt $s){ Vuelta; if(& $c){return $true}; Start-Sleep -Milliseconds 250 }; return $false }
function Reg { [IO.File]::ReadAllText("$B\registro.txt") }; function EnPausa { @([NmC]::Lista('Brother PRUEBA','trabajo_P')|Where-Object{$_.St -band 1}).Count }
function Quieto { $a=-1; for($i=0;$i -lt 20;$i++){ Start-Sleep 2; $b=@(Impresos).Count; if($b -eq $a -and -not @([NmC]::Lista('Brother PRUEBA','trabajo_')|Where-Object{-not($_.St -band 1)}).Count){ break }; $a=$b }; return @(Impresos).Count }
function Son($desde){ @(Impresos|Select-Object -Skip $desde|ForEach-Object{$_.pg}) -join ',' }
function Cuenta($re){ @([regex]::Matches((Reg),$re)).Count }
Write-Host '== cargar antes del clic'
$n0=Quieto; Factura 'PRU-1'; Ok (Anda { $script:J['PRU-1'].car.b.listo } 60) 'lo primero y el resto quedan cargados'; Ok ((EnPausa) -eq 2) "en pausa: $(EnPausa)"; [void](Anda { $false } 12); Ok (@(Impresos).Count -eq $n0 -and -not (Test-Path $Sal)) 'en 12 s no sale ni una hoja'
[NmC]::Lista('Brother PRUEBA','trabajo_P')|ForEach-Object{ Write-Host "  $($_.Doc) estado $($_.St) hojas $($_.Tot)" }
$t=Get-Date; Cuadro 'PRU-1' 100 'mandando' ''; Ok (Anda { @(Impresos).Count -gt $n0 } 20) 'al confirmar sale'; $s1=((Impresos)[$n0].t-$t).TotalSeconds; Ok ($s1 -lt 3) ('lo primero, completo, a {0:N1} s del clic' -f $s1); [void](Quieto); Ok ((Son $n0) -eq '4') 'son las 4 primeras'
Start-Sleep 1; Cuadro 'PRU-1' 100 'si' 'Persona Inventada'; $t2=Get-Date; Ok (Anda { @(Impresos).Count -ge $n0+2 } 30) 'con el nombre sale el resto'; [void](Quieto); Ok ((Son $n0) -eq '4,7') "hojas: $(Son $n0) (el resto trae el nombre)"; Write-Host ('  el resto a {0:N1} s de picar el nombre' -f ((Impresos)[$n0+1].t-$t2).TotalSeconds)
Ok (Anda { $script:J['PRU-1'].est -eq 'fin' } 40) 'dice que salieron todas'; Ok ((EnPausa) -eq 0 -and -not @(Get-ChildItem $B -Filter 'trabajo_P*.pdf').Count) 'no queda nada en pausa ni archivos'; [void](Anda { $false } 4); Ok (@(Impresos).Count -eq $n0+2) 'ninguna hoja doble'
Write-Host '== nadie pica el nombre'
$n0=Quieto; Factura 'PRU-2'; [void](Anda { $script:J['PRU-2'].car.b.listo } 60); $t=Get-Date; Cuadro 'PRU-2' 100 'si' ''; Ok (Anda { @(Impresos).Count -ge $n0+2 } 40) 'sale todo'; $l=Impresos; [void](Quieto); Ok ((Son $n0) -eq '4,10') "hojas: $(Son $n0)"; Ok (($l[$n0+1].t-$t).TotalSeconds -lt 15) ('el resto a {0:N1} s del clic, ya estaba cargado' -f ($l[$n0+1].t-$t).TotalSeconds); Ok ((Cuenta 'PRU-2: el resto sale de la impresora') -eq 1) 'se solto el que estaba en pausa'; [void](Anda { $script:J['PRU-2'].est -eq 'fin' } 40)
Write-Host '== corrigen el precio'
$n0=Quieto; Factura 'PRU-3'; [void](Anda { $script:J['PRU-3'].car.b.listo } 60); Cuadro 'PRU-3' 200 'si' 'X'; Ok (Anda { $script:J['PRU-3'].est -eq 'fin' } 60) 'sale'; [void](Quieto); $q=Son $n0; Ok ($q -match '^(2,3|5),7$') "solo hojas con el precio nuevo: $q"; Ok ((Cuenta 'PRU-3: cambiaron los datos, se borra') -eq 1 -and (EnPausa) -eq 0) 'lo cargado con el precio anterior se borro'
Write-Host '== corrigen despues de confirmar'
$n0=Quieto; Factura 'PRU-3B'; [void](Anda { $script:J['PRU-3B'].car.b.listo } 60); Cuadro 'PRU-3B' 100 'si' ''; [void](Anda { $script:J['PRU-3B'].est -eq 'resto' } 10); Cuadro 'PRU-3B' 200 'si' 'X'; Ok (Anda { $script:J['PRU-3B'].est -eq 'fin' } 60) 'sale'; [void](Quieto); $q=Son $n0; Ok ($q -match '^4,(2,3|5),7$') "las 4 de antes y las corregidas completas: $q"; Ok ((EnPausa) -eq 0) 'el resto viejo no salio ni quedo'
Write-Host '== confirman antes de que este armado'
$n0=Quieto; $script:Tarda=6; Factura 'PRU-4'; [void](Anda { $script:J['PRU-4'].a } 10); $t=Get-Date; Cuadro 'PRU-4' 100 'si' ''; Ok (Anda { @(Impresos).Count -ge $n0+3 } 50) 'sale todo'; $l=Impresos; [void](Quieto); Ok ((Son $n0) -eq '2,2,10') "hojas: $(Son $n0) (las 2 primeras, el contrato y el resto)"; Write-Host ('  a {0:N1}, {1:N1} y {2:N1} s del clic; antes el contrato esperaba con el resto hasta 15 s' -f ($l[$n0].t-$t).TotalSeconds,($l[$n0+1].t-$t).TotalSeconds,($l[$n0+2].t-$t).TotalSeconds); [void](Anda { $script:J['PRU-4'].est -eq 'fin' } 40); $script:Tarda=2
Write-Host '== dos ventas seguidas'
$n0=Quieto; Factura 'PRU-5'; Factura 'PRU-6'; Ok (Anda { $script:J['PRU-5'].car.b.listo -and $script:J['PRU-6'].car.b.listo } 90) 'las dos cargadas'; Ok ((EnPausa) -eq 4) "en pausa: $(EnPausa)"; Cuadro 'PRU-6' 100 'si' 'X'; Ok (Anda { $script:J['PRU-6'].est -eq 'fin' } 40) 'sale la segunda'; [void](Quieto); Ok ((Son $n0) -eq '4,7' -and (EnPausa) -eq 2) 'la otra venta sigue esperando, no se mezcla'
Write-Host '== confirman justo mientras se esta cargando'
$nz=EnPausa; $n0=Quieto; Factura 'PRU-6B'; [void](Anda { $script:J['PRU-6B'].car.b -and -not $script:J['PRU-6B'].car.b.p.HasExited } 60); Cuadro 'PRU-6B' 100 'si' 'X'; Ok (Anda { $script:J['PRU-6B'].est -eq 'fin' -and -not $script:CarBas.Count } 60) 'sale'; [void](Quieto); Ok ((Son $n0) -eq '4,7' -and (EnPausa) -eq $nz) "hojas: $(Son $n0), no queda ningun trabajo muerto"
Write-Host '== cierran la venta sin confirmar'
Cierra 'PRU-5' 'prueba'; Ok ((EnPausa) -eq 0) 'se borra lo cargado y no imprime'
Write-Host '== el CRM no contesta el folio (29-dic, SAN-553)'
$script:Lento=$true; $n0=Quieto; Factura 'PRU-F1'; Ok (Anda { $script:J['PRU-F1'].car.a.listo } 40) 'sin folio se arma y se carga lo primero'; [void](Anda { $false } 3); Ok ((EnPausa) -eq 1) 'el resto, que lleva el recibo, no se carga'
$t=Get-Date; Cuadro 'PRU-F1' 100 'si' ''; Ok (Anda { @(Impresos).Count -gt $n0 } 20) 'al confirmar sale lo primero'; $s1=((Impresos)[$n0].t-$t).TotalSeconds; Ok ($s1 -lt 3) ('a {0:N1} s del clic, aunque el CRM siga sin contestar' -f $s1)
[void](Anda { $false } 16); Ok ((Son $n0) -eq '4') "16 s despues el resto sigue esperando su folio: $(Son $n0)"; $script:Tcs['PRU-F1'].SetResult($Bien); $t=Get-Date; Ok (Anda { @(Impresos).Count -ge $n0+2 } 40) 'llega el folio y sale el resto'; Write-Host ('  a {0:N1} s de que llego' -f ((Get-Date)-$t).TotalSeconds); [void](Quieto); Ok ((Son $n0) -eq '4,9' -and $script:Rf -eq '000001') "hojas: $(Son $n0) (9 = con el folio bueno)"; Ok (Anda { $script:J['PRU-F1'].est -eq 'fin' } 40) 'dice que salieron todas'
Write-Host '== el folio llega tarde, pero antes del clic'
$n0=Quieto; Factura 'PRU-F2'; [void](Anda { $script:J['PRU-F2'].car.a.listo } 40); $script:Tcs['PRU-F2'].SetResult($Bien); Ok (Anda { $script:J['PRU-F2'].car.b.listo } 40) 'el resto se carga ya con su folio'; Ok ((EnPausa) -eq 2) "en pausa: $(EnPausa)"; Cuadro 'PRU-F2' 100 'si' ''; Ok (Anda { $script:J['PRU-F2'].est -eq 'fin' } 60) 'sale'; [void](Quieto); Ok ((Son $n0) -eq '4,9') "hojas: $(Son $n0)"
Write-Host '== el CRM da error y a la segunda contesta'
$n0=Quieto; Factura 'PRU-F3'; [void](Anda { $script:J['PRU-F3'].apT } 10); $prim3=$script:Tcs['PRU-F3']; $prim3.SetException((New-Object Exception 'se acabo el tiempo')); Ok (Anda { $script:Tcs['PRU-F3'] -ne $prim3 } 15) 'lo vuelve a pedir'; $script:Tcs['PRU-F3'].SetResult($Bien); Cuadro 'PRU-F3' 100 'si' 'X'; Ok (Anda { $script:J['PRU-F3'].est -eq 'fin' } 60) 'sale'; [void](Quieto); Ok ((Son $n0) -match '^(4|2,2|2,2),7$') "hojas: $(Son $n0)"
Write-Host '== corrigen el precio mientras falta el folio'
$n0=Quieto; Factura 'PRU-F4'; [void](Anda { $script:J['PRU-F4'].car.a.listo } 40); Cuadro 'PRU-F4' 200 'si' ''; [void](Anda { $false } 12); $q=Son $n0; Ok ($q -match '^(5|2,3)$') "solo lo primero, con el precio nuevo: $q"; $script:Tcs['PRU-F4'].SetResult($Bien); Ok (Anda { $script:J['PRU-F4'].est -eq 'fin' } 60) 'sale'; [void](Quieto); Ok ((Son $n0) -match '^(5|2,3),9$' -and (EnPausa) -eq 0) "hojas: $(Son $n0)"
Write-Host '== el CRM nunca contesta'
$FolMax=15; $n0=Quieto; Factura 'PRU-F5'; [void](Anda { $script:J['PRU-F5'].car.a.listo } 40); $k5=$script:J['PRU-F5'].a.k; Cuadro 'PRU-F5' 100 'si' ''; Ok (Anda { -not $script:J['PRU-F5'] } 60) 'se deja al servidor'; [void](Quieto); Ok ((Son $n0) -eq '4') "nunca sale un recibo sin folio: $(Son $n0)"; Ok ((Estado 'PRU-F5' $k5) -eq 'mal') 'queda apuntado para que el servidor mande el juego completo'; Ok ((EnPausa) -eq 0) 'nada en pausa'; $FolMax=200; $script:Lento=$false
Write-Host '== la pregunta de verdad no detiene nada'
@'
import http.server,time,json
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(s):
        n=int(s.headers['Content-Length']); q=json.loads(s.rfile.read(n)); time.sleep(4); s.send_response(302); s.send_header('Location','http://127.0.0.1:8377/r?f='+q['req']['folio']+q['req']['op']); s.send_header('Content-Length','0'); s.end_headers()
    def do_GET(s):
        b=json.dumps({'ok':'PRU-Hvta_local' in s.path,'rf':'000123','fin':'GALGO'}).encode(); s.send_response(200); s.send_header('Content-Length',str(len(b))); s.end_headers(); s.wfile.write(b)
    def log_message(s,*a): pass
http.server.ThreadingHTTPServer(('127.0.0.1',8377),H).serve_forever()
'@ | Set-Content "$B\lento.py" -Encoding UTF8; $py=Start-Process python -ArgumentList "$B\lento.py" -PassThru -WindowStyle Hidden; Start-Sleep 3
$Url='http://127.0.0.1:8377/'; $w=[Diagnostics.Stopwatch]::StartNew(); $tk=& $ApReal 'PRU-H' ([pscustomobject]@{serie_vin='X';cliente=[pscustomobject]@{nombre='X';celular='1'}}); $ms=$w.ElapsedMilliseconds; Ok ($ms -lt 1000 -and -not $tk.IsCompleted) "regresa en $ms ms, sin esperar los 4 s"; [void]$tk.Wait(15000); $z=$tk.Result|ConvertFrom-Json; Ok ($z.ok -and $z.rf -eq '000123' -and $z.fin -eq 'GALGO') 'y luego trae folio y financiera'
$Url='http://127.0.0.1:9/'; $tk=& $ApReal 'PRU-H' ([pscustomobject]@{serie_vin='X';cliente=[pscustomobject]@{nombre='X'}}); try{[void]$tk.Wait(15000)}catch{}; Ok ($tk.IsFaulted) 'sin internet marca error, no truena'; Stop-Process -Id $py.Id -Force
Write-Host '== generador viejo o cargado apagado: como antes'
$script:Viejo=$true; $n0=Quieto; Factura 'PRU-7'; [void](Anda { $script:J['PRU-7'].a.ok } 30); [void](Anda { $false } 2); Ok ((EnPausa) -eq 0) 'no carga nada'; Cuadro 'PRU-7' 100 'si' 'X'; Ok (Anda { $script:J['PRU-7'].est -eq 'fin' } 60) 'sale'; [void](Quieto); Ok ((Son $n0) -eq '2,7') "hojas: $(Son $n0)"; $script:Viejo=$false
$Datos|Add-Member cola_lista ([pscustomobject]@{santiago='no'}) -Force; $n0=Quieto; Factura 'PRU-8'; [void](Anda { $script:J['PRU-8'].a.ok } 30); [void](Anda { $false } 2); Ok ((EnPausa) -eq 0) 'apagado a distancia: no carga'; Cuadro 'PRU-8' 100 'si' 'X'; Ok (Anda { $script:J['PRU-8'].est -eq 'fin' } 60) 'sale'; [void](Quieto); Ok ((Son $n0) -eq '4,7') "hojas: $(Son $n0)"; $Datos.cola_lista.santiago='si'
Write-Host '== si borran a mano lo que estaba en pausa'
$n0=Quieto; Factura 'PRU-9'; [void](Anda { $script:J['PRU-9'].car.b.listo } 60); [void][NmC]::Orden('Brother PRUEBA','trabajo_P',5,$false); Start-Sleep 1; Cuadro 'PRU-9' 100 'si' 'X'; Ok (Anda { $script:J['PRU-9'].est -eq 'fin' } 60) 'sale de todos modos'; [void](Quieto); Ok ((Son $n0) -eq '4,7') "hojas: $(Son $n0)"
Write-Host '== 25 veces con la compu cargada: nunca se adelanta'
$n0=Quieto; $car=@(1..([Environment]::ProcessorCount+1)|ForEach-Object{ Start-Process powershell.exe -ArgumentList '-NoProfile','-Command','while($true){[math]::Sqrt(2)|Out-Null}' -WindowStyle Hidden -PassThru }); $no=0; $ms=@(); $script:CarNo=''
for($i=0;$i -lt 25;$i++){ $c=Carga "carrera $i" "$Mues\otro.pdf" 'x'; if(-not $c){ $no++; $script:CarNo=''; continue }; $ms+=((Get-Date)-$c.t).TotalMilliseconds; [void]$c.p.WaitForExit(20000); CargaBorra $c }
$car|ForEach-Object{ Stop-Process -Id $_.Id -Force }; Start-Sleep 2; Ok (@(Impresos).Count -eq $n0) "se imprimieron $(@(Impresos).Count-$n0) antes de tiempo"; Ok ($no -eq 0) "no se dejaron cargar: $no"; Write-Host ('  en quedar en pausa: {0:N0} ms en promedio, {1:N0} el peor' -f ($ms|Measure-Object -Average).Average,($ms|Measure-Object -Maximum).Maximum)
Write-Host '== poliza Lifan aparte'
$script:Tarda=1; $Gen=Join-Path $B 'motor-hojas'; New-Item -ItemType Directory -Force "$Gen\plantillas"|Out-Null; Copy-Item "$Mues\1_final.pdf" "$Gen\plantillas\06b_poliza_lifan_k29.pdf"; $LG="$Gen\lifan_aparte.json"; $De=LifDescargas; $LA="$PX\avisos\lifan.json"
function LifPartes($c,$dir){ Copy-Item "$Mues\1_todo.pdf" "$dir\parte1.pdf"; Copy-Item "$Mues\2_todo.pdf" "$dir\parte2.pdf"; return $true }
function Marca($fo,$m){ $script:V[-1].moto=@{marca=$m;modelo='X'}; [IO.File]::WriteAllText($LocF,(@{ventas=$script:V}|ConvertTo-Json -Depth 8)) }
function AndaL([scriptblock]$c,$s){ $t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt $s){ Vuelta; LifVe; if(& $c){return $true}; Start-Sleep -Milliseconds 250 }; return $false }
function Av { if(Test-Path $LA){ [IO.File]::ReadAllText($LA,$Utf8)|ConvertFrom-Json } }; function Dice($x){ [IO.File]::WriteAllText("$PX\lifan-resp.json",(@{x=$x}|ConvertTo-Json -Compress)); Remove-Item $LA -Force -EA SilentlyContinue }
[IO.File]::WriteAllText($LG,'{"santiago":{"si":0,"giro":0,"inv":0,"txt":""}}'); $n0=Quieto; Factura 'PRU-L1'; Marca 'PRU-L1' 'LIFAN'; Cuadro 'PRU-L1' 100 'si' 'X'; Ok (AndaL { $script:J['PRU-L1'].est -eq 'fin' } 60) 'apagada: sale el paquete de siempre'; [void](AndaL { $false } 3); Ok ((Test-Path "$De\Poliza de garantia Lifan PRU-L1.pdf") -and -not (Av)) 'el PDF queda en Descargas y no sale ningun cuadro'
[IO.File]::WriteAllText($LG,'{"santiago":{"si":1,"giro":1,"inv":0,"txt":"Regresa las hojas tal como salieron"}}'); $n0=Quieto; Factura 'PRU-L2'; Marca 'PRU-L2' 'LIFAN'; [void](AndaL { $script:J['PRU-L2'].car.a.listo } 40); Ok (-not (Av)) 'el cuadro no sale antes de acabar la venta'; Cuadro 'PRU-L2' 100 'si' 'X'; Ok (AndaL { (Av).t -eq 'Póliza de garantía Lifan' } 60) "al acabar pregunta: $((Av).x)"; $nz=Quieto; [void](AndaL { $false } 5); Ok (@(Impresos).Count -eq $nz) 'no se confirma sola'
Dice 'si'; Ok (AndaL { (Av).t -eq 'Parte 1' } 20) "$((Av).t): $((Av).x)"; Dice 'p1'; Ok (AndaL { (Av).t -eq 'Parte 2, doble cara' } 40) "$((Av).t): $((Av).x)"; [void](Quieto); Ok ((Son $nz) -eq '12') 'salio la parte 1'; Dice 'p2'; Ok (AndaL { (Av).t -eq 'Póliza lista' } 40) "$((Av).t): $((Av).x)"; [void](Quieto); Ok ((Son $nz) -eq '12,14') 'salio la parte 2'; Ok (-not (Test-Path "$Tra\lifan PRU-L2")) 'no deja archivos sueltos'; Remove-Item $LA -Force
Factura 'PRU-L3'; Marca 'PRU-L3' 'LIFAN'; Cuadro 'PRU-L3' 100 'si' 'X'; [void](AndaL { (Av).t -eq 'Póliza de garantía Lifan' } 60); $nz=Quieto; Dice 'no'; [void](AndaL { $false } 4); Ok (-not (Av) -and @(Impresos).Count -eq $nz -and (Test-Path "$De\Poliza de garantia Lifan PRU-L3.pdf")) 'si dicen que no: no imprime y queda en Descargas'
Factura 'PRU-L4'; Marca 'PRU-L4' 'WINMEX'; Cuadro 'PRU-L4' 100 'si' 'X'; [void](AndaL { $script:J['PRU-L4'].est -eq 'fin' } 60); [void](AndaL { $false } 3); Ok (-not (Av) -and -not (Test-Path "$De\Poliza de garantia Lifan PRU-L4.pdf")) 'otra marca: nada'
Write-Host '== se apaga con la cola cargada'
Ok ((EnPausa) -eq 0) 'nada quedo de las ventas de antes'; $n0=Quieto; Factura 'PRU-10'; [void](Anda { $script:J['PRU-10'].car.b.listo } 60); $x=Start-Process "$B\SumatraPDF.exe" -ArgumentList @('-print-to','"Brother PRUEBA"','-silent',"`"$Mues\otro.pdf`"") -PassThru; $id=[NmC]::Caza('Brother PRUEBA','otro',$x,8000); [void]$x.WaitForExit(15000); Ok ($id -gt 0 -and (EnPausa) -eq 2) 'dos nuestros y uno ajeno, en pausa'
function Prog($s){ $h=Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$PX\papeles.ps1`"") -WindowStyle Hidden -PassThru; $t=Get-Date; while((EnPausa) -and ((Get-Date)-$t).TotalSeconds -lt $s){ Start-Sleep 1 }; Start-Sleep 3; Stop-Process -Id $h.Id -Force }
Prog 60; Ok ((EnPausa) -eq 0) 'al prender el programa se borran'; Ok (@([NmC]::Lista('Brother PRUEBA','otro')).Count -eq 1) 'el trabajo ajeno no se toca'; Ok ((Quieto) -eq $n0) 'y no imprimio nada'
CargaQuita $script:J['PRU-10']; Factura 'PRU-11'; [void](Anda { $script:J['PRU-11'].car.b.listo } 60); $w0=(Get-Item $Sal).LastWriteTime; Restart-Service Spooler -Force; for($i=0;$i -lt 40;$i++){ if((Get-Service Spooler).Status -eq 'Running' -and (Get-Printer 'Brother PRUEBA' -EA SilentlyContinue)){ break }; Start-Sleep 1 }; Start-Sleep 12; Write-Host "  tras reiniciar Windows quedan en pausa: $(EnPausa)"; Ok (@(Impresos).Count -eq $n0 -and (Get-Item $Sal).LastWriteTime -eq $w0) 'si Windows se reinicia, lo cargado no se imprime solo'; $n0=@(Impresos).Count; Prog 60; Ok ((EnPausa) -eq 0 -and @(Impresos).Count -eq $n0) 'y al prender el programa no queda nada'
[void][NmC]::Orden('Brother PRUEBA','otro',5,$false); Write-Host '== registro'; (Reg) -split "`n"|Select-Object -Last 150|ForEach-Object{ Write-Host "  $($_.Trim())" }
Write-Host "FALLAS: $($script:mal)"; if($script:mal){exit 1}
