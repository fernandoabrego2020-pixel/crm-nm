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
$Pag = 'https://fernandoabrego2020-pixel.github.io/crm-nm/'; if ($env:NM_PAGINA) { $Pag = $env:NM_PAGINA }
$D = Join-Path $env:LOCALAPPDATA 'NovamotosImprimir'; $Prog = Join-Path $D 'programa'; $cfgF = Join-Path $D 'cfg.json'
$Utf8 = New-Object Text.UTF8Encoding $false
$Escritorio = [Environment]::GetFolderPath('Desktop'); $Inicio = Join-Path ([Environment]::GetFolderPath('Startup')) 'Novamotos Imprimir.vbs'
function Paso($t) { Write-Host ''; Write-Host ">> $t" -ForegroundColor Cyan }
function Apaga {
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match 'NovamotosImprimir.*(agente|ventanas)\.ps1' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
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
New-Item -ItemType Directory -Force -Path $Prog | Out-Null
$wc = New-Object Net.WebClient
Paso 'Bajando el programa'
$vb = $wc.DownloadData($Pag + 'programa/version.json?t=' + (Get-Date).Ticks); $V = $Utf8.GetString($vb) | ConvertFrom-Json
$Dat = $Utf8.GetString($wc.DownloadData($Pag + 'programa/datos.json?t=' + (Get-Date).Ticks)) | ConvertFrom-Json

$S = @('prueba', 'lerma', 'santiago', 'atlacomulco', 'tenancingo', 'valle', 'aodes', 'almoloya')
$N = @('PRUEBA (compu sin SICAR)', 'Lerma', 'Santiago', 'Atlacomulco', 'Tenancingo', 'Valle de Bravo', 'Aodes', 'Almoloya')
Write-Host ''; for ($i = 0; $i -lt $S.Count; $i++) { Write-Host "   $i) $($N[$i])" }; Write-Host '   9) Quitar el programa de esta compu'; Write-Host ''
$k = $env:NM_OPCION; while ($k -notmatch '^[0-79]$') { $k = Read-Host 'Escribe el numero y pica Enter' }
if ($k -eq '9') {
  Apaga; Remove-Item $Inicio, (Join-Path $Escritorio 'Probar venta.lnk') -Force -ErrorAction SilentlyContinue; Remove-Item $D -Recurse -Force -ErrorAction SilentlyContinue
  Write-Host 'Listo: ya no queda nada del programa.' -ForegroundColor Green; return
}
$suc = $S[[int]$k]; $c0 = $null; if (Test-Path $cfgF) { try { $c0 = Get-Content -Raw $cfgF | ConvertFrom-Json } catch {} }
if ($suc -eq 'prueba') {
  if ($c0 -and $c0.tok) { Write-Host "Esta compu ya trabaja para $($c0.suc). No se instala la prueba encima." -ForegroundColor Red; return }
  $cfg = [ordered]@{ prueba = $true; suc = 'lerma' }
} else {
  if (-not $Dat.agencias_listas) { Write-Host 'Las agencias se abren cuando Fer termine la prueba. Por ahora elige 0.' -ForegroundColor Yellow; return }
  $cfg = $null
  if ($c0 -and $c0.tok -and $c0.suc -eq $suc) { try { $r0 = Api @{ op = 'imp_hecho'; impr = $c0.tok; j = 'x' }; if ($r0.ok) { $cfg = [ordered]@{}; $c0.PSObject.Properties | ForEach-Object { $cfg[$_.Name] = $_.Value }; Write-Host 'Esta compu ya estaba aprobada.' -ForegroundColor Green } } catch {} }
  if (-not $cfg) {
    $p0 = Api @{ op = 'imp_pide'; suc = $suc; pc = $env:COMPUTERNAME }; if (-not $p0.ok) { Write-Host 'No se pudo conectar con el CRM. Vuelve a abrir este archivo.' -ForegroundColor Red; return }
    Write-Host 'Avisale a Fer para que lo apruebe (CRM: Mas, Impresoras). No cierres esta ventana.' -ForegroundColor Yellow
    for ($t = 0; $t -lt 720 -and -not $cfg; $t++) { Start-Sleep -Seconds 5; try { $a = Api @{ op = 'imp_aprobado'; suc = $suc; id = $p0.id }; if ($a.tok) { $cfg = [ordered]@{ tok = $a.tok; suc = $a.suc } } elseif ($a.err) { break } } catch {} }
    if (-not $cfg) { Write-Host 'No se aprobo. Vuelve a abrir este archivo.' -ForegroundColor Red; return }
  }
  Paso 'Programa para imprimir PDF'
  $exe = Join-Path $D 'SumatraPDF.exe'
  if (-not (Test-Path $exe)) {
    $zip = Join-Path $D 'sumatra.zip'; $tmp = Join-Path $D 'sumatra'
    foreach ($x in @('https://www.sumatrapdfreader.org/dl/rel/3.6.1/SumatraPDF-3.6.1-64.zip', 'https://www.sumatrapdfreader.org/dl/rel/3.5.2/SumatraPDF-3.5.2-64.zip')) { try { Invoke-WebRequest -Uri $x -OutFile $zip -UseBasicParsing; break } catch { Write-Host "No se pudo bajar de $x" } }
    if (Test-Path $zip) { Expand-Archive -Path $zip -DestinationPath $tmp -Force; $e = Get-ChildItem $tmp -Filter *.exe -Recurse | Select-Object -First 1; if ($e) { Copy-Item $e.FullName $exe -Force }; Remove-Item $zip, $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  }
  if (-not (Test-Path $exe)) { Write-Host 'No se pudo instalar SumatraPDF. Avisale a Fer.' -ForegroundColor Red; return }
  try { $wc.DownloadFile($Pag + 'sicar-subir.ps1', (Join-Path $D 'sicar-subir.ps1')) } catch { Write-Host 'Sin parte de SICAR por ahora' }
}
if ($env:NM_PAGINA) { $cfg['pagina'] = $env:NM_PAGINA }
Apaga
$h = [Security.Cryptography.SHA256]::Create()
foreach ($a in $V.archivos.PSObject.Properties) {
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
if ($suc -eq 'prueba') {
  $pv = Join-Path $Prog 'probar.vbs'
  [IO.File]::WriteAllText($pv, 'CreateObject("Scripting.FileSystemObject").CreateTextFile("' + (Join-Path $Prog 'probar.txt') + '", True).Close', [Text.Encoding]::Default)
  $l = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $Escritorio 'Probar venta.lnk')); $l.TargetPath = 'wscript.exe'; $l.Arguments = '"' + $pv + '"'; $l.IconLocation = (Join-Path $Prog 'icono.ico'); $l.Save()
}
Start-Process wscript.exe -ArgumentList ('"' + $Inicio + '"')
Paso "Listo (version $($V.version))"
if ($suc -eq 'prueba') { Write-Host 'En el escritorio quedo "Probar venta": dale doble clic y sale el primer cuadro.' -ForegroundColor Green }
Write-Host 'Ya puedes cerrar esta ventana.'
