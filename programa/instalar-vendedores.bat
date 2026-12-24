@echo off
title Novamotos - Instalador
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f='%~f0'; iex ((Get-Content -Raw -LiteralPath $f) -split ('#'+'PS'+'#'))[1]"
echo.
if "%NM_SINPAUSA%"=="" pause
exit /b
#PS#
# Novamotos: instalador unico. Deja en esta compu el programa base (agente) y sus modulos: ventanas de venta, impresora, SICAR y la extension de financieras.
# Despues todo se actualiza solo desde la pagina del CRM. No pide ni guarda contrasenas.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$U = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'
if ($env:NM_URL) { $U = $env:NM_URL }
$Pag = 'https://fernandoabrego2020-pixel.github.io/crm-nm/'; if ($env:NM_PAGINA) { $Pag = $env:NM_PAGINA }
$Utf8 = New-Object Text.UTF8Encoding $false
$Rol = 'vendedor'   # lo cambia armar.py: hay un archivo para gerentes y otro para vendedores
$Ven = ($Rol -eq 'vendedor')
# siempre corre la version mas nueva, aunque el archivo que tengan guardado sea viejo
if (-not $env:NM_YA) {
  $env:NM_YA = '1'; $nue = ''
  try { $wn = New-Object Net.WebClient; $wn.Encoding = $Utf8; $nue = ($wn.DownloadString($Pag + 'programa/instalar-' + $(if ($Ven) { 'vendedores' } else { 'gerentes' }) + '.bat?t=' + (Get-Date).Ticks) -split ('#' + 'PS' + '#'))[1] } catch {}
  if ($nue.Length -gt 5000 -and $nue -match 'Dejandolo prendido') { Invoke-Expression $nue; return }
}
$Inicio = ''; $Parado = $false
trap {   # si algo falla a medias, se vuelve a prender lo que ya tenia la compu: no se queda sin imprimir
  Write-Host ''; Write-Host "NO SE TERMINO: $($_.Exception.Message)" -ForegroundColor Red
  if ($Parado -and $Inicio -and (Test-Path $Inicio)) { Start-Process wscript.exe -ArgumentList ('"' + $Inicio + '"'); Write-Host 'La compu sigue trabajando como antes. Mandale foto de esto a Fer.' -ForegroundColor Yellow }
  exit 1
}
function Puede($f) { try { $z = [IO.File]::Open($f, 'Open', 'ReadWrite', 'ReadWrite'); $z.Close(); return $true } catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; return -not ($e -is [UnauthorizedAccessException]) } }
function Trabados($dir) { return @(Get-ChildItem -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer -and -not (Puede $_.FullName) }) }
function Libera($dir) {   # archivos que quedaron de solo lectura o de otro usuario (24-dic, Santiago: Acceso denegado en agente.ps1)
  foreach ($a in (Trabados $dir)) { try { $a.Attributes = 'Normal' } catch {} }
  $m = Trabados $dir; if (-not $m.Count) { return }
  Write-Host "Hay $($m.Count) archivos viejos bloqueados. Si Windows pregunta, pica SI." -ForegroundColor Yellow
  $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
  $c = "`$d = '$dir'; & takeown.exe /f `$d /r /d S 2>&1 | Out-Null; & takeown.exe /f `$d /r /d Y 2>&1 | Out-Null; & icacls.exe `$d /inheritance:e /grant '*${sid}:(OI)(CI)F' /C /Q | Out-Null; & icacls.exe (`$d + '\*') /reset /T /C /Q | Out-Null; & attrib.exe -R -H (`$d + '\*') /S /D; & icacls.exe `$d /setowner '*$sid' /T /C /Q | Out-Null"
  try { Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($c))) } catch { Write-Host 'No se dio permiso.' -ForegroundColor Yellow }
  $m = Trabados $dir; foreach ($a in $m) { try { Remove-Item -LiteralPath $a.FullName -Force } catch {} }
  $m = Trabados $dir; if ($m.Count) { throw "Windows no deja cambiar $($m[0].Name). Abre otra vez este archivo y pica SI cuando pregunte." }
}
$Escritorio = [Environment]::GetFolderPath('Desktop'); $Arr = [Environment]::GetFolderPath('Startup')
function Paso($t) { Write-Host ''; Write-Host ">> $t" -ForegroundColor Cyan }
function Apaga($dir) {
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match ([regex]::Escape($dir) + '\\.*(agente|ventanas|financieras|compra|asistente|compu)\.ps1') } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 1
}
function Api($o) {
  $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5))
  $q = [Net.WebRequest]::Create($U); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 120000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close()
  $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = 120000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close(); return ($t | ConvertFrom-Json)
}
$wc = New-Object Net.WebClient
Paso 'Bajando el programa'
$vb = $wc.DownloadData($Pag + 'programa/version.json?t=' + (Get-Date).Ticks); $V = $Utf8.GetString($vb).TrimStart([char]0xFEFF) | ConvertFrom-Json
$Dat = $Utf8.GetString($wc.DownloadData($Pag + 'programa/datos.json?t=' + (Get-Date).Ticks)).TrimStart([char]0xFEFF) | ConvertFrom-Json

$S = @('prueba', 'lerma', 'santiago', 'atlacomulco', 'tenancingo', 'valle', 'aodes', 'almoloya')
$N = @('PRUEBA (compu sin SICAR)', 'Lerma', 'Santiago', 'Atlacomulco', 'Tenancingo', 'Valle de Bravo', 'Aodes', 'Almoloya')
Write-Host ''; Write-Host $(if ($Ven) { '   PAQUETE PARA VENDEDORES' } else { '   PAQUETE PARA GERENTES' }) -ForegroundColor Cyan; Write-Host ''; for ($i = 0; $i -lt $S.Count; $i++) { Write-Host "   $i) $($N[$i])" }; Write-Host $(if ($Ven) { '   9) Quitar el programa de esta compu' } else { '   9) Quitar la prueba de esta compu' }); Write-Host ''
$k = $env:NM_OPCION; while ($k -notmatch '^[0-79]$') { $k = Read-Host 'Escribe el numero y pica Enter' }
# la prueba va en su propia carpeta: nunca toca el programa de una agencia
$DP = Join-Path $env:LOCALAPPDATA 'NovamotosPrueba'; $DA = Join-Path $env:LOCALAPPDATA 'NovamotosImprimir'; $DV = Join-Path $env:LOCALAPPDATA 'NovamotosVendedor'; $IV = Join-Path $Arr 'Novamotos Vendedor.vbs'
if ($Ven -and $k -match '^[1-7]$') { $g0 = $null; try { $g0 = Get-Content -Raw (Join-Path $DA 'cfg.json') -ErrorAction Stop | ConvertFrom-Json } catch {}; if ($g0.tok) { Write-Host 'Esta compu ya tiene el paquete de gerentes. No se cambio nada.' -ForegroundColor Yellow; return } }
function QuitaV { if (Test-Path (Join-Path $DV 'anclado.txt')) { try { Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $DV 'programa\equipo.ps1') + '" -Admin -Quitar -Rol vendedor -Sid ' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) } catch {}; Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'Novamotos') -Recurse -Force -ErrorAction SilentlyContinue }; Apaga $DV; Remove-Item $IV, $DV -Recurse -Force -ErrorAction SilentlyContinue }
if ($Ven -and $k -eq '9') { QuitaV }
if ($k -eq '9' -or $k -eq '0' -or $Ven) {
  Apaga $DP
  $v0 = $null; try { $v0 = Get-Content -Raw (Join-Path $DA 'cfg.json') -ErrorAction Stop | ConvertFrom-Json } catch {}
  if ($v0 -and $v0.prueba) { Apaga $DA; Remove-Item (Join-Path $Arr 'Novamotos Imprimir.vbs'), $DA -Recurse -Force -ErrorAction SilentlyContinue }   # prueba 1.0.0, que iba en la otra carpeta
}
if ($k -eq '9') {
  Remove-Item (Join-Path $Arr 'Novamotos Prueba.vbs'), (Join-Path $Escritorio 'Probar venta.lnk'), (Join-Path $Escritorio 'Probar compra.lnk'), (Join-Path $Escritorio 'CRM Novamotos.lnk'), $DP -Recurse -Force -ErrorAction SilentlyContinue
  Write-Host 'Listo: ya no queda nada de la prueba.' -ForegroundColor Green; return
}
$D = $DA; $Inicio = Join-Path $Arr 'Novamotos Imprimir.vbs'
if ($Ven) { $D = $DV; $Inicio = $IV; Remove-Item (Join-Path $Arr 'Novamotos Prueba.vbs'), $DP -Recurse -Force -ErrorAction SilentlyContinue }   # no quedan dos programas en la misma compu
if ($k -eq '0') { $D = $DP; $Inicio = Join-Path $Arr 'Novamotos Prueba.vbs' }
$Prog = Join-Path $D 'programa'; $cfgF = Join-Path $D 'cfg.json'; New-Item -ItemType Directory -Force -Path $Prog | Out-Null
$suc = $S[[int]$k]; $c0 = $null; if (Test-Path $cfgF) { try { $c0 = Get-Content -Raw $cfgF | ConvertFrom-Json } catch {} }
if ($suc -eq 'prueba') {
  $cfg = [ordered]@{ prueba = $true; suc = 'lerma'; rol = $Rol }
} else {
  if (-not $Dat.agencias_listas) { Write-Host 'Las agencias se abren cuando Fer termine la prueba. Por ahora elige 0.' -ForegroundColor Yellow; return }
  $cfg = $null; $campo = $(if ($Ven) { 'tokp' } else { 'tok' })
  if ($c0 -and $c0.$campo -and $c0.suc -eq $suc) { try { $r0 = Api $(if ($Ven) { @{ op = 'pnd_ver'; impr = $c0.tokp } } else { @{ op = 'imp_hecho'; impr = $c0.tok; j = 'x' } }); if ($r0.ok) { $cfg = [ordered]@{}; $c0.PSObject.Properties | ForEach-Object { $cfg[$_.Name] = $_.Value }; Write-Host 'Esta compu ya estaba aprobada.' -ForegroundColor Green } } catch {} }
  if (-not $cfg) {
    $p0 = Api $(if ($Ven) { @{ op = 'pnd_pide'; suc = $suc; rol = 'v'; pc = $env:COMPUTERNAME } } else { @{ op = 'imp_pide'; suc = $suc; pc = $env:COMPUTERNAME } }); if (-not $p0.ok) { Write-Host 'No se pudo conectar con el CRM. Vuelve a abrir este archivo.' -ForegroundColor Red; return }
    Write-Host 'Avisale a Fer para que lo apruebe (CRM: Mas, Impresoras). No cierres esta ventana.' -ForegroundColor Yellow
    for ($t = 0; $t -lt 720 -and -not $cfg; $t++) { Start-Sleep -Seconds 5; try { $a = Api @{ op = $(if ($Ven) { 'pnd_aprobado' } else { 'imp_aprobado' }); suc = $suc; id = $p0.id }; if ($a.tok) { $cfg = [ordered]@{ $campo = $a.tok; suc = $a.suc } } elseif ($a.err) { break } } catch {} }
    if (-not $cfg) { Write-Host 'No se aprobo. Vuelve a abrir este archivo.' -ForegroundColor Red; return }
  }
  $cfg['rol'] = $Rol; if ($env:NM_URL) { $cfg['url'] = $env:NM_URL }
  if (-not $Ven) {
  QuitaV
  $Parado = $true; Apaga $D; Libera $D
  Paso 'Programa para imprimir PDF'
  $exe = Join-Path $D 'SumatraPDF.exe'
  if (-not (Test-Path $exe)) {
    $zip = Join-Path $D 'sumatra.zip'; $tmp = Join-Path $D 'sumatra'
    foreach ($x in @('https://www.sumatrapdfreader.org/dl/rel/3.6.1/SumatraPDF-3.6.1-64.zip', 'https://www.sumatrapdfreader.org/dl/rel/3.5.2/SumatraPDF-3.5.2-64.zip')) { try { Invoke-WebRequest -Uri $x -OutFile $zip -UseBasicParsing; break } catch { Write-Host "No se pudo bajar de $x" } }
    if (Test-Path $zip) { Expand-Archive -Path $zip -DestinationPath $tmp -Force; $e = Get-ChildItem $tmp -Filter *.exe -Recurse | Select-Object -First 1; if ($e) { Copy-Item $e.FullName $exe -Force }; Remove-Item $zip, $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  }
  if (-not (Test-Path $exe)) { throw 'No se pudo instalar SumatraPDF. Avisale a Fer.' }
  try { $wc.DownloadFile($Pag + 'sicar-subir.ps1', (Join-Path $D 'sicar-subir.ps1')) } catch { Write-Host 'Sin parte de SICAR por ahora' }
  }
}
if ($env:NM_PAGINA) { $cfg['pagina'] = $env:NM_PAGINA }
$Parado = $true; Apaga $D; Libera $D
$h = [Security.Cryptography.SHA256]::Create()
foreach ($a in $V.archivos.PSObject.Properties) {
  if ($Ven -and $a.Name -match '^compra\.ps1$|^extension/') { continue }
  $x = $wc.DownloadData($Pag + 'programa/' + $a.Name + '?v=' + $V.version + '&t=' + (Get-Date).Ticks)
  if ((([BitConverter]::ToString($h.ComputeHash($x))) -replace '-', '').ToLower() -ne [string]$a.Value) { throw "No bajo completo $($a.Name). Vuelve a abrir este archivo." }
  $f = Join-Path $Prog ($a.Name -replace '/', '\'); New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null; [IO.File]::WriteAllBytes($f, $x)
}
[IO.File]::WriteAllBytes((Join-Path $Prog 'version.json'), $vb)
Remove-Item (Join-Path $D 'version-mala.txt') -Force -ErrorAction SilentlyContinue
[IO.File]::WriteAllText($cfgF, ($cfg | ConvertTo-Json), $Utf8)
Copy-Item (Join-Path $Prog 'agente.ps1') (Join-Path $D 'agente.ps1') -Force

Paso 'Dejandolo prendido (y al encender la compu)'
$vbs = 'CreateObject("WScript.Shell").Run "powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""' + (Join-Path $D 'agente.ps1') + '""", 0, False'
[IO.File]::WriteAllText($Inicio, $vbs, [Text.Encoding]::Default)
$lv = Join-Path $Prog 'ventanas.log'
if ($suc -eq 'prueba') { Remove-Item (Join-Path $Prog 'ventas'), $lv, (Join-Path $Prog 'probar.txt'), (Join-Path $Prog 'pend-visto.txt') -Recurse -Force -ErrorAction SilentlyContinue }
if ($suc -ne 'prueba' -and (-not $env:NM_SINPAUSA -or $env:NM_EQUIPO)) {   # cuando se instala solo a distancia no se pregunta nada
  Paso 'WhatsApp y accesos (tarda un par de minutos)'
  $eq = Join-Path $Prog 'equipo.ps1'; try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $eq -Rol $Rol } catch {}
  Paso 'Iconos en la barra de tareas'; Write-Host 'Si Windows pregunta, pica SI.' -ForegroundColor Yellow
  try {
    $yo = [Security.Principal.WindowsIdentity]::GetCurrent(); $pe = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $eq + '" -Admin -Rol ' + $Rol + ' -Sid ' + $yo.User.Value + ' -Usuario "' + $yo.Name + '"')
    Get-Content (Join-Path $D 'equipo.log') -Encoding UTF8 | Select-Object -Last 8 | ForEach-Object { Write-Host "   $($_.Substring(20))" }
    if (Test-Path (Join-Path $D 'anclado.txt')) { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 4; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe } }
  } catch { Write-Host 'No se dio permiso: faltan los iconos de la barra y el horario. Para ponerlos, abre otra vez este archivo.' -ForegroundColor Yellow }
}
Start-Process wscript.exe -ArgumentList ('"' + $Inicio + '"')
if ($suc -ne 'prueba') { Paso "Listo (version $($V.version))"; Write-Host 'Ya puedes cerrar esta ventana.'; return }
# prueba: se abre sola la primera venta y se comprueba que el cuadro si salio
Paso $(if ($Ven) { 'Abriendo Pendientes con ejemplos' } else { 'Abriendo una venta de prueba' })
function Dice($t) { if (-not (Test-Path $lv)) { return $false }; return ([IO.File]::ReadAllText($lv) -match $t) }
for ($i = 0; $i -lt 45 -and -not (Dice 'listo para ventas'); $i++) {
  Start-Sleep -Seconds 1
  if ($i -eq 15) { Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $D 'agente.ps1') + '"')) -WindowStyle Hidden }   # por si esta compu no deja correr .vbs
}
if (Dice 'listo para ventas') { [IO.File]::WriteAllText((Join-Path $Prog $(if ($Ven) { 'pend-abre.txt' } else { 'probar.txt' })), ''); for ($i = 0; $i -lt 10 -and -not (Dice 'cuadro abierto'); $i++) { Start-Sleep -Seconds 1 } }
if (Dice 'cuadro abierto') {
  Write-Host "Listo (version $($V.version)). Ya salio el primer cuadro." -ForegroundColor Green
  Write-Host 'Ya puedes cerrar esta ventana.'
} else {
  Write-Host ''; Write-Host 'NO SALIO EL CUADRO. Mandale foto de esto a Claude:' -ForegroundColor Red
  Write-Host ("Windows " + [Environment]::OSVersion.Version + " / PowerShell " + $PSVersionTable.PSVersion + " / " + $ExecutionContext.SessionState.LanguageMode + " / version " + $V.version)
  Get-ExecutionPolicy -List | Where-Object { $_.ExecutionPolicy -ne 'Undefined' } | ForEach-Object { Write-Host "$($_.Scope): $($_.ExecutionPolicy)" }
  $np = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosPrueba' }).Count; Write-Host "programas prendidos: $np"
  foreach ($f in (Join-Path $D 'registro.txt'), $lv) { Write-Host "--- $(Split-Path -Leaf $f)"; if (Test-Path $f) { Get-Content $f -Tail 8 } else { Write-Host 'no existe' } }
  Write-Host '--- arranque directo'
  $dg = Join-Path $Prog 'revisar.ps1'
  [IO.File]::WriteAllText($dg, 'try { . (Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) "ventanas.ps1") -SoloFunciones; Ventana; "la ventana si se puede crear" } catch { $_.Exception.Message }')
  & powershell.exe -NoProfile -Sta -ExecutionPolicy Bypass -File $dg 2>&1 | Select-Object -Last 6
}
