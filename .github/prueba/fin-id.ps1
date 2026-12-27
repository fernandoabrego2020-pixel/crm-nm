# El ID de Galgo y Atrato, con el navegador de verdad: primero el programa de antes (debe fallar) y luego el de ahora (debe pasar)
$ErrorActionPreference='Stop'; $script:mal=0; $script:antes=0
$R=$env:GITHUB_WORKSPACE; $T=$env:RUNNER_TEMP; $LG=Join-Path $T 'crm.txt'
Add-Content "$env:SystemRoot\System32\drivers\etc\hosts" "`r`n127.0.0.1 www.galgo.com app.atratopago.com crm-falso.test"
Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\fin-id.py'),$LG) -WindowStyle Hidden; Start-Sleep 2
Add-Type 'using System;using System.Text;using System.Runtime.InteropServices;public class Q{[DllImport("user32.dll")]public static extern bool SetForegroundWindow(IntPtr h);[DllImport("user32.dll")]public static extern void keybd_event(byte a,byte b,uint c,UIntPtr d);[DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);public static string T(IntPtr h){var s=new StringBuilder(400);GetWindowText(h,s,400);return s.ToString();}}'
$NAV=@{chrome="$env:ProgramFiles\Google\Chrome\Application\chrome.exe";msedge="${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"}
function Cierra($n){Get-Process $n -EA SilentlyContinue|Stop-Process -Force;Start-Sleep 1}
function Abre($n,$url){ Cierra $n; $pr=Join-Path $T ('perfil'+(Get-Random)); Start-Process $NAV[$n] -ArgumentList @("--user-data-dir=$pr",'--no-first-run','--no-default-browser-check','--new-window',$url); for($i=0;$i -lt 25;$i++){Start-Sleep 1;$w=Get-Process $n -EA SilentlyContinue|Where-Object{$_.MainWindowHandle -ne 0}|Select-Object -Last 1;if($w){break}}; Start-Sleep 2; [Q]::keybd_event(18,0,0,[UIntPtr]::Zero);[void][Q]::SetForegroundWindow($w.MainWindowHandle);[Q]::keybd_event(18,0,2,[UIntPtr]::Zero) }
function Lee{ if(Test-Path $LG){@([IO.File]::ReadAllLines($LG,[Text.Encoding]::UTF8)|ForEach-Object{$_|ConvertFrom-Json})}else{@()} }
function Filas{ @(Lee|Where-Object{$_.req.op -eq 'vta_fin'}|ForEach-Object{$_.req.l}|Where-Object{$_}) }
function Hasta([scriptblock]$c,$s){ $t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt $s){ if(& $c){return $true}; Start-Sleep -Milliseconds 700 }; return [bool](& $c) }
function Ok($c,$t){ if($script:viejo){ if($c){Write-Host "  antes: ya pasaba   $t"}else{Write-Host "  antes: FALLABA     $t";$script:antes++} } elseif($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
$FU=@(@{v=$true;f='.github\prueba\fin-antes.ps1'},@{v=$false;f='programa\financieras.ps1'}); if($env:SOLO_ANTES){$FU=@($FU[0])}
foreach($v in $FU){ $script:viejo=$v.v; $B=Join-Path $T ('fin'+[int]$v.v); New-Item -ItemType Directory -Force (Join-Path $B 'programa')|Out-Null; Copy-Item (Join-Path $R $v.f) (Join-Path $B 'programa\financieras.ps1')
 foreach($n in 'chrome','msedge'){ if(-not (Test-Path $NAV[$n])){Write-Host "sin $n";continue}; if($v.v -and $n -eq 'msedge'){continue}; Write-Host "== $(if($v.v){'ANTES'}else{'AHORA'}) $n $((Get-Item $NAV[$n]).VersionInfo.ProductVersion)"
  foreach($rol in 'gerente','vendedor'){ if($rol -eq 'vendedor' -and ($v.v -or $n -eq 'msedge')){continue}
   $llave=$(if($rol -eq 'gerente'){'"tok":"llave-de-mentira-0123456789012345"'}else{'"rol":"vendedor","tokp":"llave-vendedor-0123456789012345678"'}); [IO.File]::WriteAllText((Join-Path $B 'cfg.json'),"{$llave,`"suc`":`"valle`",`"url`":`"http://crm-falso.test:8181/exec`"}"); Remove-Item $LG,(Join-Path $B 'programa\*.log'),(Join-Path $B 'programa\*.txt'),(Join-Path $B 'programa\*.json') -EA SilentlyContinue
   $m=Start-Process powershell.exe -ArgumentList @('-NoProfile','-Sta','-ExecutionPolicy','Bypass','-File',(Join-Path $B 'programa\financieras.ps1')) -WindowStyle Hidden -PassThru
   if($rol -eq 'gerente'){
    $k=0; foreach($c in @('u1','68900000101','ANA PRUEBA UNO','Galgo, ficha cerrada (el nombre va dentro de un boton)'),@('u2','68900000102','BETO PRUEBA DOS','Galgo, ficha desplegada'),@('u3','68900000103','CARLA PRUEBA TRES','Galgo, nombre en pedazos'),@('u4','68900000104','DELIA PRUEBA CUATRO','Galgo, la pestana dice Seller')){
     Abre $n "http://www.galgo.com:8181/mx/dealer/deals?dealId=$($c[0])"; $x=Hasta {@(Filas|Where-Object{$_.id -eq $c[1] -and $_.nombre -eq $c[2]}).Count} 32; Ok $x "$n $rol`: $($c[3]): $((@(Filas)|Where-Object{$_.id -eq $c[1]}|ForEach-Object{"$($_.id) $($_.nombre) t=$($_.tel) p=$($_.precio)"}) -join ' / ')"; if(-not $x){Write-Host "     al frente: $([Q]::T([Q]::GetForegroundWindow()))"} }
    Abre $n 'http://app.atratopago.com:8181/v3/accounts/register'; $x=Hasta {@(Filas|Where-Object{$_.fin -eq 'ATRATO' -and $_.id -eq '3900201' -and $_.nombre -eq 'FIDEL PRUEBA SEIS' -and $_.tel -eq '7225550201'}).Count} 60; Start-Sleep 25; Ok $x "$n $rol`: Atrato, el numero sale en una pagina y el nombre en otra: $((@(Filas)|Where-Object{$_.fin -eq 'ATRATO'}|ForEach-Object{"[$($_.id)|$($_.nombre)|$($_.tel)]"}) -join ' ')"
    Ok (-not @(Filas|Where-Object{$_.nombre -match 'CONDUCTO|AUTORIZO'}).Count) "$n $rol`: Atrato, un texto legal nunca se toma como nombre"
    Ok (-not @(Filas|Where-Object{("$($_.nombre)$($_.id)$($_.moto)$($_.etapa)") -match 'XXXX0'}).Count) "$n $rol`: nunca la CURP"
   }
   Abre $n 'http://www.galgo.com:8181/mx/dealer/deals'; Start-Sleep 14; Abre $n 'http://www.galgo.com:8181/mx/checkout-dealer/abc/raro'; Start-Sleep 24
   $mu=@(Lee|Where-Object{$_.req.b64 -or $_.req.mu}); $bi=@($mu|Where-Object{$_.host -eq 'crm-falso.test'}); $fu=@(Lee|Where-Object{$_.host -ne 'crm-falso.test'})
   Ok ($bi.Count -ge 1) "$n $rol`: la muestra de una pagina desconocida llega al CRM ($($bi.Count))"; Ok (-not $fu.Count) "$n $rol`: nada se manda a la financiera ($(@($fu|ForEach-Object{"$($_.host) op=$($_.req.op) llave=$([bool]$_.req.impr)"}|Select-Object -Unique) -join ', '))"
   $tx=@($mu|ForEach-Object{[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String([string]$(if($_.req.mu){$_.req.mu}else{$_.req.b64})))}); Ok ($tx.Count -and ($tx -join ' ') -notmatch 'EMILIO|CINCO|DELIA|FIDEL|7225550|689000') "$n $rol`: la muestra va tapada"
   if(-not $v.v){ Ok (($tx -join ' ') -match '99999999999' -and ($tx -join ' ') -match 'dealId') "$n $rol`: la muestra dice donde hay un numero de 11 y el enlace al negocio"; $tx|ForEach-Object{Write-Host "     $($_.Substring(0,[math]::Min(900,$_.Length)))"} }
   Stop-Process -Id $m.Id -Force -EA SilentlyContinue; Cierra $n; Get-ChildItem (Join-Path $B 'programa') -Include '*.log','detalle*' -Recurse|ForEach-Object{Write-Host "  -- $($_.Name)";Get-Content $_.FullName -Encoding UTF8|Select-Object -Last 14|ForEach-Object{"     $_"}}
  } } }
Write-Host "ANTES fallaban: $($script:antes)   FALLAS: $($script:mal)"; if($script:mal){exit 1}
