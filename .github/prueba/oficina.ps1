$ErrorActionPreference='Stop'; $script:mal=0
function Ok($c,$t){ if($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
function Hasta([scriptblock]$c,$s=40){ $t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt $s){ try{ if(& $c){return $true} }catch{}; Start-Sleep -Milliseconds 400 }; return $false }
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Windows.Forms,System.Drawing
$AE=[Windows.Automation.AutomationElement]; $R=$env:GITHUB_WORKSPACE; $T=$env:RUNNER_TEMP; $B=Join-Path $T 'ofi'; $P=Join-Path $B 'programa'; New-Item -ItemType Directory -Force $P|Out-Null; Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force; Copy-Item (Join-Path $P 'agente.ps1') (Join-Path $B 'agente.ps1')
$Sal=Join-Path $R 'salida'; New-Item -ItemType Directory -Force $Sal|Out-Null
$L=Join-Path $T 'ofi.log'; $E=Join-Path $T 'ofi-estado.json'; [IO.File]::WriteAllText($E,'{"aprobada":0,"m":null}')
$py=Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\oficina.py'),$L,$E,$R) -WindowStyle Hidden -PassThru; Start-Sleep 2
[IO.File]::WriteAllText((Join-Path $B 'cfg.json'),'{"prueba":true,"suc":"lerma","rol":"gerente","puerto":47399,"url":"http://127.0.0.1:8126/","pagina":"http://127.0.0.1:8126/crm-nm/"}'); [IO.File]::WriteAllText((Join-Path $P 'consejos-vistos.txt'),(Get-Date).ToString('yyyy-MM-dd')+"|x`r`n")
function Lg { if(Test-Path $L){[IO.File]::ReadAllText($L)}else{''} }
function Ven($n){ $AE::RootElement.FindFirst('Children',(New-Object Windows.Automation.PropertyCondition($AE::NameProperty,$n))) }
function El($v,$n){ $v.FindFirst('Descendants',(New-Object Windows.Automation.PropertyCondition($AE::NameProperty,$n))) }
function Pica($v,$n){ (El $v $n).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 700 }
function Foto($n){ $b=[Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object Drawing.Bitmap $b.Width,$b.Height; $g=[Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0,0,0,0,$i.Size); $i.Save((Join-Path $Sal "$n.png")) }
$ag=Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $B 'agente.ps1')) -WindowStyle Hidden -PassThru
Ok (Hasta { (Lg) -match 'pnd_pide' } 60) 'pide conectarse sola'; Start-Sleep 3; Ok (-not (Test-Path (Join-Path $B 'oficina.txt'))) 'sin aprobar no tiene llave'
[IO.File]::WriteAllText($E,'{"aprobada":1,"m":null}'); Ok (Hasta { Test-Path (Join-Path $B 'oficina.txt') } 90) 'al aprobarla queda conectada'; Ok (Hasta { (Lg) -match '"op": "pnd_aqui"' } 60) 'avisa su version'; Ok (@([regex]::Matches((Lg),'"op": "pnd_pide"')).Count -eq 1) 'pidio una sola vez'
[IO.File]::WriteAllText($E,'{"aprobada":1,"m":{"id":"m1798300000000","x":"Hola, este es un mensaje de prueba para ver como se lee en la compu. Lleva dos renglones y una pregunta: ¿se entiende bien?"}}')
Ok (Hasta { [bool](Ven 'Mensaje de Ana') } 90) 'sale el cuadro'; Start-Sleep 1; Foto '1-mensaje'; Ok (Hasta { (Lg) -match 'pnd_ofi_visto' } 20) 'avisa que lo vio'
$v=Ven 'Mensaje de Ana'; Pica $v 'Luego'; Start-Sleep 5; Ok (-not (Ven 'Mensaje de Ana')) 'Luego: se quita'; [IO.File]::WriteAllText((Join-Path $P 'mensaje-luego.txt'),(Get-Date).AddMinutes(-1).ToString('s')); Ok (Hasta { [bool](Ven 'Mensaje de Ana') } 15) 'y regresa a la hora'
$v=Ven 'Mensaje de Ana'; Pica $v 'Responder'; $v=Ven 'Mensaje de Ana'; Ok (-not (El $v 'Enviar').Current.IsEnabled) 'vacia no se puede enviar'; [Windows.Forms.SendKeys]::SendWait('respuesta de ejemplo'); Start-Sleep 1; Foto '2-respuesta'; Ok ((El $v 'Enviar').Current.IsEnabled) 'ya se puede escribir sin picar nada mas'
Pica $v 'Enviar'; Ok (Hasta { (Lg) -match 'pnd_ofi_resp' } 20) 'la respuesta sale'; Ok ((Lg) -match 'respuesta de ejemplo') 'y completa'; Start-Sleep 6; Ok (-not (Ven 'Mensaje de Ana')) 'ya no vuelve a salir'; Ok (@([regex]::Matches((Lg),'pnd_ofi_resp')).Count -eq 1) 'una sola respuesta'; Ok (@([regex]::Matches((Lg),'pnd_ofi_visto')).Count -eq 1) 'un solo visto'
$rg=[IO.File]::ReadAllText((Join-Path $B 'registro.txt'))+[IO.File]::ReadAllText((Join-Path $P 'ventanas.log')); Ok ($rg -notmatch 'renglones|de ejemplo') 'el registro no guarda el mensaje ni la respuesta'; $rg -split "`n" | Select-String 'oficina|mensaje|ERROR|error' | ForEach-Object { "  $_" }
Stop-Process -Id $ag.Id,$py.Id -Force -EA SilentlyContinue; Write-Host "FALLAS: $($script:mal)"; exit $script:mal
