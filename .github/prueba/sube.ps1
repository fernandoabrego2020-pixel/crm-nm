$ErrorActionPreference='Continue'; $L='C:\lab'; New-Item -ItemType Directory -Force $L,salida|Out-Null; icacls $L /grant 'Everyone:(OI)(CI)M'|Out-Null; $lg="$L\r.txt"; ''|Set-Content $lg
$k=Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System; "UAC $($k.EnableLUA)/$($k.ConsentPromptBehaviorAdmin) $([Environment]::OSVersion.Version)"
$cl='Zz9!'+[guid]::NewGuid().ToString('N').Substring(0,9); net user lola $cl /add|Out-Null; net localgroup Administrators lola /add|Out-Null; net localgroup 'Remote Desktop Users' lola /add|Out-Null
$ProgressPreference='SilentlyContinue'; try { Invoke-WebRequest 'https://claude.ai/api/desktop/win32/x64/msix/latest/redirect' -OutFile "$L\c.msix" -UseBasicParsing; "msix $([int]((Get-Item $L\c.msix).Length/1MB)) MB" } catch { "no bajo: $($_.Exception.Message)" }
try { Add-AppxProvisionedPackage -Online -PackagePath "$L\c.msix" -SkipLicense|Out-Null; 'provisto' } catch { "provision: $($_.Exception.Message)" }
Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 0; Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' UserAuthentication 0; Enable-NetFirewallRule -DisplayGroup 'Remote Desktop' -EA SilentlyContinue; Start-Service TermService
New-Item 'HKCU:\Software\Microsoft\Terminal Server Client' -Force|Out-Null; Set-ItemProperty 'HKCU:\Software\Microsoft\Terminal Server Client' AuthenticationLevelOverride 0 -Type DWord
New-Item 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE' -Force|Out-Null; Set-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OOBE' DisablePrivacyExperience 1 -Type DWord
cmdkey /generic:TERMSRV/127.0.0.2 /user:lola /pass:$cl|Out-Null; Start-Process mstsc.exe '/v:127.0.0.2 /w:1024 /h:700'
for($i=0;$i -lt 60;$i++){ Start-Sleep 3; $e=Get-Process explorer -IncludeUserName -EA SilentlyContinue|Where-Object{$_.UserName -like '*lola'}; if($e){break} }; "sesion de lola: $([bool]$e) a los $($i*3) s"; Start-Sleep 25
Add-Type -AssemblyName System.Windows.Forms,System.Drawing; function Foto($n){ $b=[Windows.Forms.SystemInformation]::VirtualScreen; $i=New-Object Drawing.Bitmap $b.Width,$b.Height; $g=[Drawing.Graphics]::FromImage($i); $g.CopyFromScreen($b.Location,[Drawing.Point]::Empty,$b.Size); $i.Save("$PWD\salida\$n.png") }; Foto 's0'
$niv=@'
using System;using System.Runtime.InteropServices;using System.Text;
public static class Nv{[DllImport("kernel32.dll")]static extern IntPtr OpenProcess(uint a,bool i,int p);[DllImport("advapi32.dll")]static extern bool OpenProcessToken(IntPtr h,uint a,out IntPtr t);[DllImport("advapi32.dll")]static extern bool GetTokenInformation(IntPtr t,int c,out int v,int n,out int r);[DllImport("kernel32.dll",CharSet=CharSet.Unicode)]static extern int GetPackageFamilyName(IntPtr h,ref int n,StringBuilder s);
public static string De(int p){var h=OpenProcess(0x1000,false,p);if(h==IntPtr.Zero)return "?";IntPtr t;int v=-1,r;if(OpenProcessToken(h,8,out t))GetTokenInformation(t,20,out v,4,out r);int n=300;var s=new StringBuilder(300);var e=GetPackageFamilyName(h,ref n,s);return "alto="+v+" paquete="+(e==0?s.ToString():"no");}}
'@; Add-Type -TypeDefinition $niv
function EnLola($n,$cmd,$rl){ $f="$L\t-$n.ps1"; [IO.File]::WriteAllText($f,"function A(`$x){ [IO.File]::AppendAllText('$lg',`"  $n`: `$x``r``n`") }`r`n`$p=@(Get-AppxPackage '*Claude*')[0]; `$ex=`$null; if(`$p){ [xml]`$m=[IO.File]::ReadAllText((Join-Path `$p.InstallLocation 'AppxManifest.xml')); `$ap=@(`$m.Package.Applications.Application)[0]; `$ai=`$p.PackageFamilyName+'!'+`$ap.Id; `$ex=Join-Path `$p.InstallLocation `$ap.Executable }`r`ntry{ $cmd; A 'orden dada' }catch{ A ('ERROR '+`$_.Exception.GetBaseException().Message) }",(New-Object Text.UTF8Encoding $true))
  Register-ScheduledTask -TaskName "lab$n" -Action (New-ScheduledTaskAction -Execute powershell.exe -Argument "-NoProfile -ExecutionPolicy Bypass -File $f") -Principal (New-ScheduledTaskPrincipal -UserId "$env:COMPUTERNAME\lola" -LogonType Interactive -RunLevel $rl) -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries) -Force|Out-Null; Start-ScheduledTask "lab$n"; Start-Sleep 4 }
function Ve($n){ Start-Sleep 14; $x=@(Get-Process claude -EA SilentlyContinue); "== $n : $($x.Count) procesos: $(($x|ForEach-Object{[Nv]::De($_.Id)}|Group-Object|ForEach-Object{"$($_.Count)x[$($_.Name)]"}) -join '; ')"; Foto $n }
function Mata { Get-Process claude -EA SilentlyContinue|Stop-Process -Force -EA SilentlyContinue; Start-Sleep 3 }
EnLola 'info' 'A ("paquete "+$p.PackageFullName+" exe "+$ap.Executable+" id "+$ap.Id); A ("caps "+(($m.Package.Capabilities.ChildNodes|ForEach-Object{$_.Name}) -join ",")); A ("ext "+(($ap.Extensions.ChildNodes|ForEach-Object{$_.Category}) -join ","))' 'Limited'
Mata; EnLola 'normal' 'Start-Process explorer.exe "shell:AppsFolder\$ai"' 'Limited'; Ve 'normal'
Mata; EnLola 'ruta' 'Start-Process $ex' 'Highest'; Ve 'ruta'
Mata; EnLola 'verbo' 'Start-Process "shell:AppsFolder\$ai" -Verb RunAs' 'Highest'; Ve 'verbo'
Mata; EnLola 'paquete' 'Invoke-CommandInDesktopPackage -PackageFamilyName $p.PackageFamilyName -AppId $ap.Id -Command $ex -PreventBreakaway' 'Highest'; Ve 'paquete'
EnLola 'enlace' 'Start-Process "claude://claude.ai/new?q=hola"' 'Limited'; Ve 'enlace'
Mata; EnLola 'solo' 'Invoke-CommandInDesktopPackage -PackageFamilyName $p.PackageFamilyName -AppId $ap.Id -Command $ex' 'Highest'; Ve 'solo'
Mata; EnLola 'verbolim' 'Start-Process "shell:AppsFolder\$ai" -Verb RunAs' 'Limited'; Ve 'verbolim'
Get-Content $lg; exit 0
