$ErrorActionPreference='Stop'; $script:mal=0
function Ok($c,$t){ if($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
function Foto($n){ $b=[Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object Drawing.Bitmap $b.Width,$b.Height; $g=[Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0,0,0,0,$i.Size); New-Item -ItemType Directory -Force "$env:GITHUB_WORKSPACE\salida"|Out-Null; $i.Save("$env:GITHUB_WORKSPACE\salida\$n.png") }
$R=$env:GITHUB_WORKSPACE; $env:NM_FINGE='1'; $Bs=Join-Path $env:LOCALAPPDATA 'NovamotosImprimir'; New-Item -ItemType Directory -Force $Bs|Out-Null; Copy-Item (Join-Path $R 'programa') $Bs -Recurse -Force; $E=Join-Path $Bs 'programa\equipo.ps1'
Get-CimInstance Win32_OperatingSystem|ForEach-Object{"  $($_.Caption) $($_.Version)"}; "  winget: $((Get-Command winget.exe -EA SilentlyContinue).Source)"
Foto 'e0-antes'; $env:NM_SINPAUSA='1'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $E -Rol gerente
$dir=Join-Path ([Environment]::GetFolderPath('Programs')) 'Novamotos'; $l=@(Get-ChildItem $dir -Filter *.lnk); Ok ($l.Count -eq 4) "accesos: $($l.BaseName -join ', ')"
$sh=New-Object -ComObject WScript.Shell; foreach($x in $l){ $k=$sh.CreateShortcut($x.FullName); "  $($x.BaseName): $(Split-Path -Leaf $k.TargetPath) $($k.Arguments) $($k.IconLocation)" }
$g=$sh.CreateShortcut((Join-Path $dir 'Galgo.lnk')); Ok ($g.Arguments -notmatch '--app') 'las financieras abren en el navegador, no como app'; Ok (@($l|Where-Object{-not (Test-Path ($sh.CreateShortcut($_.FullName).IconLocation -replace ',\d+$',''))}).Count -eq 0) 'todos con su icono'
$yo=[Security.Principal.WindowsIdentity]::GetCurrent(); & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $E -Admin -Rol gerente -Sid $yo.User.Value -Usuario $yo.Name
Get-Content (Join-Path $Bs 'barra.xml') -EA SilentlyContinue; Stop-Process -Name explorer -Force; Start-Sleep 6; if(-not (Get-Process explorer -EA SilentlyContinue)){Start-Process explorer.exe}; Start-Sleep 25; Foto 'e1-anclados'
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes; $AE=[Windows.Automation.AutomationElement]; $n=@(); foreach($w in $AE::RootElement.FindAll('Children',[Windows.Automation.Condition]::TrueCondition)){ if($w.Current.ClassName -eq 'Shell_TrayWnd'){ foreach($b in $w.FindAll('Descendants',(New-Object Windows.Automation.PropertyCondition($AE::ControlTypeProperty,[Windows.Automation.ControlType]::Button)))){ $n+=$b.Current.Name } } }; "  barra: $($n -join ' | ')"
foreach($x in 'CRM Novamotos','Maxikash','Galgo','Atrato'){ Ok (@($n|Where-Object{$_ -like "$x*"}).Count -ge 1) "anclado: $x" }
$t1=Get-ScheduledTask 'Novamotos - prende' -EA SilentlyContinue; $t2=Get-ScheduledTask 'Novamotos - apaga' -EA SilentlyContinue
if($t1){ Ok ($t1.Settings.WakeToRun -and $t1.Triggers.Count -eq 2 -and -not $t1.Settings.StartWhenAvailable) "prende: $(@($t1.Triggers|ForEach-Object{$_.StartBoundary.Substring(11,5)}) -join ' y ')"; Ok (-not $t2.Settings.StartWhenAvailable -and -not $t2.Settings.WakeToRun -and $t2.Triggers[0].StartBoundary -match 'T23:00') 'apaga 23:00' } else { Write-Host '  (esta maquina de prueba no puede hibernar)' }
$H=Join-Path $Bs 'programa\horario.ps1'; & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $H -Prende -Prueba; & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $H -Apaga -Prueba; $lg=Get-Content (Join-Path $Bs 'equipo.log') -Encoding UTF8; Ok (($lg -join "`n") -match 'se apaga \(hiberna\)') 'el horario corre'; $lg
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $E -Admin -Rol vendedor -Quitar -Sid $yo.User.Value; Ok (-not (Get-ScheduledTask 'Novamotos - prende' -EA SilentlyContinue)) 'se puede quitar'
Write-Host "FALLAS: $($script:mal)"; if($script:mal){exit 1}
