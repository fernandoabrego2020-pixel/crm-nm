$ErrorActionPreference='Stop'; $script:mal=0; trap { Write-Host "TRONO: $($_.Exception.Message) linea $($_.InvocationInfo.ScriptLineNumber)"; if($P){ Get-Content (Join-Path $P 'asistente.log') -Encoding UTF8 -EA SilentlyContinue }; exit 1 }
function Ok($c,$t){ if($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
function Espera([scriptblock]$_c,$_s=40){ $_t=Get-Date; while(((Get-Date)-$_t).TotalSeconds -lt $_s){ try{ if(& $_c){return $true} }catch{}; Start-Sleep -Milliseconds 400 }; return $false }
$R=$env:GITHUB_WORKSPACE; $T=$env:RUNNER_TEMP; $B=Join-Path $T 'asis'; $P=Join-Path $B 'programa'; New-Item -ItemType Directory -Force $P|Out-Null; Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force
[IO.File]::WriteAllText((Join-Path $B 'cfg.json'),'{"prueba":true,"suc":"prueba","asis_urls":{"MAXIKASH":"http://maxikash-app.com:8182/MaxiKash/","GALGO":"http://www.galgo.com:8182/mx/dealer/deals","ATRATO":"http://app.atratopago.com:8182/v3/accounts/register"}}')
. (Join-Path $P 'asistente.ps1') -SoloFunciones
Write-Host '== datos'
foreach($x in @('Número de celular','tel'),@('Correo electrónico','correo'),@('555 445 5544','tel'),@('juan@mail.com','correo'),@('Contraseña',''),@('Código por WhatsApp',''),@('Código postal','cp'),@('Teléfono de referencia',''),@('Nombre(s)','nombres'),@('Apellido materno','materno'),@('Calle y número','direccion'),@('Número exterior','numext'),@('¿Cuándo planeas comprar tu moto?','cuando'),@('¿Cuándo tendrás tu enganche?',''),@('Monto del enganche','enganche'),@('Nombre de la empresa',''),@('RFC',''),@('NIP',''),@('Ingreso mensual','ingreso'),@('Buscar cliente por nombre','')){ $k=Clave @{n=$x[0];id=''}; Ok ($k -eq $x[1]) "«$($x[0])» = '$k'" }
Ok ((Clave @{n='x';id='formularioSolicitudTelefonoAlterno'}) -eq '' -and (Clave @{n='';id='digit-1'}) -eq '') 'alterno y NIP: nada'
function Curp17($s){ $n=0; for($i=0;$i -lt 17;$i++){$n+=$PESOS.IndexOf($s[$i])*(18-$i)}; return $s+((10-$n%10)%10) }
$CU=Curp17 'PEXJ900101HMCRXN0'; Ok ((CurpBien $CU) -and -not (CurpBien ($CU.Substring(0,17)+(([int][string]$CU[17]+1)%10)))) 'CURP: revisa el digito'
$D=@{}; Guarda $D 'direccion' 'AV JUAREZ SUR 15 INT 3'; Ok ($D.calle -eq 'AV JUAREZ SUR' -and $D.numext -eq '15' -and $D.numint -eq '3') 'separa calle y numero'
Ok ((Norma 'tel' '+52 722 123 4567') -eq '7221234567' -and (Norma 'tel' '72212') -eq '' -and (Norma 'correo' 'ana@') -eq '') 'a medias no se copia'
$n=[NmA]::Todas().Count
Add-Content "$env:SystemRoot\System32\drivers\etc\hosts" "`r`n127.0.0.1 maxikash-app.com www.galgo.com app.atratopago.com"
Invoke-WebRequest 'https://unpkg.com/react@18.3.1/umd/react.production.min.js' -OutFile "$T\react.js" -UseBasicParsing; Invoke-WebRequest 'https://unpkg.com/react-dom@18.3.1/umd/react-dom.production.min.js' -OutFile "$T\react-dom.js" -UseBasicParsing
$LG=Join-Path $T 'fin.log'; $py=Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\fin-falsas.py'),$LG,$T) -WindowStyle Hidden -PassThru; Start-Sleep 2
function Ultimo($f,$k){ $r=''; foreach($l in (Get-Content $LG -Encoding UTF8 -ErrorAction SilentlyContinue)){ $a=$l.Split('|',3); if($a[0] -eq $f -and $a[1] -eq $k){$r=$a[2]} }; return $r }
function Botones($f){ return @(Get-Content $LG -Encoding UTF8 | Where-Object { $_ -like "$f|boton|*" } | ForEach-Object { $_.Split('|',3)[2] }) }
function Foto($n){ Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $b=[Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object Drawing.Bitmap $b.Width,$b.Height; $g=[Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0,0,0,0,$i.Size); New-Item -ItemType Directory -Force (Join-Path $R 'salida')|Out-Null; $i.Save((Join-Path $R "salida\$n.png")) }
$exe=if($env:NAV -eq 'edge'){"${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"}else{"$env:ProgramFiles\Google\Chrome\Application\chrome.exe"}
$pn=[IO.Path]::GetFileNameWithoutExtension($exe); Get-Process $pn -EA SilentlyContinue|Stop-Process -Force
function De($fin){ foreach($h in [NmA]::Todas()){ $x=Mira $h; if($x -and $x.fin -eq $fin){return $x} }; return $null }
function Dale($fin,$t){ $x=De $fin; [void][NmA]::Vuelve($x.h); Start-Sleep -Milliseconds 300; $b=$x.botones|Where-Object{$_.n -eq $t}|Select-Object -First 1; [void](Pica $b.e) }
function Al($h){ for($i=0;$i -lt 10;$i++){ if([NmA]::Vuelve($h)){Start-Sleep -Milliseconds 400; if([NmA]::GetForegroundWindow() -eq $h){Write-Host '  (de regreso en Maxikash)';return}}; Start-Sleep -Milliseconds 200 }; Write-Host '  (NO pude regresar a Maxikash)' }
function Escribe($fin,$k,$v){ $x=De $fin; $c=$x.campos|Where-Object{$_.k -eq $k}|Select-Object -First 1; if($c.lista){[void](Pon $x $c $v)}else{$c.e.GetCurrentPattern($VP::Pattern).SetValue($v)} }
Start-Process $exe -ArgumentList @('--no-first-run','--no-default-browser-check','--disable-popup-blocking','--start-maximized','http://maxikash-app.com:8182/MaxiKash/'); [void](Espera { De 'MAXIKASH' } 40)
$mod=Start-Process powershell.exe -ArgumentList @('-NoProfile','-Sta','-ExecutionPolicy','Bypass','-File',(Join-Path $P 'asistente.ps1')) -WindowStyle Hidden -PassThru; Start-Sleep 7
Write-Host '== consulta'
Ok ([NmA]::Todas().Count -eq 1) 'en el tablero no abre nada'
$mx=(De 'MAXIKASH').h; Al $mx; Dale 'MAXIKASH' 'Nueva solicitud'
$fuera=0;$tot=0;$t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt 14){ $tot++; if([NmA]::GetForegroundWindow() -ne $mx){$fuera++}; Start-Sleep -Milliseconds 25 }
Ok ([NmA]::Todas().Count -eq 3) "abre las otras dos ($([NmA]::Todas().Count) ventanas)"; Ok ([NmA]::GetForegroundWindow() -eq $mx) 'la que se usa sigue al frente'; Write-Host "  tiempo sin el teclado: $($fuera*25) ms aprox de $($tot*25)"; Foto 'a1-abre'; Add-Type 'using System;using System.Runtime.InteropServices;public class Mz{[DllImport("user32.dll")]public static extern bool ShowWindow(IntPtr h,int c);}'; [void][Mz]::ShowWindow($mx,3); Get-Content (Join-Path $P 'asistente.log') -Encoding UTF8
Dale 'MAXIKASH' 'Omitir'; [void](Espera { @((De 'MAXIKASH').campos).Count -gt 5 })
foreach($x in @('nombres','JUAN'),@('paterno','PEREZ'),@('materno','ROJAS'),@('curp',$CU),@('direccion','AV JUAREZ SUR 15'),@('cp','52760'),@('tel','722 123 4567'),@('correo','juan.perez@gmail.com')){ Escribe 'MAXIKASH' $x[0] $x[1] }
Ok (Espera { (Ultimo 'ATRATO' 'tel') -eq '7221234567' -and (Ultimo 'ATRATO' 'correo') -eq 'juan.perez@gmail.com' }) 'Atrato: celular y correo solos'
Start-Sleep 5; Ok ((Ultimo 'ATRATO' 'clave') -eq '' -and -not (Botones 'ATRATO').Count) 'Atrato: no toca la contrasena ni crea la cuenta'; Ok (-not (Botones 'GALGO').Count) 'Galgo: espera a que inicien sesion'
Dale 'GALGO' 'Entrar'; Start-Sleep 1; Al $mx
$t=Get-Date; Ok (Espera { (Ultimo 'GALGO' 'pagina') -eq 'glab' } 90) ("Galgo: al entrar sigue solo hasta el trabajo ({0:N0} s)" -f ((Get-Date)-$t).TotalSeconds); Foto 'a2-galgo'
Ok ((Ultimo 'GALGO' 'curp') -eq $CU -and (Ultimo 'GALGO' 'tel') -eq '7221234567' -and (Ultimo 'GALGO' 'cuando') -eq 'Entre una semana y un mes' -and (Ultimo 'GALGO' 'uso') -eq 'Para generar ingresos' -and (Ultimo 'GALGO' 'precio') -eq '36400' -and (Ultimo 'GALGO' 'enganche') -eq '4000') 'Galgo: datos copiados y los de siempre'
Start-Sleep 8; Ok ((Ultimo 'GALGO' 'pagina') -eq 'glab' -and (Ultimo 'GALGO' 'ingreso') -eq '' -and (Ultimo 'GALGO' 'ocupacion') -eq '') 'Galgo: trabajo e ingreso NO los inventa, espera'
[void][NmA]::Vuelve((De 'GALGO').h); Start-Sleep 1; Escribe 'GALGO' 'ocupacion' 'Negocio propio'; Escribe 'GALGO' 'ingreso' '9500'; Start-Sleep 6; Al $mx
Ok (Espera { (Ultimo 'GALGO' 'pagina') -eq 'gmapa' } 60) 'Galgo: llega hasta el mapa'; Ok ((Ultimo 'GALGO' 'calle') -eq 'AV JUAREZ SUR' -and (Ultimo 'GALGO' 'numext') -eq '15' -and (Ultimo 'GALGO' 'cp') -eq '52760') 'Galgo: domicilio'
Start-Sleep 10; Ok ((Ultimo 'GALGO' 'pagina') -eq 'gmapa') 'Galgo: NO manda el codigo al cliente'
Escribe 'MAXIKASH' 'tel' '7229998877'; Ok (Espera { (Ultimo 'ATRATO' 'tel') -eq '7229998877' }) 'si corrigen el celular, se corrige en las otras'
Dale 'ATRATO' 'Crear mi cuenta'; Start-Sleep 1; Al $mx
Write-Host "  frente es maxi: $([NmA]::GetForegroundWindow() -eq $mx)"; Ok (Espera { (Ultimo 'ATRATO' 'pagina') -eq 'adom' } 90) 'Atrato: compra, manualmente y CURP solos'; Start-Sleep 8; Ok ((Ultimo 'ATRATO' 'calle') -eq 'AV JUAREZ SUR' -and (Ultimo 'ATRATO' 'pagina') -eq 'adom') 'Atrato: llena domicilio y ahi espera'
Ok (-not ((Botones 'MAXIKASH') + (Botones 'MAXI') -match 'Siguiente')) 'Maxikash: no pica Siguiente'; Ok ((Ultimo 'MAXI' 'alt') -eq '') 'telefono alterno vacio'
$fg=[NmA]::GetForegroundWindow(); if($fg -ne $mx){Write-Host "  al frente: $($AE::FromHandle($fg).Current.Name) mias=$([NmA]::Pid($fg))"}; Ok ($fg -eq $mx) 'nunca se quedo con la pantalla'
$lg=[IO.File]::ReadAllText((Join-Path $P 'asistente.log')); Ok ($lg -notmatch '7221234567|7229998877|JUAREZ|PEREZ|9500|52760' -and $lg -notmatch $CU) 'el registro no guarda datos del cliente'
Foto 'a3-fin'; $lg; Stop-Process -Id $mod.Id -Force; Get-Process $pn -EA SilentlyContinue|Stop-Process -Force; Stop-Process -Id $py.Id -Force
Write-Host '== paginas de verdad (solo mirar)'
try{ $hs="$env:SystemRoot\System32\drivers\etc\hosts"; [IO.File]::WriteAllText($hs,([IO.File]::ReadAllText($hs) -replace '(?m)^127\.0\.0\.1 maxikash.*$','')); ipconfig /flushdns|Out-Null
 foreach($u in 'https://app.atratopago.com/v3/accounts/register?com=2023&suc=4246&advisorId=9697&origin=link','https://www.galgo.com/mx/dealer/login','https://maxikash-app.com/MaxiKash/'){ Start-Process $exe -ArgumentList @('--no-first-run','--no-default-browser-check',"--user-data-dir=$T\real",'--new-window',$u); $x=$null; $t9=Get-Date; while(((Get-Date)-$t9).TotalSeconds -lt 45){ Start-Sleep 3; foreach($h in [NmA]::Todas()){ $y=$null; try{$y=Mira $h}catch{"  real   $($_.Exception.Message)"}; if($y -and $y.fin -eq (Que $u)){$x=$y} }; if($x -and $x.campos.Count){break} }
  if(-not $x){"  real $u : no abrio"; Foto ('r-'+([Uri]$u).Host.Split('.')[-2]); foreach($h in [NmA]::Todas()){ $d=$AE::FromHandle($h).FindFirst($DE,(Con $CT::Document)); "  real   ventana $($AE::FromHandle($h).Current.Name) doc=$(if($d){$d.GetCurrentPattern($VP::Pattern).Current.Value}) texto=$(if($d){($d.FindAll($DE,(Con $CT::Text))|Select-Object -First 8|ForEach-Object{$_.Current.Name}) -join ' / '})" }; continue}; "  real $($x.fin) ruta=$($x.ruta) paso=$($x.paso.id) espera=$($x.paso.espera)"; foreach($c in $x.campos){"  real    campo n='$($c.n)' id='$($c.id)' clave='$($c.k)' lista=$($c.lista) pw=$($c.pw)"}; foreach($b in $x.botones){"  real    boton '$($b.n)'"}; "  real    texto: "+(($x.textos -replace '\s+',' ')+(' '*300)).Substring(0,300) } }catch{"  real: $($_.Exception.Message)"}
Get-Process $pn -EA SilentlyContinue|Stop-Process -Force
Write-Host "FALLAS: $($script:mal)"; if($script:mal){exit 1}
