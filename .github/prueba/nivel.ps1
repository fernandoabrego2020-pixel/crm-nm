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
$cl='Zz9!'+[guid]::NewGuid().ToString('N').Substring(0,9); net user lola $cl /add|Out-Null; net localgroup Administrators lola /add|Out-Null; $SID=(New-Object Security.Principal.NTAccount('lola')).Translate([Security.Principal.SecurityIdentifier]).Value
[IO.File]::WriteAllText('C:\Users\Public\nivel.txt',''); icacls C:\Users\Public /grant 'Everyone:(OI)(CI)M'|Out-Null; New-Item -ItemType Directory -Force C:\lab|Out-Null; icacls C:\lab /grant 'Everyone:(OI)(CI)M'|Out-Null; $T='C:\lab'
$cr=New-Object Management.Automation.PSCredential("$env:COMPUTERNAME\lola",(ConvertTo-SecureString $cl -AsPlainText -Force)); function Med($cmd){ $f="$T\m.ps1"; [IO.File]::WriteAllText($f,$cmd); $p=Start-Process powershell.exe -Credential $cr -WorkingDirectory C:\lab -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File $f"; [void]$p.WaitForExit(40000); Start-Sleep 5; "   salida: $($p.ExitCode)" }
function Caso($n,$cmd){ Remove-Item C:\Users\Public\nivel.txt -EA SilentlyContinue; "== $n"; Med ('$ad=(New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole(544); [IO.File]::AppendAllText("C:\Users\Public\nivel.txt","quien abre admin=$ad`r`n"); try{ '+$cmd+' }catch{ [IO.File]::AppendAllText("C:\Users\Public\nivel.txt","ERROR "+$_.Exception.GetBaseException().Message+"`r`n") }'); if(Test-Path C:\Users\Public\nivel.txt){Get-Content C:\Users\Public\nivel.txt}; Get-Process javaw,sicarlauch -EA SilentlyContinue|Stop-Process -Force }
$cp='$i=New-Object Diagnostics.ProcessStartInfo("'+$S+'\sicarlauch.exe");$i.UseShellExecute=$false;[void][Diagnostics.Process]::Start($i)'; $sh='Start-Process "'+$S+'\sicarlauch.exe"'
$fl='rundll32.exe apphelp.dll,ShimFlushCache'
Caso 'sin marca' $sh
New-Item "HKLM:\$L" -Force -EA SilentlyContinue|Out-Null; foreach($e in 'sicarlauch.exe','jre8\bin\javaw.exe'){ foreach($h in "HKLM:\$L"){ New-ItemProperty $h -Name "$S\$e" -Value '~ RUNASADMIN' -Force|Out-Null } }; cmd /c $fl; Start-Sleep 2
$hk='New-Item "HKCU:\'+$L+'" -Force -EA SilentlyContinue|Out-Null; foreach($e in "sicarlauch.exe","jre8\bin\javaw.exe"){ New-ItemProperty "HKCU:\'+$L+'" -Name ("'+$S+'\"+$e) -Value "~ VAL" -Force|Out-Null }'
Caso 'HKLM admin con cache limpio' $sh; Caso 'HKLM admin + entorno' ('$env:__COMPAT_LAYER="RunAsInvoker"; '+$sh); Med ($hk.Replace('VAL','RUNASINVOKER')); cmd /c $fl; Caso 'HKLM admin + HKCU invoker' $sh
foreach($e in 'sicarlauch.exe','jre8\bin\javaw.exe'){ Remove-ItemProperty "HKLM:\$L" -Name "$S\$e" }; Med ($hk.Replace('VAL','RUNASADMIN')); cmd /c $fl
# manifiesto que exige administrador
Remove-Item "$S\sicarlauch.exe" -Force; [IO.File]::WriteAllText("$T\a.cs",$cs); [IO.File]::WriteAllText("$T\a.manifest",'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0"><assemblyIdentity version="1.0.0.0" name="a"/><trustInfo xmlns="urn:schemas-microsoft-com:asm.v2"><security><requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3"><requestedExecutionLevel level="requireAdministrator" uiAccess="false"/></requestedPrivileges></security></trustInfo></assembly>')
& "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /win32manifest:"$T\a.manifest" /r:System.Windows.Forms.dll /r:System.Drawing.dll /out:"$S\sicarlauch.exe" "$T\a.cs"
Med ($hk.Replace('New-ItemProperty','Remove-ItemProperty').Replace(' -Value "~ VAL"','').Replace(' -Force|Out-Null }',' -EA SilentlyContinue }')); Caso 'manifiesto admin' $sh; Caso 'manifiesto admin + entorno' ('$env:__COMPAT_LAYER="RunAsInvoker"; '+$sh); Med ($hk.Replace('VAL','RUNASINVOKER')); cmd /c $fl; Caso 'manifiesto admin + HKCU invoker' $sh
exit 0
