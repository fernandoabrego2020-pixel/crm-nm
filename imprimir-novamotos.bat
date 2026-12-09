@echo off
title Novamotos - Impresora de la sucursal
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f='%~f0'; iex ((Get-Content -Raw -LiteralPath $f) -split ('#'+'PS'+'#'))[1]"
echo.
pause
exit /b
#PS#
# ===== Novamotos Imprimir: lo que se pica "Imprimir" en el CRM sale solo en la impresora de esta compu =====
# Hace: 1) pide el codigo de 6 numeros que saca Fer en el CRM (Mas > Impresoras)
# 2) baja SumatraPDF (imprime PDF sin abrir nada) 3) deja el programa corriendo escondido y al prender la compu
# No guarda contrasenas: solo una llave de esta sucursal para la cola de impresion.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$U = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'
$D = Join-Path $env:LOCALAPPDATA 'NovamotosImprimir'
New-Item -ItemType Directory -Force -Path $D | Out-Null
function Paso($t){ Write-Host ''; Write-Host ">> $t" -ForegroundColor Cyan }
function Api($o){
  $b = @{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5
  $r = Invoke-RestMethod -Uri $U -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($b)) -ContentType 'text/plain;charset=utf-8' -TimeoutSec 120
  if ($r -is [string]) { $r = $r | ConvertFrom-Json }
  return $r
}

# 1) codigo
Paso 'Alta de esta compu'
$cfgF = Join-Path $D 'cfg.json'
$alta = $null
for ($i = 0; $i -lt 3 -and -not $alta; $i++) {
  $c = Read-Host 'Escribe el codigo de 6 numeros que sale en el CRM'
  try { $r = Api @{ op = 'imp_alta'; codigo = $c } } catch { $r = $null; Write-Host 'Sin internet o el CRM no contesto.' -ForegroundColor Yellow }
  if ($r -and $r.ok) { $alta = $r } elseif ($r) { Write-Host 'Ese codigo no sirve (o ya vencio). Pide otro en el CRM.' -ForegroundColor Yellow }
}
if (-not $alta) { Write-Host 'No se pudo dar de alta. Vuelve a abrir este archivo con un codigo nuevo.' -ForegroundColor Red; return }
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
function Api($o) {
  $o.impr = $cfg.tok
  $o.impresora = (Get-CimInstance Win32_Printer -Filter 'Default=TRUE' | Select-Object -First 1).Name
  $b = @{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5
  $r = Invoke-RestMethod -Uri $U -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($b)) -ContentType 'text/plain;charset=utf-8' -TimeoutSec 120
  if ($r -is [string]) { $r = $r | ConvertFrom-Json }
  return $r
}
function Log($t) { Add-Content -Path (Join-Path $D 'registro.txt') -Value ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $t) }
Log 'arranca'
while ($true) {
  $h = (Get-Date).Hour
  if ($h -ge 7 -and $h -lt 22) {
    try {
      $r = Api @{ op = 'imp_cola' }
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
