@echo off
title Novamotos - Instalando Claude
powershell -NoProfile -ExecutionPolicy Bypass -Command "$f='%~f0'; iex ((Get-Content -Raw -LiteralPath $f) -split ('#'+'PS'+'#'))[1]"
exit /b
#PS#
# ===== Novamotos: instala Claude y deja SICAR + Claude abriendo solos =====
# Hace: 1) pide admin 2) descarga Claude de claude.ai 3) lo instala
# 4) tarea al iniciar sesion: abre Claude como administrador y luego SICAR
# 5) la compu no se duerme 6) abre todo para iniciar sesion
$ErrorActionPreference = 'Continue'
function Paso($t){ Write-Host ''; Write-Host ">> $t" -ForegroundColor Cyan }

# 1) Admin
$id = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $id.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Host 'Pidiendo permiso de administrador... pica SI.'
  Start-Process cmd.exe -ArgumentList "/c `"$f`"" -Verb RunAs
  exit
}

$dir = Join-Path $env:ProgramData 'Novamotos'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
# Registro para que Claude pueda supervisar la instalacion
$log = Join-Path $env:USERPROFILE 'Downloads\novamotos-instalar.log'
try { Start-Transcript -Path $log -Force | Out-Null } catch {}
$claudeAbierto = [bool](Get-Process -Name 'claude' -ErrorAction SilentlyContinue)
Write-Host "Claude abierto al iniciar: $claudeAbierto"

function Buscar-Claude {
  $c = @(
    (Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Claude\Claude.exe'),
    (Join-Path $env:ProgramFiles 'Claude\Claude.exe')
  )
  foreach ($p in $c) { if (Test-Path $p) { return $p } }
  $pk = Get-AppxPackage -Name '*Claude*' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($pk) {
    $e = Get-ChildItem -Path $pk.InstallLocation -Filter 'claude.exe' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($e) { return $e.FullName }
  }
  return $null
}

function Buscar-Sicar {
  $lugares = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'),
               [Environment]::GetFolderPath('StartMenu'), [Environment]::GetFolderPath('CommonStartMenu'))
  foreach ($l in $lugares) {
    $lnk = Get-ChildItem -Path $l -Filter '*SICAR*.lnk' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($lnk) { return $lnk.FullName }
  }
  foreach ($r in @(${env:ProgramFiles(x86)}, $env:ProgramFiles, 'C:\')) {
    $e = Get-ChildItem -Path $r -Filter 'sicarlauch.exe' -Recurse -Depth 5 -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($e) { return $e.FullName }
  }
  return $null
}

# 2-3) Descargar e instalar Claude
$claude = Buscar-Claude
if ($claude) {
  Paso "Claude ya estaba instalado."
} else {
  Paso "Descargando Claude de claude.ai (puede tardar)..."
  $arq = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
  $setup = Join-Path $env:TEMP 'ClaudeSetup.exe'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  try {
    Invoke-WebRequest -Uri "https://claude.ai/api/desktop/win32/$arq/setup/latest/redirect" -OutFile $setup -UseBasicParsing
  } catch {
    Write-Host 'No se pudo descargar. Revisa internet y vuelve a abrir este archivo.' -ForegroundColor Red
    Read-Host 'Enter para cerrar'; exit
  }
  Paso "Instalando Claude... si sale una ventana, sigue los pasos."
  Start-Process -FilePath $setup -Wait
  for ($i = 0; $i -lt 60 -and -not $claude; $i++) { Start-Sleep 5; $claude = Buscar-Claude }
  if (-not $claude) {
    Write-Host 'No encontre Claude instalado. Avisale a Fer.' -ForegroundColor Red
    Read-Host 'Enter para cerrar'; exit
  }
}
Write-Host "Claude: $claude"

# 4) Arranque automatico
$sicar = Buscar-Sicar
if ($sicar) { Write-Host "SICAR: $sicar" } else { Write-Host 'No encontre SICAR: solo se abrira Claude.' -ForegroundColor Yellow }

# Claude de la Microsoft Store (WindowsApps) a veces no abre por ruta: se guarda tambien su ID de app
$aumid = ''
$pk = Get-AppxPackage -Name '*Claude*' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($pk) { try { $appId = @((Get-AppxPackageManifest $pk).Package.Applications.Application)[0].Id; if ($appId) { $aumid = "$($pk.PackageFamilyName)!$appId" } } catch {} }
Write-Host "ID de app de Claude: $aumid"

$arranque = Join-Path $dir 'arranque.ps1'
$logArr = Join-Path $env:USERPROFILE 'Downloads\novamotos-arranque.log'
@"
`$sicar = '$sicar'
`$claude = '$claude'
`$aumid = '$aumid'
`$log = '$logArr'
function L(`$t){ "`$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') `$t" | Add-Content -Path `$log }
L 'Inicio del arranque'
# Primero Claude (como admin), luego SICAR
if (Get-Process -Name 'claude' -ErrorAction SilentlyContinue) { L 'Claude ya estaba abierto' } else {
  try { Start-Process -FilePath `$claude -ErrorAction Stop; L 'Claude abierto (admin)' }
  catch {
    L "No abrio por ruta: `$_"
    `$alias = Join-Path `$env:LOCALAPPDATA 'Microsoft\WindowsApps\claude.exe'
    `$ok = `$false
    if (Test-Path `$alias) { try { Start-Process -FilePath `$alias -ErrorAction Stop; `$ok = `$true; L 'Claude abierto por alias (admin)' } catch { L "No abrio por alias: `$_" } } else { L 'No hay alias de Claude' }
    if (-not `$ok -and `$aumid) { Start-Process explorer.exe "shell:AppsFolder\`$aumid"; L 'Claude abierto por ID de app (sin admin)' }
  }
  Start-Sleep -Seconds 25
}
if (-not `$sicar) { L 'SICAR no configurado' }
elseif (Get-Process -Name 'javaw' -ErrorAction SilentlyContinue) { L 'SICAR ya estaba abierto' }
elseif (Test-Path `$sicar) { Start-Process -FilePath `$sicar; L 'SICAR abierto' }
else { L "No existe SICAR en `$sicar" }
"@ | Set-Content -Path $arranque -Encoding UTF8

Paso "Creando el arranque automatico (Claude como administrador y luego SICAR)..."
$usuario = "$env:USERDOMAIN\$env:USERNAME"
$acc = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$arranque`""
$trg = New-ScheduledTaskTrigger -AtLogOn -User $usuario
$trg.Delay = 'PT20S'
$pri = New-ScheduledTaskPrincipal -UserId $usuario -LogonType Interactive -RunLevel Highest
$set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 0)
Register-ScheduledTask -TaskName 'Novamotos - SICAR y Claude' -Action $acc -Trigger $trg -Principal $pri -Settings $set -Force | Out-Null

# Que Claude no se abra solo sin admin (lo abre la tarea)
Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'Claude' -ErrorAction SilentlyContinue

# 5) Que no se duerma
Paso "Quitando la suspension..."
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0

# 6) Abrir todo ya
Paso "Abriendo Claude y luego SICAR..."
if ($claudeAbierto) {
  # No se cierra Claude: si esta abierto, puede estar supervisando esta instalacion
  Write-Host 'Claude ya esta abierto: no se cierra. Al reiniciar la compu abrira como administrador.' -ForegroundColor Yellow
} elseif (Get-Process -Name 'javaw' -ErrorAction SilentlyContinue) {
  Write-Host 'SICAR ya esta abierto. Cierralo (guarda lo pendiente) para que abra despues de Claude.' -ForegroundColor Yellow; Read-Host 'Cuando lo cierres, pica Enter'
}
Start-Process -FilePath 'schtasks.exe' -ArgumentList '/run /tn "Novamotos - SICAR y Claude"' -WindowStyle Hidden

Paso "Revisando..."
$t = Get-ScheduledTask -TaskName 'Novamotos - SICAR y Claude' -ErrorAction SilentlyContinue
Write-Host "Tarea de arranque: $(if ($t) { 'OK' } else { 'FALTA' })"
Write-Host "Archivo de arranque: $(if (Test-Path $arranque) { 'OK' } else { 'FALTA' })"
if ($claudeAbierto) {
  Write-Host ''; Write-Host 'LISTO. Claude ya tenia sesion abierta. Esta ventana se cierra sola.' -ForegroundColor Green
  try { Stop-Transcript | Out-Null } catch {}
  Start-Sleep -Seconds 20; exit
}
$correo = 'cq9876sknr@privaterelay.appleid.com'
try { Set-Clipboard -Value $correo } catch {}
Write-Host ''
Write-Host '==========================================' -ForegroundColor Green
Write-Host ' LISTO. Falta solo:' -ForegroundColor Green
Write-Host ' 1. En Claude: "Continuar con correo" y pega (Ctrl+V)' -ForegroundColor Green
Write-Host "    $correo" -ForegroundColor Green
Write-Host ' 2. Escribe el codigo que te pase Fer' -ForegroundColor Green
Write-Host ' 3. Settings > Capabilities > Enable computer use' -ForegroundColor Green
Write-Host '    (si no sale: Settings > System)' -ForegroundColor Green
Write-Host '==========================================' -ForegroundColor Green
try { Stop-Transcript | Out-Null } catch {}
Read-Host 'Enter para cerrar'
