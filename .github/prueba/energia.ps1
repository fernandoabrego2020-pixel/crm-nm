# Quitar «Suspender» y dejar el boton fisico en hibernar: la parte de administrador y el cuadro que pide el permiso
$ErrorActionPreference='Continue'; $script:mal=0; function Ok($c,$t){ if($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
$env:NM_FINGE='1'; $env:NM_SINPAUSA='1'; $Bs=Join-Path $env:LOCALAPPDATA 'NovamotosImprimir'; New-Item -ItemType Directory -Force $Bs|Out-Null; Copy-Item (Join-Path $env:GITHUB_WORKSPACE 'programa') $Bs -Recurse -Force; $P=Join-Path $Bs 'programa'; $E=Join-Path $P 'equipo.ps1'; $yo=[Security.Principal.WindowsIdentity]::GetCurrent()
$MX='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'; $PM='HKLM:\SOFTWARE\Microsoft\PolicyManager\default\Start'; function V($k,$n){ (Get-ItemProperty $k -EA SilentlyContinue).$n }
function Boton { $x=[regex]::Matches((powercfg /qh SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION|Out-String),'0x[0-9a-f]{8}'); if($x.Count -ge 2){$x[$x.Count-2].Value} }
function Admin($q){ & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $E -Admin @q -Rol gerente -Sid $yo.User.Value -Usuario $yo.Name | Out-Null }
Write-Host "   antes: boton $(Boton)"; Admin @('-Energia')
Ok ((V $MX 'ShowSleepOption') -eq 0 -and (V "$PM\HideSleep" 'value') -eq 1) 'Suspender quitado'; Ok ((V "$PM\HideShutDown" 'value') -eq 1 -and (V $MX 'ShowHibernateOption') -eq 1) 'Apagar quitado y Hibernar visible'; Ok ((Boton) -eq '0x00000002') "boton fisico hiberna ($(Boton))"
Ok ([IO.File]::ReadAllText("$Bs\energia.txt") -match '^2\|2\|0\|1') "queda apuntado: $([IO.File]::ReadAllText("$Bs\energia.txt"))"; Ok (-not (Test-Path "$Bs\anclado.txt")) 'con -Energia no toca la barra'; Ok ([bool](Get-ScheduledTask 'Novamotos - prende' -EA SilentlyContinue)) 'deja el horario'
Admin @('-Quitar'); Ok ($null -eq (V $MX 'ShowSleepOption') -and (V "$PM\HideSleep" 'value') -eq 0 -and -not (Test-Path "$Bs\energia.txt")) 'se puede regresar todo'
Write-Host '== el cuadro'; Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes; $AE=[Windows.Automation.AutomationElement]
function Bot($n){ foreach($w in $AE::RootElement.FindAll('Children',[Windows.Automation.Condition]::TrueCondition)){ try{ $b=$w.FindFirst('Descendants',(New-Object Windows.Automation.PropertyCondition($AE::NameProperty,$n))); if($b){return $b} }catch{} } }
function Pica($n,$s=60){ $t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt $s){ $b=Bot $n; if($b){ try{ $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); return $true }catch{} }; Start-Sleep -Milliseconds 400 }; return $false }
function Hasta($s,[scriptblock]$que){ $t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt $s){ if(& $que){return $true}; Start-Sleep -Milliseconds 400 }; return $false }
[IO.File]::WriteAllText("$Bs\cfg.json",'{"suc":"lerma","tok":"tttttttttttttttttttttttttttttttttttttttt","url":"http://127.0.0.1:9/"}'); [IO.File]::WriteAllText("$Bs\anclado.txt",'si'); $env:NM_ENERGIA='1'
function Prende { Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile -Sta -ExecutionPolicy Bypass -File `"$P\ventanas.ps1`"" }
$v=Prende; Ok (Hasta 60 { [bool](Bot 'Falta un permiso de Windows') }) 'sale el cuadro'; Start-Sleep 1
Add-Type -AssemblyName System.Windows.Forms,System.Drawing; try{ $b=[Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object Drawing.Bitmap $b.Width,$b.Height; $g=[Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0,0,0,0,$i.Size); New-Item -ItemType Directory -Force "$env:GITHUB_WORKSPACE\salida"|Out-Null; $i.Save("$env:GITHUB_WORKSPACE\salida\energia.png") }catch{}
Ok (-not (Bot 'No puedo')) 'ya no trae No puedo'; Ok ($null -eq (V $MX 'ShowSleepOption')) 'todavia no cambia nada'
# lo cierran sin leer: 3 veces, y cada vez regresa solo
for($k=1;$k -le 3;$k++){ $f="$P\avisos\energia.json"; Remove-Item $f -Force -EA SilentlyContinue; Ok (Hasta 15 { -not (Bot 'Falta un permiso de Windows') }) "cerrado $k"; Ok (Hasta 40 { [bool](Bot 'Falta un permiso de Windows') }) "vuelve a salir $k" }
# lo reinician: sigue saliendo
Stop-Process -Id $v.Id -Force; $v=Prende; Ok (Hasta 60 { [bool](Bot 'Falta un permiso de Windows') }) 'reinician la compu y vuelve a salir'
Start-Sleep 2; Ok (Pica 'Listo') 'Listo'; Ok (Hasta 60 { (Test-Path "$Bs\energia.txt") }) 'corre la parte de administrador'; Ok (Hasta 20 { (V $MX 'ShowSleepOption') -eq 0 -and (Boton) -eq '0x00000002' }) 'Suspender quitado y boton en hibernar'
Start-Sleep 14; Ok (-not (Bot 'Falta un permiso de Windows')) 'ya con el Si, deja de salir'
Stop-Process -Id $v.Id -Force; [IO.File]::WriteAllText("$P\energia-visto.txt",'2026-01-01|1'); $v=Prende; Start-Sleep 15; Ok (-not (Bot 'Falta un permiso de Windows')) 'ya hecho: no vuelve a pedir'; Ok (-not $v.HasExited) 'el programa sigue vivo'; Stop-Process -Id $v.Id -Force
Get-Content "$Bs\registro.txt","$P\ventanas.log" -Encoding UTF8 -EA SilentlyContinue | Select-String 'energia|ERROR' | ForEach-Object { Write-Host "   $_" }
Write-Host "FALLAS: $($script:mal)"; exit $script:mal
