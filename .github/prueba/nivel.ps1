$ErrorActionPreference='Continue'; $T=$env:RUNNER_TEMP; $S='C:\Program Files (x86)\SICAR-PRUEBA'; New-Item -ItemType Directory -Force "$S\jre8\bin"|Out-Null
"EnableLUA $((Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System).EnableLUA) consent $((Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System).ConsentPromptBehaviorAdmin)"
$cs=@"
using System;using System.Diagnostics;using System.IO;using System.Security.Principal;using System.Windows.Forms;
static class P{[STAThread]static void Main(string[] a){var me=Process.GetCurrentProcess().MainModule.FileName;bool ad=new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator);
 File.AppendAllText(@"C:\Users\Public\nivel.txt",Path.GetFileName(me)+" admin="+ad+"\r\n");
 var j=Path.Combine(Path.GetDirectoryName(me),@"jre8\bin\javaw.exe");if(File.Exists(j)){var i=new ProcessStartInfo(j);i.UseShellExecute=false;try{Process.Start(i);}catch(Exception e){File.AppendAllText(@"C:\Users\Public\nivel.txt","javaw no: "+e.Message+"\r\n");}return;}
 var f=new Form();f.Text="SICAR";f.Width=300;Application.Run(f);}}
"@
Add-Type -TypeDefinition $cs -ReferencedAssemblies System.Windows.Forms,System.Drawing -OutputAssembly "$S\sicarlauch.exe" -OutputType WindowsApplication; Copy-Item "$S\sicarlauch.exe" "$S\jre8\bin\javaw.exe"
$L='SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
$cl='Zz9!'+[guid]::NewGuid().ToString('N').Substring(0,16); net user lola $cl /add|Out-Null; net localgroup Administrators lola /add|Out-Null; $SID=(New-Object Security.Principal.NTAccount('lola')).Translate([Security.Principal.SecurityIdentifier]).Value
[IO.File]::WriteAllText('C:\Users\Public\nivel.txt',''); icacls C:\Users\Public /grant 'Everyone:(OI)(CI)M'|Out-Null; New-Item -ItemType Directory -Force C:\lab|Out-Null; icacls C:\lab /grant 'Everyone:(OI)(CI)M'|Out-Null; $T='C:\lab'
function Med($cmd){ $f="$T\m.ps1"; [IO.File]::WriteAllText($f,$cmd); $a=New-ScheduledTaskAction -Execute powershell.exe -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$f`""; Register-ScheduledTask -TaskName med -Action $a -User "$env:COMPUTERNAME\lola" -Password $cl -RunLevel Limited -Force|Out-Null; Start-ScheduledTask med; Start-Sleep 9; Get-ScheduledTask med|Get-ScheduledTaskInfo|ForEach-Object{"   tarea: $($_.LastTaskResult)"} }
function Caso($n,$cmd){ Remove-Item C:\Users\Public\nivel.txt -EA SilentlyContinue; "== $n"; Med ('$ad=(New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole(544); [IO.File]::AppendAllText("C:\Users\Public\nivel.txt","quien abre admin=$ad`r`n"); try{ '+$cmd+' }catch{ [IO.File]::AppendAllText("C:\Users\Public\nivel.txt","ERROR "+$_.Exception.GetBaseException().Message+"`r`n") }'); if(Test-Path C:\Users\Public\nivel.txt){Get-Content C:\Users\Public\nivel.txt}; Get-Process javaw,sicarlauch -EA SilentlyContinue|Stop-Process -Force }
$cp='$i=New-Object Diagnostics.ProcessStartInfo("'+$S+'\sicarlauch.exe");$i.UseShellExecute=$false;[void][Diagnostics.Process]::Start($i)'; $sh='Start-Process "'+$S+'\sicarlauch.exe"'
Caso 'sin marca' $cp
New-Item "HKLM:\$L" -Force -EA SilentlyContinue|Out-Null; foreach($e in 'sicarlauch.exe','jre8\bin\javaw.exe'){ New-ItemProperty "HKLM:\$L" -Name "$S\$e" -Value '~ RUNASADMIN' -Force|Out-Null }
Caso 'HKLM admin (CreateProcess)' $cp; Caso 'HKLM admin (doble clic)' $sh; Caso 'HKLM admin + entorno RunAsInvoker' ('$env:__COMPAT_LAYER="RunAsInvoker"; '+$cp)
$hk='New-Item "HKCU:\'+$L+'" -Force -EA SilentlyContinue|Out-Null; foreach($e in "sicarlauch.exe","jre8\bin\javaw.exe"){ New-ItemProperty "HKCU:\'+$L+'" -Name ("'+$S+'\"+$e) -Value "~ VAL" -Force|Out-Null }'; Med ($hk.Replace('VAL','RUNASINVOKER'))
Caso 'HKLM admin + HKCU invoker (CreateProcess)' $cp; Caso 'HKLM admin + HKCU invoker (doble clic)' $sh
foreach($e in 'sicarlauch.exe','jre8\bin\javaw.exe'){ Remove-ItemProperty "HKLM:\$L" -Name "$S\$e" }; Med ($hk.Replace('VAL','RUNASADMIN'))
Caso 'HKCU admin' $sh; Med ($hk.Replace('VAL','RUNASINVOKER')); Caso 'solo HKCU invoker' $sh
# acceso directo con la casilla de administrador
$k=(New-Object -ComObject WScript.Shell).CreateShortcut("$T\SICAR.lnk"); $k.TargetPath="$S\sicarlauch.exe"; $k.Save(); $b=[IO.File]::ReadAllBytes("$T\SICAR.lnk"); $b[21]=$b[21] -bor 0x20; [IO.File]::WriteAllBytes("$T\SICAR.lnk",$b); Caso 'icono con casilla admin + HKCU invoker' ('Start-Process "'+$T+'\SICAR.lnk"'); $b[21]=$b[21] -band 0xDF; [IO.File]::WriteAllBytes("$T\SICAR.lnk",$b); Caso 'icono sin casilla' ('Start-Process "'+$T+'\SICAR.lnk"')
exit 0
