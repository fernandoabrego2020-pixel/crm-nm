@echo off
title Novamotos - Impresora de la sucursal
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f='%~f0'; iex ((Get-Content -Raw -LiteralPath $f) -split ('#'+'PS'+'#'))[1]"
echo.
pause
exit /b
#PS#
# ===== Novamotos Imprimir: lo que se pica "Imprimir" en el CRM sale solo en la impresora de esta compu =====
# Hace: 1) pregunta la sucursal y espera a que Fer lo apruebe en el CRM (Mas > Impresoras)
# 2) baja SumatraPDF (imprime PDF sin abrir nada) 3) deja el programa corriendo escondido y al prender la compu
# No guarda contrasenas: solo una llave de esta sucursal para la cola de impresion.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$U = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'
$D = Join-Path $env:LOCALAPPDATA 'NovamotosImprimir'
New-Item -ItemType Directory -Force -Path $D | Out-Null
function Paso($t){ Write-Host ''; Write-Host ">> $t" -ForegroundColor Cyan }
function Api($o){
  $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5))
  $q = [Net.WebRequest]::Create($U); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 120000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close()
  $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = 120000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close()
  try { return ($t | ConvertFrom-Json) } catch {
    Add-Type -AssemblyName System.Web.Extensions; $js = New-Object Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue
    return $js.DeserializeObject($t)
  }
}

# 1) sucursal (Fer lo aprueba en el CRM: Mas > Impresoras)
Paso 'Sucursal'
$S = @('lerma', 'santiago', 'atlacomulco', 'tenancingo', 'valle', 'aodes', 'almoloya')
$N = @('Lerma', 'Santiago', 'Atlacomulco', 'Tenancingo', 'Valle de Bravo', 'Aodes', 'Almoloya')
for ($i = 0; $i -lt $S.Count; $i++) { Write-Host ('   ' + ($i + 1) + ') ' + $N[$i]) }
do { $k = Read-Host 'Escribe el numero de tu sucursal y pica Enter' } until ($k -match '^[1-7]$')
$suc = $S[[int]$k - 1]
$cfgF = Join-Path $D 'cfg.json'
$alta = $null
# si esta compu ya estaba aprobada para esta sucursal, se queda con su llave (no hay que aprobar otra vez)
if (Test-Path $cfgF) {
  try {
    $c0 = Get-Content -Raw $cfgF | ConvertFrom-Json
    if ($c0.tok -and $c0.suc -eq $suc) { $r0 = Api @{ op = 'imp_hecho'; impr = $c0.tok; j = 'x' }; if ($r0 -and $r0.ok) { $alta = $c0; Write-Host 'Esta compu ya estaba aprobada.' -ForegroundColor Green } }
  } catch {}
}
if (-not $alta) {
$e0 = ''
try { $p0 = Api @{ op = 'imp_pide'; suc = $suc; pc = $env:COMPUTERNAME } } catch { $p0 = $null; $e0 = $_.Exception.Message }
if (-not $p0 -or -not $p0.ok) {
  Write-Host 'No se pudo conectar con el CRM. Vuelve a abrir este archivo.' -ForegroundColor Red
  if ($e0) { Write-Host ('Detalle para Fer: ' + $e0) -ForegroundColor DarkGray } elseif ($p0 -and $p0.err) { Write-Host ('Detalle para Fer: ' + $p0.err) -ForegroundColor DarkGray }
  return
}
Write-Host ''
Write-Host 'Avisale a Fer para que lo apruebe. No cierres esta ventana: sigue sola cuando Fer apruebe.' -ForegroundColor Yellow
for ($t = 0; $t -lt 720 -and -not $alta; $t++) {
  Start-Sleep -Seconds 5
  try { $a = Api @{ op = 'imp_aprobado'; suc = $suc; id = $p0.id }; if ($a.tok) { $alta = $a } elseif ($a.err) { break } } catch {}
}
if (-not $alta) { Write-Host 'No se aprobo. Vuelve a abrir este archivo.' -ForegroundColor Red; return }
}
@{ tok = $alta.tok; suc = $alta.suc } | ConvertTo-Json | Set-Content -Path $cfgF -Encoding UTF8
Write-Host ("Listo: esta compu imprime lo de " + $alta.suc) -ForegroundColor Green

# 2) SumatraPDF
Paso 'Programa para imprimir PDF'
$exe = Join-Path $D 'SumatraPDF.exe'
if (-not (Test-Path $exe)) {
  $zip = Join-Path $D 'sumatra.zip'
  foreach ($url in @('https://www.sumatrapdfreader.org/dl/rel/3.6.1/SumatraPDF-3.6.1-64.zip', 'https://www.sumatrapdfreader.org/dl/rel/3.5.2/SumatraPDF-3.5.2-64.zip')) {
    try { Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing; break } catch { Write-Host "No se pudo bajar de $url" }
  }
  if (Test-Path $zip) {
    $tmp = Join-Path $D 'sumatra'; Expand-Archive -Path $zip -DestinationPath $tmp -Force
    $e = Get-ChildItem -Path $tmp -Filter '*.exe' -Recurse | Select-Object -First 1
    if ($e) { Copy-Item $e.FullName $exe -Force }
    Remove-Item $zip, $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
  if (-not (Test-Path $exe)) {
    try { winget install --id SumatraPDF.SumatraPDF -e --silent --accept-package-agreements --accept-source-agreements | Out-Null } catch {}
    foreach ($p in @("$env:LOCALAPPDATA\SumatraPDF\SumatraPDF.exe", "$env:ProgramFiles\SumatraPDF\SumatraPDF.exe")) { if (Test-Path $p) { Copy-Item $p $exe -Force; break } }
  }
}
if (-not (Test-Path $exe)) { Write-Host 'No se pudo instalar SumatraPDF. Avisale a Fer.' -ForegroundColor Red; return }
Write-Host 'SumatraPDF listo' -ForegroundColor Green

# 3) programa que revisa la cola cada 10 s (de 7 am a 10 pm) y manda a la impresora predeterminada
Paso 'Programa escondido'
$agente = @'
$ErrorActionPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$D = Split-Path -Parent $MyInvocation.MyCommand.Path
$mx = New-Object Threading.Mutex($false, 'Local\NovamotosImprimir')
if (-not $mx.WaitOne(0)) { exit }
$U = '__URL__'
$cfg = Get-Content (Join-Path $D 'cfg.json') -Raw | ConvertFrom-Json
function Api($o){
  $o.impr = $cfg.tok
  $o.impresora = (Get-CimInstance Win32_Printer -Filter 'Default=TRUE' | Select-Object -First 1).Name
  $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5))
  $q = [Net.WebRequest]::Create($U); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 120000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close()
  $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = 120000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close()
  try { return ($t | ConvertFrom-Json) } catch {
    Add-Type -AssemblyName System.Web.Extensions; $js = New-Object Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue
    return $js.DeserializeObject($t)
  }
}
function Log($t) { Add-Content -Path (Join-Path $D 'registro.txt') -Value ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $t) }
Log 'arranca'
$script:sicUlt = [datetime]::MinValue
# sicar-subir.ps1 lee SICAR (solo lectura) y sube las ventas al CRM, si esta compu lo tiene
function SicCorre([switch]$Corte) {
  $script:sicUlt = Get-Date
  $sp = Join-Path $D 'sicar-subir.ps1'
  $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $sp + '"'))
  if ($Corte) { $a += '-Corte' }   # Tramitar reporte pidio el corte (Utilidades) ademas de las ventas
  if (Test-Path $sp) { try { Start-Process -FilePath 'powershell.exe' -ArgumentList $a -WindowStyle Hidden } catch { Log ('sicar: ' + $_.Exception.Message) } }
}
# la parte de SICAR se actualiza sola desde la pagina del CRM (al arrancar y cada 3 horas)
$script:sicAct = [datetime]::MinValue
function SicActualiza {
  try {
    $n = (New-Object Net.WebClient).DownloadData('https://fernandoabrego2020-pixel.github.io/crm-nm/sicar-subir.ps1?t=' + (Get-Date).Ticks)
    $sp = Join-Path $D 'sicar-subir.ps1'
    if ($n.Length -gt 5000 -and ([Text.Encoding]::UTF8.GetString($n)).Contains('sic_subir')) {
      $v = ''; if (Test-Path $sp) { $v = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sp)) }
      if ($v -ne [Convert]::ToBase64String($n)) { [IO.File]::WriteAllBytes($sp, $n); Log 'sicar: script actualizado' }
    }
  } catch { Log ('sicar: no se pudo actualizar: ' + $_.Exception.Message) }
}
while ($true) {
  $h = (Get-Date).Hour
  if (((Get-Date) - $script:sicAct).TotalHours -ge 3) { $script:sicAct = Get-Date; SicActualiza }
  # cada 5 min de 10 a 19 h
  if ($h -ge 10 -and $h -lt 20 -and ((Get-Date) - $script:sicUlt).TotalMinutes -ge 5) { SicCorre }
  if ($h -ge 7 -and $h -lt 22) {
    try {
      $r = Api @{ op = 'imp_cola' }
      # alguien abrio Tramitar venta en el CRM: busca facturas ya (maximo 1 vez cada 45 s)
      if ($r.sic -and ($r.corte -or ((Get-Date) - $script:sicUlt).TotalSeconds -ge 45)) { Log 'sicar: pedido desde el CRM'; if ($r.corte) { SicCorre -Corte } else { SicCorre } }
      if ($r.err -eq 'auth') { Log 'la llave ya no sirve: vuelve a correr imprimir-novamotos.bat'; Start-Sleep -Seconds 600; continue }
      if ($r.j) {
        $f = Join-Path $D ('trabajo_' + $r.j + '.pdf')
        [IO.File]::WriteAllBytes($f, [Convert]::FromBase64String($r.b64))
        $p = Start-Process -FilePath (Join-Path $D 'SumatraPDF.exe') -ArgumentList @('-print-to-default', '-silent', ('"' + $f + '"')) -Wait -PassThru -WindowStyle Hidden
        $ok = ($p.ExitCode -eq 0)
        Log ('trabajo ' + $r.j + ' hoja ' + $r.n + ' -> ' + $p.ExitCode)
        Api @{ op = 'imp_hecho'; j = $r.j; ok = $ok; msg = $(if ($ok) { '' } else { 'la impresora no lo acepto (codigo ' + $p.ExitCode + ')' }) } | Out-Null
        Remove-Item $f -Force
        continue
      }
    } catch { Log ('error: ' + $_.Exception.Message) }
    Start-Sleep -Seconds 10
  } else { Start-Sleep -Seconds 300 }
}
'@
$agente.Replace('__URL__', $U) | Set-Content -Path (Join-Path $D 'agente.ps1') -Encoding UTF8
# parte de SICAR (solo si la compu tiene SICAR; el script lo revisa solo)
try { Invoke-WebRequest -Uri 'https://fernandoabrego2020-pixel.github.io/crm-nm/sicar-subir.ps1' -OutFile (Join-Path $D 'sicar-subir.ps1') -UseBasicParsing } catch { Write-Host 'Sin parte de SICAR por ahora' }
$vbs = 'CreateObject("WScript.Shell").Run "powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""' + (Join-Path $D 'agente.ps1') + '""", 0, False'
$inicio = Join-Path ([Environment]::GetFolderPath('Startup')) 'Novamotos Imprimir.vbs'
Set-Content -Path $inicio -Value $vbs -Encoding ASCII
Get-Process powershell -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID } | ForEach-Object {
  try { if ((Get-CimInstance Win32_Process -Filter ("ProcessId=" + $_.Id)).CommandLine -like '*NovamotosImprimir*agente.ps1*') { Stop-Process -Id $_.Id -Force } } catch {}
}
Start-Process wscript.exe -ArgumentList ('"' + $inicio + '"')
$imp = (Get-CimInstance Win32_Printer -Filter 'Default=TRUE' | Select-Object -First 1).Name
Paso 'Listo'
Write-Host ("Las hojas van a salir en: " + $imp) -ForegroundColor Green
Write-Host 'Si no es esa, cambia la impresora predeterminada de Windows.'
Write-Host 'Ya puedes cerrar esta ventana.'
