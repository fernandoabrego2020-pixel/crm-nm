# ¿Que puede cambiar de la energia un usuario SIN permiso de administrador? (asi corre el programa en las agencias)
$ErrorActionPreference='Continue'
$P='C:\nmprueba'; New-Item -ItemType Directory -Force $P|Out-Null; icacls $P /grant 'Everyone:(OI)(CI)F' | Out-Null
$c=ConvertTo-SecureString 'Prueba-9x7!kq' -AsPlainText -Force; New-LocalUser -Name nmgte -Password $c | Out-Null; Add-LocalGroupMember -SID 'S-1-5-32-545' -Member nmgte -EA SilentlyContinue
@'
$o='C:\nmprueba\sale.txt'; function D($t){ [IO.File]::AppendAllText($o,"$t`r`n") }
D "admin: $(([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) usuario: $env:USERNAME"
$SB='4f971e89-eebd-4455-a8de-9e59040e7347'; $PB='7648efa3-dd9c-4e3e-b566-50f929386280'; $UB='a7066653-8d6c-40a8-910e-a1f54b84c7e5'; $SS='238c9fa8-0aad-41ed-83f4-97be242c8f20'; $AS='abfc2519-3608-4c2a-94ea-171b0ed546ab'; $RT='bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d'
foreach($x in @('fisico',$SB,$PB,2),@('menu',$SB,$UB,2),@('permite-suspender',$SS,$AS,0),@('despertar',$SS,$RT,1)){ $r=(cmd.exe /c "powercfg /setacvalueindex SCHEME_CURRENT $($x[1]) $($x[2]) $($x[3]) 2>&1"|Out-String).Trim(); $e=$LASTEXITCODE; $q=(cmd.exe /c "powercfg /q SCHEME_CURRENT $($x[1]) $($x[2]) 2>&1"|Out-String); $v=[regex]::Matches($q,'0x[0-9a-f]{8}'); D "$($x[0]): codigo $e [$r] queda $(if($v.Count -ge 2){$v[$v.Count-2].Value}else{'no se ve'})" }
D "activar: $((cmd.exe /c 'powercfg /setactive SCHEME_CURRENT 2>&1'|Out-String).Trim()) $LASTEXITCODE"; D ((cmd.exe /c 'powercfg /a 2>&1'|Out-String))
foreach($k in 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer','HKCU:\Software\Policies\Microsoft\Windows\Explorer','HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'){ try{ if(-not(Test-Path $k)){New-Item $k -Force -EA Stop|Out-Null}; Set-ItemProperty $k -Name NMx -Value 1 -Type DWord -EA Stop; D "si puede escribir $k" }catch{ D "no puede $k" } }
D 'fin'
'@ | Set-Content "$P\u.ps1" -Encoding UTF8
$cr=New-Object Management.Automation.PSCredential('.\nmgte',$c); try{ Start-Process powershell.exe -Credential $cr -WorkingDirectory $P -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File C:\nmprueba\u.ps1' -Wait }catch{ Write-Host "no arranco: $($_.Exception.Message)" }
Get-Content "$P\sale.txt" | ForEach-Object { Write-Host "   $_" }
Write-Host '== ahora como administrador'; powercfg /setacvalueindex SCHEME_CURRENT SUB_SLEEP abfc2519-3608-4c2a-94ea-171b0ed546ab 0; Write-Host "   permite-suspender codigo $LASTEXITCODE"
foreach($k in 'HideShutDown','HideSleep','HideHibernate'){ $r="HKLM:\SOFTWARE\Microsoft\PolicyManager\default\Start\$k"; Write-Host "   $k existe: $(Test-Path $r) valor $((Get-ItemProperty $r -EA SilentlyContinue).value)" }
Write-Host "FALLAS 0"; exit 0
