# equipo.ps1 - Novamotos: deja lista la compu (lo corre el instalador una vez; pide «Si» de Windows para la parte de administrador)
#  sin administrador: instala WhatsApp si falta y pone los accesos (CRM como app; Maxikash, Galgo, Atrato y Azteca en pestanas del navegador, para que el asistente pueda ayudar)
#  -Admin: ancla a la barra CRM, WhatsApp, Claude y las financieras; en compus de gerente, horario: prende 10:00 y 18:30, se apaga 23:00.
#  Horario: Windows solo puede despertar una compu HIBERNANDO. Por eso «Apagar» se cambia por «Hibernar» (se ve apagada, no gasta) y el boton fisico hace lo mismo. Desconectada de la luz no prende.
#  -Accesos: solo corrige los iconos de una compu ya instalada (lo corre agente.ps1 al actualizarse; sin administrador)
#  -Quitar (con -Admin): regresa todo como estaba.
param([switch]$Admin, [switch]$Accesos, [switch]$Quitar, [string]$Rol = 'gerente', [string]$Sid = '', [string]$Usuario = '')
$ErrorActionPreference = 'Stop'
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui; $Utf8 = New-Object Text.UTF8Encoding $false
$UrlCrm = 'https://fernandoabrego2020-pixel.github.io/crm-nm/'
$FIN = @(@('Maxikash', 'https://maxikash-app.com/MaxiKash/'), @('Galgo', 'https://www.galgo.com/mx/dealer/deals'), @('Atrato', 'https://app.atratopago.com/v3/accounts/register'), @('Azteca', 'https://pos.bazcredito.mx/authpos/signin'))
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
    $L = @(, @('CRM Novamotos', "--app=$UrlCrm", 'crm.ico', 'Novamotos.CRM')); foreach ($f in $FIN) { $L += , @($f[0], ('"' + $f[1] + '"'), ("fin-$($f[0].ToLower()).ico"), "Novamotos.$($f[0])") }
    foreach ($x in $L) { $r = Join-Path $dir "$($x[0]).lnk"; $ac = $sh.CreateShortcut($r); $ac.TargetPath = $nav; $ac.Arguments = $x[1]; $ac.WorkingDirectory = Split-Path $nav; $ac.IconLocation = (Join-Path $Aqui $x[2]); $ac.Description = $x[0]; $ac.Save(); $c = [NmL]::Id($r, $x[3]); if ($c) { Log "$($x[0]): sin identificador ($c)" } }
    Log "accesos: $(@($L | ForEach-Object { $_[0] }) -join ', ')"
  }
  if ($Accesos) { Hace 'corregir la barra' {
    $bd = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'; $sh = New-Object -ComObject WScript.Shell; $n = 0   # Windows guarda ahi su propia copia de lo anclado
    foreach ($x in @(Get-ChildItem $bd -Filter *.lnk -ErrorAction SilentlyContinue)) { $k = $sh.CreateShortcut($x.FullName); foreach ($f in $FIN) { $a = '"' + $f[1] + '"'; if ($x.BaseName -like "$($f[0])*" -and $k.Arguments -ne $a) { $k.Arguments = $a; $k.Save(); [void][NmL]::Id($x.FullName, "Novamotos.$($f[0])"); $n++ } } }
    $bx = Join-Path $Base 'barra.xml'; if (Test-Path $bx) { $t = [IO.File]::ReadAllText($bx, $Utf8); foreach ($f in $FIN) { if ($t -notmatch "\\$($f[0])\.lnk") { $t = $t.Replace('</taskbar:TaskbarPinList>', "<taskbar:DesktopApp DesktopApplicationLinkPath=`"%APPDATA%\Microsoft\Windows\Start Menu\Programs\Novamotos\$($f[0]).lnk`"/></taskbar:TaskbarPinList>"); [IO.File]::WriteAllText($bx, $t, $Utf8); Log "a la barra: $($f[0]) (sale al reiniciar)" } } }
    Log "barra: $n iconos corregidos"
  } }
  return
}

$HU = $(if ($Sid) { "Registry::HKEY_USERS\$Sid" } else { 'HKCU:' }); $Pol = "$HU\Software\Policies\Microsoft\Windows\Explorer"; $Xml = Join-Path $Base 'barra.xml'
$ME = 'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\Start\HideShutDown'; $MX = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; $TAR = 'Novamotos - prende', 'Novamotos - apaga'
if ($Quitar) {
  Hace 'quitar la barra' { Remove-ItemProperty $Pol -Name StartLayoutFile, LockedStartLayout -ErrorAction SilentlyContinue }
  Hace 'quitar horarios' { foreach ($t in $TAR) { Unregister-ScheduledTask -TaskName $t -Confirm:$false -ErrorAction SilentlyContinue }; if (Test-Path $ME) { Set-ItemProperty $ME -Name value -Value 0 -Type DWord }; Remove-ItemProperty $MX -Name ShowHibernateOption -ErrorAction SilentlyContinue; powercfg /setacvalueindex SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 3 | Out-Null; powercfg /setactive SCHEME_CURRENT | Out-Null }
  Log 'quitado'; return
}
Hace 'anclar a la barra' {
  $wa = ''; $cl = ''; foreach ($a in @(Get-StartApps)) { if ($a.Name -eq 'WhatsApp') { $wa = $a.AppID }; if ($a.Name -eq 'Claude') { $cl = $a.AppID } }
  function Pin($id) { if ($id -match '!') { return "<taskbar:UWA AppUserModelID=`"$id`"/>" }; return "<taskbar:DesktopApp DesktopApplicationID=`"$([Security.SecurityElement]::Escape($id))`"/>" }
  $lk = { param($n) "<taskbar:DesktopApp DesktopApplicationLinkPath=`"%APPDATA%\Microsoft\Windows\Start Menu\Programs\Novamotos\$n.lnk`"/>" }
  $P = @((& $lk 'CRM Novamotos')); if ($wa) { $P += Pin $wa } else { Log 'WhatsApp: no se ancla, no esta instalado' }; if ($cl) { $P += Pin $cl } else { Log 'Claude: no se ancla, no esta instalado' }; foreach ($f in $FIN) { $P += (& $lk $f[0]) }
  $t = '<?xml version="1.0" encoding="utf-8"?><LayoutModificationTemplate xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification" xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout" xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout" Version="1"><CustomTaskbarLayoutCollection><defaultlayout:TaskbarLayout><taskbar:TaskbarPinList>' + ($P -join '') + '</taskbar:TaskbarPinList></defaultlayout:TaskbarLayout></CustomTaskbarLayoutCollection></LayoutModificationTemplate>'
  [IO.File]::WriteAllText($Xml, $t, $Utf8); if (-not (Test-Path $Pol)) { New-Item $Pol -Force | Out-Null }
  Set-ItemProperty $Pol -Name StartLayoutFile -Value $Xml -Type ExpandString; Set-ItemProperty $Pol -Name LockedStartLayout -Value 1 -Type DWord
  [IO.File]::WriteAllText((Join-Path $Base 'anclado.txt'), 'si'); Log "a la barra: $($P.Count) iconos"
}
Hace 'ver el modelo' { $c = Get-CimInstance Win32_ComputerSystem; $b = Get-CimInstance Win32_BIOS; $w = @(foreach ($n in 'root\HP\InstrumentedBIOS', 'root\dcim\sysman\biosattributes') { try { if (Get-CimClass -Namespace $n -ErrorAction Stop | Select-Object -First 1) { $n } } catch {} }); try { if (Get-CimInstance -Namespace root\wmi -ClassName Lenovo_BiosSetting -ErrorAction Stop | Select-Object -First 1) { $w += 'Lenovo' } } catch {}; Log "compu: $($c.Manufacturer) $($c.Model), BIOS $($b.SMBIOSBIOSVersion), alarma de BIOS por programa: $(if ($w) { $w -join ', ' } else { 'no' })" }
if ($Rol -ne 'vendedor') {
  Hace 'poner los horarios' {
    $o = (cmd.exe /c 'powercfg /hibernate on 2>&1' | Out-String).Trim(); if ($LASTEXITCODE -and -not $env:NM_FINGE) { Log "esta compu no puede hibernar: $o"; return }
    foreach ($m in '/setacvalueindex', '/setdcvalueindex') { powercfg $m SCHEME_CURRENT SUB_SLEEP RTCWAKE 1 | Out-Null; powercfg $m SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 2 | Out-Null }; powercfg /setactive SCHEME_CURRENT | Out-Null
    if (Test-Path $ME) { Set-ItemProperty $ME -Name value -Value 1 -Type DWord }; if (-not (Test-Path $MX)) { New-Item $MX -Force | Out-Null }; Set-ItemProperty $MX -Name ShowHibernateOption -Value 1 -Type DWord
    $pr = New-ScheduledTaskPrincipal -UserId $Usuario -LogonType Interactive -RunLevel Limited
    $s1 = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -WakeToRun -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskName $TAR[0] -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $Aqui 'horario.ps1')`" -Prende") -Trigger @((New-ScheduledTaskTrigger -Daily -At '10:00'), (New-ScheduledTaskTrigger -Daily -At '18:30')) -Principal $pr -Settings $s1 -Force | Out-Null
    $s2 = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 8)   # sin «StartWhenAvailable»: si estaba apagada a las 23:00, no debe apagarse al prenderla
    Register-ScheduledTask -TaskName $TAR[1] -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $Aqui 'horario.ps1')`" -Apaga") -Trigger (New-ScheduledTaskTrigger -Daily -At '23:00') -Principal $pr -Settings $s2 -Force | Out-Null
    Log 'horario: prende 10:00 y 18:30, se apaga 23:00'
  }
}
