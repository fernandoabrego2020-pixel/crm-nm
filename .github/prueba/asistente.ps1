$ErrorActionPreference='Stop'; $script:mal=0; trap { Write-Host "TRONO: $($_.Exception.Message) linea $($_.InvocationInfo.ScriptLineNumber)"; if($P){ Get-Content (Join-Path $P 'asistente.log') -Encoding UTF8 -EA SilentlyContinue }; exit 1 }
function Ok($c,$t){ if($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
function Espera([scriptblock]$_c,$_s=40){ $_t=Get-Date; while(((Get-Date)-$_t).TotalSeconds -lt $_s){ try{ if(& $_c){return $true} }catch{}; Start-Sleep -Milliseconds 400 }; return $false }
$R=$env:GITHUB_WORKSPACE; $T=$env:RUNNER_TEMP; $B=Join-Path $T 'asis'; $P=Join-Path $B 'programa'; New-Item -ItemType Directory -Force $P|Out-Null; Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force
[IO.File]::WriteAllText((Join-Path $B 'cfg.json'),'{"prueba":true,"suc":"atlacomulco","asis_urls":{"MAXIKASH":"http://maxikash-app.com:8182/MaxiKash/","GALGO":"http://www.galgo.com:8182/mx/dealer/deals","ATRATO":"http://app.atratopago.com:8182/v3/accounts/register"}}')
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
function Ven { foreach($h in [NmA]::Todas()){ if([NmA]::T($h) -notmatch '^New tab'){ return $h } }; foreach($h in [NmA]::Todas()){ return $h } }
function De($fin){ $x=Mira (Ven); if($x -and $x.fin -eq $fin){return $x}; return $null }
function Dale($t){ $x=Mira (Ven); $b=$x.botones|Where-Object{$_.n -eq $t}|Select-Object -First 1; [void](Pica $b.e) }
function Ir($re){ foreach($e in (Pestanas (Ven))){ if([string]$e.Current.Name -match $re){ $e.GetCurrentPattern($SI::Pattern).Select(); Start-Sleep -Milliseconds 500; return $true } }; Write-Host "  no hay pestana $re"; return $false }
function Escribe($k,$v){ $x=Mira (Ven); $c=$x.campos|Where-Object{$_.k -eq $k}|Select-Object -First 1; if($c.lista){[void](Pon $x $c $v)}else{$c.e.GetCurrentPattern($VP::Pattern).SetValue($v)} }
function NP { return @(Pestanas (Ven)|Where-Object{$_.Current.Name -match 'seller|galgo|atrato|maxi|127'}).Count }
Start-Process $exe -ArgumentList @('--no-first-run','--no-default-browser-check','--start-maximized','http://maxikash-app.com:8182/MaxiKash/'); [void](Espera { De 'MAXIKASH' } 40)
Write-Host "  pestanas: $((Pestanas (Ven)|ForEach-Object{$_.Current.Name}) -join ' | ')"
Remove-Item (Join-Path $P 'asistente-abri.json') -Force -EA SilentlyContinue; $mod=Start-Process powershell.exe -ArgumentList @('-NoProfile','-Sta','-ExecutionPolicy','Bypass','-File',(Join-Path $P 'asistente.ps1')) -WindowStyle Hidden -PassThru; Start-Sleep 7
$al=Join-Path $P 'asistente.log'
Write-Host '== consulta'
$v0=[long](Ven); Ok (Espera { (NP) -eq 3 } 30) 'con solo entrar a Maxikash abre las otras dos'; Start-Sleep 2; Ok ([bool](De 'MAXIKASH')) 'y sigue viendo Maxikash'; Ok ([IO.File]::ReadAllText($al) -match 'tapado\): True') 'sin que se vea el brinco (tapado)'; Foto 'a0-llega'
foreach($e in (Pestanas (Ven))){ if([string]$e.Current.Name -match 'atrato'){ $b=$e.FindFirst($DE,(Con $CT::Button)); if($b){[void](Pica $b)} } }; Start-Sleep 8; Ok ((NP) -eq 2) 'si cierran una, no la vuelve a abrir por gusto'
Dale 'Nueva solicitud'; [void](Espera { [IO.File]::ReadAllText($al) -match '(?s)empieza una consulta.*regrese' } 30); Start-Sleep 1
Ok (@([NmA]::Todas()).Count -eq 1 -and [long](Ven) -eq $v0) 'no abre otra ventana del navegador'; Ok ((NP) -eq 3) "abre las otras dos en pestanas ($((Pestanas (Ven)|ForEach-Object{$_.Current.Name}) -join ' | '))"; Ok ([bool](De 'MAXIKASH')) 'y regresa a la que estaban usando'; Foto 'a1-abre'; Get-Content $al -Encoding UTF8
Dale 'Omitir'; [void](Espera { @((De 'MAXIKASH').campos).Count -gt 5 })
foreach($x in @('nombres','JUAN'),@('paterno','PEREZ'),@('materno','ROJAS'),@('curp',$CU),@('direccion','AV JUAREZ SUR 15'),@('cp','52760'),@('tel','722 123 4567'),@('correo','juan.perez@gmail.com')){ Escribe $x[0] $x[1] }
Start-Sleep 5; Ok ((NP) -eq 3) 'no sigue abriendo pestanas'; Ok ([bool](De 'MAXIKASH')) 'ni cambia de pestana mientras escriben'
$t=Get-Date; [void](Ir 'atrato'); Ok (Espera { (Ultimo 'ATRATO' 'tel') -eq '7221234567' -and (Ultimo 'ATRATO' 'correo') -eq 'juan.perez@gmail.com' } 20) ("Atrato: al entrar a su pestana se llena sola ({0:N1} s)" -f ((Get-Date)-$t).TotalSeconds); Foto 'a2-atrato'
Start-Sleep 4; Ok ((Ultimo 'ATRATO' 'clave') -eq '' -and -not (Botones 'ATRATO').Count) 'Atrato: no toca la contrasena ni crea la cuenta'
[void](Ir 'galgo|seller'); Start-Sleep 3; Ok (-not (Botones 'GALGO').Count) 'Galgo: espera a que inicien sesion'; Dale 'Entrar'
$t=Get-Date; Ok (Espera { (Ultimo 'GALGO' 'pagina') -eq 'glab' } 90) ("Galgo: al entrar sigue solo hasta el trabajo ({0:N0} s)" -f ((Get-Date)-$t).TotalSeconds); Foto 'a3-galgo'
Ok ((Ultimo 'GALGO' 'curp') -eq $CU -and (Ultimo 'GALGO' 'tel') -eq '7221234567' -and (Ultimo 'GALGO' 'cuando') -eq 'Entre una semana y un mes' -and (Ultimo 'GALGO' 'uso') -eq 'Para generar ingresos' -and (Ultimo 'GALGO' 'precio') -eq '36400' -and (Ultimo 'GALGO' 'enganche') -eq '4000') 'Galgo: datos copiados y los de siempre'
Start-Sleep 6; Ok ((Ultimo 'GALGO' 'pagina') -eq 'glab' -and (Ultimo 'GALGO' 'ingreso') -eq '' -and (Ultimo 'GALGO' 'ocupacion') -eq '') 'Galgo: trabajo e ingreso NO los inventa, espera'
Escribe 'ocupacion' 'Negocio propio'; Escribe 'ingreso' '9500'
Ok (Espera { (Ultimo 'GALGO' 'pagina') -eq 'gmapa' } 60) 'Galgo: llega hasta el mapa'; Ok ((Ultimo 'GALGO' 'calle') -eq 'AV JUAREZ SUR' -and (Ultimo 'GALGO' 'numext') -eq '15' -and (Ultimo 'GALGO' 'cp') -eq '52760') 'Galgo: domicilio'
Start-Sleep 8; Ok ((Ultimo 'GALGO' 'pagina') -eq 'gmapa') 'Galgo: NO manda el codigo al cliente'
[void](Ir 'maxikash'); Start-Sleep 1; Escribe 'tel' '7229998877'; Start-Sleep 3; [void](Ir 'atrato'); Ok (Espera { (Ultimo 'ATRATO' 'tel') -eq '7229998877' } 20) 'si corrigen el celular, se corrige en las otras'
Dale 'Crear mi cuenta'; Ok (Espera { (Ultimo 'ATRATO' 'pagina') -eq 'adom' } 90) 'Atrato: compra, manualmente y CURP solos'; Ok ((Ultimo 'ATRATO' 'sucursal') -eq 'Novamotos Atlacomulco') "Atrato: elige la agencia de esta compu ($(Ultimo 'ATRATO' 'sucursal'))"; Start-Sleep 6; Ok ((Ultimo 'ATRATO' 'calle') -eq 'AV JUAREZ SUR' -and (Ultimo 'ATRATO' 'pagina') -eq 'adom') 'Atrato: llena domicilio y ahi espera'
Ok (-not ((Botones 'MAXIKASH') + (Botones 'MAXI') -match 'Siguiente')) 'Maxikash: no pica Siguiente'; Ok ((Ultimo 'MAXI' 'alt') -eq '') 'telefono alterno vacio'
$ms=(Measure-Command { [void](Mira (Ven)) }).TotalMilliseconds; Write-Host ("  leer la pagina tarda {0:N0} ms" -f $ms); Ok (@([NmA]::Todas()).Count -eq 1) 'todo en una sola ventana'
Start-Process $exe -ArgumentList @('http://127.0.0.1:8182/otra'); Start-Sleep 3; $n9=NP; Start-Sleep 5; Ok ((NP) -eq $n9) 'otra pagina: no hace nada'
[void](Ir 'maxikash'); $x=Mira (Ven); $n8=NP
# otro cliente: vuelve al tablero y empieza de nuevo; no debe mezclar datos ni llenarse de pestanas
$x.doc.SetFocus(); Add-Type -AssemblyName System.Windows.Forms; [Windows.Forms.SendKeys]::SendWait('{F5}'); [void](Espera { (Mira (Ven)).paso.id -eq 'tablero' } 20); Start-Sleep 3; Dale 'Nueva solicitud'; Start-Sleep 9; Dale 'Omitir'; [void](Espera { @((De 'MAXIKASH').campos).Count -gt 5 }); Start-Sleep 4
Ok ((Ultimo 'MAXI' 'curp') -eq $CU -and -not @((Mira (Ven)).campos|Where-Object{$_.k -eq 'curp' -and $_.v}).Count) 'otro cliente: empieza vacio, sin datos del anterior'; Write-Host "  pestanas con el segundo cliente: $(NP) (antes $n8)"; Foto 'a5-otro'
$rg=[IO.File]::ReadAllText($al); Ok ($rg -notmatch '7221234567|7229998877|JUAREZ|PEREZ|9500|52760' -and $rg -notmatch $CU) 'el registro no guarda datos del cliente'
Foto 'a4-fin'; $rg; Ok (Test-Path (Join-Path $P 'asistente-activo.txt')) 'avisa que esta ayudando'; $uf=@(Get-Content (Join-Path $P "uso-$((Get-Date).ToString('yyyy-MM-dd')).txt") -EA SilentlyContinue); Ok ($uf.Count -eq 1 -and $uf[0] -match '^\d\d:\d\d\|fin$') "uso: una vez por cliente ($($uf -join ' '))"; [IO.File]::WriteAllText((Join-Path $P 'asistente-apagado.txt'),'x'); Ok (Espera { $mod.HasExited } 8) 'al apagarlo se detiene'; if(-not $mod.HasExited){Stop-Process -Id $mod.Id -Force}; Get-Process $pn -EA SilentlyContinue|Stop-Process -Force
Write-Host '== empiezan en Galgo'; Remove-Item (Join-Path $P 'asistente-apagado.txt') -Force; Start-Sleep 2; [IO.File]::WriteAllText($al,''); foreach($d9 in 'Microsoft\Edge','Google\Chrome'){ Remove-Item "$env:LOCALAPPDATA\$d9\User Data\Default\Sessions" -Recurse -Force -EA SilentlyContinue }
Start-Process $exe -ArgumentList @('--no-first-run','--no-default-browser-check','--start-maximized','http://www.galgo.com:8182/mx/dealer/deals'); [void](Espera { @((De 'GALGO').botones|Where-Object{$_.n -eq 'Entrar'}).Count } 15); if(-not (De 'GALGO')){ Start-Process $exe -ArgumentList @('http://www.galgo.com:8182/mx/dealer/deals'); [void](Espera { @((De 'GALGO').botones|Where-Object{$_.n -eq 'Entrar'}).Count } 60); } if(-not (De 'GALGO')){ Foto 'a6-raro'; foreach($h in [NmA]::Todas()){ Write-Host "  ventana $([NmA]::T($h)): $((Pestanas $h|ForEach-Object{$_.Current.Name}) -join ' | ')" } }; Dale 'Entrar'; [void](Espera { (Mira (Ven)).paso.id -eq 'tablero' } 20)
Remove-Item (Join-Path $P 'asistente-abri.json') -Force -EA SilentlyContinue; $mod=Start-Process powershell.exe -ArgumentList @('-NoProfile','-Sta','-ExecutionPolicy','Bypass','-File',(Join-Path $P 'asistente.ps1')) -WindowStyle Hidden -PassThru; Start-Sleep 7
Ok (Espera { (NP) -eq 3 } 30) 'con solo entrar a Galgo abre Maxikash y Atrato'; Start-Sleep 2; Ok ([bool](De 'GALGO')) 'y sigue viendo Galgo'; Dale 'Crear negocio'; Ok (Espera { [IO.File]::ReadAllText($al) -match 'ya estaban abiertas' } 30) 'al picar Crear negocio usa las que ya estan'; Start-Sleep 1
Ok ((NP) -eq 3) "quedan las tres ($((Pestanas (Ven)|ForEach-Object{$_.Current.Name}) -join ' | '))"; Ok ([bool](De 'GALGO')) 'y regresa a Galgo'; Foto 'a6-galgo'
$g0=(Botones 'GALGO').Count; Start-Sleep 5; Ok ((Botones 'GALGO').Count -eq $g0) 'en Galgo no pica nada por la persona'
Dale 'Negocio estándar'; [void](Espera { (Mira (Ven)).paso.id -eq 'empezar' } 15); Dale 'Empezar solicitud'; [void](Espera { (Mira (Ven)).paso.id -eq 'curp' } 20); Start-Sleep 3; Escribe 'curp' $CU; Start-Sleep 3; Ok ((NP) -le 4) 'no abre mas pestanas'
Dale 'Continuar'; [void](Espera { @((De 'GALGO').campos).Count -ge 2 } 15); Start-Sleep 2; Escribe 'tel' '7225556677'; Escribe 'correo' 'ana.lopez@gmail.com'; Start-Sleep 4
[void](Ir 'atrato'); Ok (Espera { (Ultimo 'ATRATO' 'tel') -eq '7225556677' -and (Ultimo 'ATRATO' 'correo') -eq 'ana.lopez@gmail.com' } 20) 'lo de Galgo pasa a Atrato'
[void](Ir 'maxi'); Start-Sleep 5; Foto 'a7-maxi'; [IO.File]::ReadAllText($al); if(-not $mod.HasExited){Stop-Process -Id $mod.Id -Force}
Get-Process $pn -EA SilentlyContinue|Stop-Process -Force; Stop-Process -Id $py.Id -Force
Write-Host '== paginas de verdad (solo mirar)'
try{ $hs="$env:SystemRoot\System32\drivers\etc\hosts"; [IO.File]::WriteAllText($hs,([IO.File]::ReadAllText($hs) -replace '(?m)^127\.0\.0\.1 maxikash.*$','')); ipconfig /flushdns|Out-Null
 foreach($u in 'https://app.atratopago.com/v3/accounts/register','https://www.galgo.com/mx/dealer/login','https://maxikash-app.com/MaxiKash/'){ Start-Process $exe -ArgumentList @('--no-first-run','--no-default-browser-check',"--user-data-dir=$T\real",'--new-window',$u); $x=$null; $t9=Get-Date; while(((Get-Date)-$t9).TotalSeconds -lt 45){ Start-Sleep 3; foreach($h in [NmA]::Todas()){ $y=$null; try{$y=Mira $h}catch{"  real   $($_.Exception.Message)"}; if($y -and $y.fin -eq (Que $u)){$x=$y} }; if($x -and $x.campos.Count){break} }
  if(-not $x){"  real $u : no abrio"; Foto ('r-'+([Uri]$u).Host.Split('.')[-2]); foreach($h in [NmA]::Todas()){ $d=$AE::FromHandle($h).FindFirst($DE,(Con $CT::Document)); "  real   ventana $($AE::FromHandle($h).Current.Name) doc=$(if($d){$d.GetCurrentPattern($VP::Pattern).Current.Value}) texto=$(if($d){($d.FindAll($DE,(Con $CT::Text))|Select-Object -First 8|ForEach-Object{$_.Current.Name}) -join ' / '})" }; continue}; "  real $($x.fin) ruta=$($x.ruta) paso=$($x.paso.id) espera=$($x.paso.espera)"; foreach($c in $x.campos){"  real    campo n='$($c.n)' id='$($c.id)' clave='$($c.k)' lista=$($c.lista) pw=$($c.pw)"}; foreach($b in $x.botones){"  real    boton '$($b.n)'"}; "  real    texto: "+(($x.textos -replace '\s+',' ')+(' '*300)).Substring(0,300) } }catch{"  real: $($_.Exception.Message)"}
Get-Process $pn -EA SilentlyContinue|Stop-Process -Force
Write-Host "FALLAS: $($script:mal)"; if($script:mal){exit 1}
