# equipo.ps1 - Novamotos: deja lista la compu (lo corre el instalador una vez; pide «Si» de Windows para la parte de administrador)
#  sin administrador: instala WhatsApp si falta y pone el acceso del CRM como app
#  -Admin: ancla a la barra CRM, WhatsApp y Claude; en compus de gerente, horario: prende 10:00 y 18:30, se apaga 23:00.
#  Horario: Windows solo puede despertar una compu HIBERNANDO. Por eso «Apagar» se cambia por «Hibernar» (se ve apagada, no gasta) y el boton fisico hace lo mismo. Desconectada de la luz no prende.
#  -Accesos: solo corrige los iconos de una compu ya instalada (lo corre agente.ps1 al actualizarse; sin administrador)
#  -Energia (con -Admin): solo la parte del horario y los botones de energia (Fer 25-dic: «hay otro boton suspender que confunde, seria mejor desactivarlo»)
#  -Alto (con -Admin): que Claude abra como administrador, igual que SICAR, para que lo pueda usar (Fer 28-dic)
#  -Quitar (con -Admin): regresa todo como estaba.
param([switch]$Admin, [switch]$Accesos, [switch]$Quitar, [switch]$Energia, [switch]$Alto, [string]$Rol = 'gerente', [string]$Sid = '', [string]$Usuario = '')
$ErrorActionPreference = 'Stop'
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui; $Utf8 = New-Object Text.UTF8Encoding $false
$UrlCrm = 'https://fernandoabrego2020-pixel.github.io/crm-nm/'
$FIN = 'Maxikash', 'Galgo', 'Atrato', 'Azteca'   # ya no llevan boton en la barra: se quitan
function Log($t) { Write-Host "   $t"; try { foreach ($f in 'equipo.log', 'registro.txt') { [IO.File]::AppendAllText((Join-Path $Base $f), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + $(if ($f -eq 'registro.txt') { ' equipo:' }) + " $t`r`n", $Utf8) } } catch {} }   # registro.txt sube solo cada hora: asi se ve a distancia
function Hace($que, [scriptblock]$b) { try { & $b } catch { Log "NO SE PUDO ${que}: $($_.Exception.Message)" } }

if (-not $Admin) {
  if (-not $Accesos) { Hace 'instalar WhatsApp' {
    if (Get-AppxPackage -Name '*WhatsAppDesktop*') { Log 'WhatsApp: ya estaba' }
    else {
      $w = Get-Command winget.exe -ErrorAction SilentlyContinue
      if ($w) { $p = Start-Process $w.Source -ArgumentList 'install --id 9NKSQGP7F2NH --source msstore --accept-package-agreements --accept-source-agreements --silent --disable-interactivity' -WindowStyle Hidden -PassThru; if (-not $p.WaitForExit(300000)) { try { $p.Kill() } catch {} } }
      if (Get-AppxPackage -Name '*WhatsAppDesktop*') { Log 'WhatsApp: instalado' } else { Log 'WhatsApp: no se instalo solo; se abre la tienda para picar Obtener'; if (-not $env:NM_SINPAUSA) { Start-Process 'ms-windows-store://pdp/?ProductId=9NKSQGP7F2NH' } }
    }
  } }
  Hace 'poner los accesos' {
    $nav = ''; $id = ''; try { $id = [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice').ProgId } catch {}
    foreach ($n in $(if ($id -match 'Chrome') { 'chrome.exe', 'msedge.exe' } else { 'msedge.exe', 'chrome.exe' })) { foreach ($k in 'HKCU:', 'HKLM:') { if (-not $nav) { try { $x = [string](Get-ItemProperty "$k\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$n").'(default)'; if ($x -and (Test-Path $x)) { $nav = $x } } catch {} } } }
    if (-not $nav) { throw 'no encontre Chrome ni Edge' }
    if (-not ('NmL' -as [type])) { Add-Type -TypeDefinition @'
using System;using System.Runtime.InteropServices;
public static class NmL{
 [StructLayout(LayoutKind.Sequential,Pack=4)]struct K{public Guid g;public uint i;}
 [StructLayout(LayoutKind.Explicit)]struct V{[FieldOffset(0)]public ushort t;[FieldOffset(8)]public IntPtr p;[FieldOffset(16)]public IntPtr q;}
 [ComImport,Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]interface S{int C(out uint n);int A(uint i,out K k);int G(ref K k,out V v);[PreserveSig]int P(ref K k,ref V v);[PreserveSig]int M();}
 [DllImport("shell32.dll",CharSet=CharSet.Unicode)]static extern int SHGetPropertyStoreFromParsingName(string n,IntPtr b,uint f,ref Guid i,out S s);
 public static int Id(string lnk,string id){var g=typeof(S).GUID;S s;int r=SHGetPropertyStoreFromParsingName(lnk,IntPtr.Zero,2,ref g,out s);if(r!=0)return r;var k=new K{g=new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"),i=5};var v=new V{t=31,p=Marshal.StringToCoTaskMemUni(id)};r=s.P(ref k,ref v);if(r==0)r=s.M();Marshal.FreeCoTaskMem(v.p);Marshal.ReleaseComObject(s);return r;}
}
'@ }
    $dir = Join-Path ([Environment]::GetFolderPath('Programs')) 'Novamotos'; New-Item -ItemType Directory -Force -Path $dir | Out-Null; $sh = New-Object -ComObject WScript.Shell
    $L = @(, @('CRM Novamotos', "--app=$UrlCrm", 'crm.ico', 'Novamotos.CRM'))
    foreach ($x in $L) { $r = Join-Path $dir "$($x[0]).lnk"; $ac = $sh.CreateShortcut($r); $ac.TargetPath = $nav; $ac.Arguments = $x[1]; $ac.WorkingDirectory = Split-Path $nav; $ac.IconLocation = (Join-Path $Aqui $x[2]); $ac.Description = $x[0]; $ac.Save(); $c = [NmL]::Id($r, $x[3]); if ($c) { Log "$($x[0]): sin identificador ($c)" } }
    Log "accesos: $(@($L | ForEach-Object { $_[0] }) -join ', ')"
  }
  if ($Accesos) { Hace 'quitar los botones de financieras' {   # Fer 24-dic: «si el crm siempre esta abierto esos botones no sirven, quitalos»
    $bx = Join-Path $Base 'barra.xml'; if (Test-Path $bx) { $t = [IO.File]::ReadAllText($bx, $Utf8); $t2 = $t; foreach ($f in $FIN) { $t2 = [regex]::Replace($t2, '<taskbar:DesktopApp DesktopApplicationLinkPath="[^"]*\\' + $f + '\.lnk"\s*/>', '') }; if ($t2 -ne $t) { [IO.File]::WriteAllText($bx, $t2, $Utf8) } }
    $dir = Join-Path ([Environment]::GetFolderPath('Programs')) 'Novamotos'
    $bd = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'; $V = @(foreach ($f in $FIN) { Get-Item (Join-Path $dir "$f.lnk") -ErrorAction SilentlyContinue; Get-ChildItem $bd -Filter "$f*.lnk" -ErrorAction SilentlyContinue }); if (-not $V.Count) { return }
    if (-not ('NmQ' -as [type])) { Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class NmQ{struct L{public uint s,t;}[DllImport("user32.dll")]static extern bool GetLastInputInfo(ref L l);public static double Quieto(){var l=new L{s=8};GetLastInputInfo(ref l);return unchecked((uint)Environment.TickCount-l.t)/1000.0;}}' }
    # la barra solo se entera al reiniciar el escritorio: se espera a que nadie este usando la compu ni tenga carpetas abiertas (parpadea 2 segundos)
    $t0 = Get-Date; $ya = [bool]$env:NM_FINGE; while (-not $ya -and ((Get-Date) - $t0).TotalHours -lt 8) { Start-Sleep -Seconds 10; $oc = Join-Path $Aqui 'ocupado.txt'; if ([NmQ]::Quieto() -gt 90 -and -not ((Test-Path $oc) -and ((Get-Date) - (Get-Item $oc).LastWriteTime).TotalMinutes -lt 2)) { $n = 0; try { $n = @((New-Object -ComObject Shell.Application).Windows()).Count } catch {}; $ya = $n -eq 0 } }
    foreach ($x in $V) { Remove-Item $x.FullName -Force -ErrorAction SilentlyContinue }
    if (-not $ya) { Log 'botones de financieras: se quitan al reiniciar'; return }
    $yo = (Get-Process -Id $PID).SessionId; Get-Process explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $yo } | Stop-Process -Force; Start-Sleep 8
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $yo })) { Start-Process explorer.exe }; Log 'botones de financieras: quitados'
  } }
  return
}

$HU = $(if ($Sid) { "Registry::HKEY_USERS\$Sid" } else { 'HKCU:' }); $Pol = "$HU\Software\Policies\Microsoft\Windows\Explorer"; $Xml = Join-Path $Base 'barra.xml'
$ME = 'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\Start\HideShutDown'; $MX = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; $MS = 'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\Start\HideSleep'; $EnF = Join-Path $Base 'energia.txt'; $TAR = 'Novamotos - prende', 'Novamotos - apaga'
if ($Alto) {
  Hace 'que Claude abra como administrador' {
    $pf = Join-Path $env:ProgramFiles 'Novamotos'; New-Item -ItemType Directory -Force (Join-Path $pf 'run') | Out-Null; $a = Join-Path $pf 'alto.ps1'
    $pr = New-ScheduledTaskPrincipal -UserId $Usuario -LogonType Interactive -RunLevel Highest; $s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 4)
    foreach ($t in @(@('Novamotos - Claude', 'claude'), @('Novamotos - Comprar', 'compra'))) { Register-ScheduledTask -TaskName $t[0] -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -Sta -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$a`" -Que $($t[1]) -Base `"$Base`"") -Principal $pr -Settings $s -Force | Out-Null }
    [IO.File]::Copy((Join-Path $Aqui 'alto.ps1'), $a, $true); Log 'Claude ya tiene permiso para abrir como administrador'; Start-ScheduledTask -TaskName 'Novamotos - Claude'
  }
  return
}
if ($Quitar) {
  Hace 'quitar el permiso de Claude' { foreach ($t in 'Novamotos - Claude', 'Novamotos - Comprar') { Unregister-ScheduledTask -TaskName $t -Confirm:$false -ErrorAction SilentlyContinue }; Remove-Item (Join-Path $env:ProgramFiles 'Novamotos') -Recurse -Force -ErrorAction SilentlyContinue }
  Hace 'quitar la barra' { Remove-ItemProperty $Pol -Name StartLayoutFile, LockedStartLayout -ErrorAction SilentlyContinue }
  Hace 'quitar horarios' { foreach ($t in $TAR) { Unregister-ScheduledTask -TaskName $t -Confirm:$false -ErrorAction SilentlyContinue }; if (Test-Path $ME) { Set-ItemProperty $ME -Name value -Value 0 -Type DWord }; if (Test-Path $MS) { Set-ItemProperty $MS -Name value -Value 0 -Type DWord }; foreach ($k in 'ShowHibernateOption', 'ShowSleepOption') { Remove-ItemProperty $MX -Name $k -ErrorAction SilentlyContinue }; Remove-Item $EnF -Force -ErrorAction SilentlyContinue; powercfg /setacvalueindex SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 3 | Out-Null; powercfg /setacvalueindex SCHEME_CURRENT SUB_BUTTONS SBUTTONACTION 1 | Out-Null; powercfg /setactive SCHEME_CURRENT | Out-Null }
  Log 'quitado'; return
}
if (-not $Energia) { Hace 'anclar a la barra' {
  $wa = ''; $cl = ''; foreach ($a in @(Get-StartApps)) { if ($a.Name -eq 'WhatsApp') { $wa = $a.AppID }; if ($a.Name -eq 'Claude') { $cl = $a.AppID } }
  function Pin($id) { if ($id -match '!') { return "<taskbar:UWA AppUserModelID=`"$id`"/>" }; return "<taskbar:DesktopApp DesktopApplicationID=`"$([Security.SecurityElement]::Escape($id))`"/>" }
  $lk = { param($n) "<taskbar:DesktopApp DesktopApplicationLinkPath=`"%APPDATA%\Microsoft\Windows\Start Menu\Programs\Novamotos\$n.lnk`"/>" }
  $P = @((& $lk 'CRM Novamotos')); if ($wa) { $P += Pin $wa } else { Log 'WhatsApp: no se ancla, no esta instalado' }; if ($cl) { $P += Pin $cl } else { Log 'Claude: no se ancla, no esta instalado' }
  $t = '<?xml version="1.0" encoding="utf-8"?><LayoutModificationTemplate xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification" xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout" xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout" Version="1"><CustomTaskbarLayoutCollection><defaultlayout:TaskbarLayout><taskbar:TaskbarPinList>' + ($P -join '') + '</taskbar:TaskbarPinList></defaultlayout:TaskbarLayout></CustomTaskbarLayoutCollection></LayoutModificationTemplate>'
  [IO.File]::WriteAllText($Xml, $t, $Utf8); if (-not (Test-Path $Pol)) { New-Item $Pol -Force | Out-Null }
  Set-ItemProperty $Pol -Name StartLayoutFile -Value $Xml -Type ExpandString; Set-ItemProperty $Pol -Name LockedStartLayout -Value 1 -Type DWord
  [IO.File]::WriteAllText((Join-Path $Base 'anclado.txt'), 'si'); Log "a la barra: $($P.Count) iconos"
} }
Hace 'ver el modelo' { $c = Get-CimInstance Win32_ComputerSystem; $b = Get-CimInstance Win32_BIOS; $w = @(foreach ($n in 'root\HP\InstrumentedBIOS', 'root\dcim\sysman\biosattributes') { try { if (Get-CimClass -Namespace $n -ErrorAction Stop | Select-Object -First 1) { $n } } catch {} }); try { if (Get-CimInstance -Namespace root\wmi -ClassName Lenovo_BiosSetting -ErrorAction Stop | Select-Object -First 1) { $w += 'Lenovo' } } catch {}; Log "compu: $($c.Manufacturer) $($c.Model), BIOS $($b.SMBIOSBIOSVersion), alarma de BIOS por programa: $(if ($w) { $w -join ', ' } else { 'no' })" }
if ($Rol -ne 'vendedor') {
  Hace 'poner los horarios' {
    $o = (cmd.exe /c 'powercfg /hibernate on 2>&1' | Out-String).Trim(); if ($LASTEXITCODE -and -not $env:NM_FINGE) { Log "esta compu no puede hibernar: $o"; [IO.File]::WriteAllText($EnF, '2|no hiberna'); return }
    foreach ($m in '/setacvalueindex', '/setdcvalueindex') { powercfg $m SCHEME_CURRENT SUB_SLEEP RTCWAKE 1 | Out-Null; powercfg $m SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 2 | Out-Null; powercfg $m SCHEME_CURRENT SUB_BUTTONS SBUTTONACTION 2 | Out-Null }; powercfg /setactive SCHEME_CURRENT | Out-Null
    if (Test-Path $ME) { Set-ItemProperty $ME -Name value -Value 1 -Type DWord }; if (-not (Test-Path $MX)) { New-Item $MX -Force | Out-Null }; Set-ItemProperty $MX -Name ShowHibernateOption -Value 1 -Type DWord
    if (Test-Path $MS) { Set-ItemProperty $MS -Name value -Value 1 -Type DWord }; Set-ItemProperty $MX -Name ShowSleepOption -Value 0 -Type DWord   # solo queda «Hibernar»
    $pr = New-ScheduledTaskPrincipal -UserId $Usuario -LogonType Interactive -RunLevel Limited
    $s1 = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -WakeToRun -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskName $TAR[0] -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $Aqui 'horario.ps1')`" -Prende") -Trigger @((New-ScheduledTaskTrigger -Daily -At '10:00'), (New-ScheduledTaskTrigger -Daily -At '18:30')) -Principal $pr -Settings $s1 -Force | Out-Null
    $s2 = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 8)   # sin «StartWhenAvailable»: si estaba apagada a las 23:00, no debe apagarse al prenderla
    Register-ScheduledTask -TaskName $TAR[1] -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $Aqui 'horario.ps1')`" -Apaga") -Trigger (New-ScheduledTaskTrigger -Daily -At '23:00') -Principal $pr -Settings $s2 -Force | Out-Null
    Log 'horario: prende 10:00 y 18:30, se apaga 23:00'
    $q = (cmd.exe /c 'powercfg /qh SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 2>&1' | Out-String); $x = [regex]::Matches($q, '0x[0-9a-f]{8}'); $bf = $(if ($x.Count -ge 2) { [Convert]::ToInt32($x[$x.Count - 2].Value, 16) } else { -1 }); $su = (Get-ItemProperty $MX).ShowSleepOption; $ap = $(if (Test-Path $ME) { (Get-ItemProperty $ME).value } else { -1 })
    Log "energia: boton fisico $(if ($bf -eq 2) { 'hiberna' } else { "en $bf" }), Suspender $(if ($su -eq 0) { 'quitado' } else { 'sigue' }), Apagar $(if ($ap -eq 1) { 'quitado' } else { "en $ap" })"; [IO.File]::WriteAllText($EnF, "2|$bf|$su|$ap")
  }
}
