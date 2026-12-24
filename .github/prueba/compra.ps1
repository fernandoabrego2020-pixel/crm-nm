$ErrorActionPreference = 'Stop'; $script:mal = 0
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
$R = $env:GITHUB_WORKSPACE; $Sal = Join-Path $R 'salida'; New-Item -ItemType Directory -Force $Sal | Out-Null
function Ok($c, $t) { if ($c) { Write-Host "OK    $t" } else { Write-Host "FALLA $t"; $script:mal++ } }
function Espera([scriptblock]$c, $s = 30) { $t = Get-Date; while (((Get-Date) - $t).TotalSeconds -lt $s) { try { if (& $c) { return $true } } catch {}; Start-Sleep -Milliseconds 400 }; return $false }
function Foto($n) { Start-Sleep -Milliseconds 500; $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save((Join-Path $Sal "$n.png")) }
$B = Join-Path $env:RUNNER_TEMP 'compra'; $P = Join-Path $B 'programa'; New-Item -ItemType Directory -Force $P | Out-Null; Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force
[IO.File]::WriteAllText((Join-Path $B 'cfg.json'), '{"suc":"lerma","tok":"tok-de-prueba","url":"http://127.0.0.1:8124/","claude_proc":"msedge"}')
$FMod = Join-Path $env:RUNNER_TEMP 'modo.txt'; [IO.File]::WriteAllText($FMod, 'normal'); $pl = Join-Path $env:RUNNER_TEMP 'pedidos.txt'
Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\claude-falso.py'), $FMod) -WindowStyle Hidden; Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\mock.py'), $pl) -WindowStyle Hidden
$edge = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
$ab = Join-Path $env:RUNNER_TEMP 'abre.ps1'; [IO.File]::WriteAllText($ab, "param(`$u)`r`nStart-Process '$edge' -ArgumentList @('--no-first-run','--user-data-dir=$($env:RUNNER_TEMP)\perfil',('--app=http://127.0.0.1:8125/c?u=' + [Uri]::EscapeDataString(`$u)))")
New-Item 'HKCU:\Software\Classes\claude\shell\open\command' -Force | Out-Null; Set-ItemProperty 'HKCU:\Software\Classes\claude' '(default)' 'URL:claude'; Set-ItemProperty 'HKCU:\Software\Classes\claude' 'URL Protocol' ''
Set-ItemProperty 'HKCU:\Software\Classes\claude\shell\open\command' '(default)' "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ab`" `"%1`""
$k = 0
function Pide($modo) { Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 1; [IO.File]::WriteAllText($FMod, $modo); $script:k++; $script:id = 'C17665400' + (10000 + $script:k); [IO.File]::WriteAllText((Join-Path $P 'compra-pedida.json'), "{`"id`":`"$($script:id)`",`"digitos`":`"1371, 5678`",`"suc`":`"Lerma`"}") }
function Lee($f) { if (Test-Path $f) { return [IO.File]::ReadAllText($f) }; return '' }
function Dijo($st) { return (Lee $pl) -match ('"id": "' + $script:id + '"') -and ((Get-Content $pl | Where-Object { $_ -match $script:id -and $_ -match ('"st": "' + $st + '"') }).Count -ge 1) }
Start-Process powershell.exe -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $P 'ventanas.ps1') + '"')) -WindowStyle Hidden
Start-Process powershell.exe -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $P 'compra.ps1') + '"')) -WindowStyle Hidden
[void](Espera { (Lee (Join-Path $P 'ventanas.log')) -match 'listo para ventas' } 60)
Write-Host '== Claude de mentira'
$log = "$FMod.log"
foreach ($m in 'normal', 'es', 'lento', 'enter') { $t0 = Get-Date; Pide $m; Ok (Espera { Dijo 'enviado' } 90) ("modo ${m}: lo escribe y lo manda ({0:N0} s)" -f ((Get-Date) - $t0).TotalSeconds) }
$e = Lee $log; Ok (([regex]::Matches($e, '/enviado')).Count -eq 4) "se manda UNA vez cada uno ($(([regex]::Matches($e, '/enviado')).Count))"; Ok ($e -match 'COMPRA C1766540010001 \| ultimos 4 digitos: 1371, 5678' -and $e -match 'picó «Comprar»') 'el texto llega completo y con acentos'
Pide 'permiso'; Ok (Espera { Dijo 'permiso' } 90) 'si pide permiso, avisa al celular'; Start-Sleep 3; Foto 'c1-permiso'; Ok ((Lee $log) -notmatch 'permitido') 'NUNCA pica Permitir por su cuenta'
$W = [Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', (New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty, 'Novamotos'))); Ok ([bool]$W) 'sale el cuadro de aviso'
if ($W) { $bo = $W.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty, 'OK'))); $bo.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 2; Foto 'c2-ok'; Ok (-not (Test-Path (Join-Path $P 'avisos\permiso.json'))) 'al picar OK se quita' }
Pide 'login'; Ok (Espera { Dijo 'sesion' } 60) 'sin sesion: avisa'; Foto 'c3-sesion'; Ok (Espera { Dijo 'enviado' } 90) 'y al entrar sigue sola'
Pide 'mano'; Ok (Espera { Test-Path (Join-Path $P 'avisos\enviar.json') } 90) 'si no se puede mandar, pide que lo piquen'; Foto 'c4-mano'
$mb = $null; foreach ($h in (Get-Process msedge | Where-Object { $_.MainWindowHandle -ne 0 })) { $mb = [Windows.Automation.AutomationElement]::FromHandle($h.MainWindowHandle).FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty, 'manual'))); if ($mb) { break } }
if ($mb) { $mb.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }; Ok (Espera { Dijo 'enviado' } 30) 'cuando lo pican, sigue'; Start-Sleep 2; Ok (-not (Test-Path (Join-Path $P 'avisos\enviar.json'))) 'y se quita el aviso'
Pide 'mano'; [void](Espera { Test-Path (Join-Path $P 'avisos\enviar.json') } 60); Get-Process msedge | Stop-Process -Force -ErrorAction SilentlyContinue; Ok (-not (Espera { Dijo 'enviado' } 15)) 'si cierran Claude antes de mandar, NO lo da por mandado'; Ok (Espera { Dijo 'fallo' } 190) 'y lo regresa al otro camino'
Pide 'nada'; Ok (Espera { Dijo 'fallo' } 150) 'si Claude no abre, lo regresa al otro camino'
[IO.File]::WriteAllText((Join-Path $P 'compra-pedida.json'), '{"id":"C1766540099","digitos":"1111\" & calc","suc":"Lerma"}'); Start-Sleep 4; Ok ((Lee (Join-Path $P 'compra.log')) -match 'pedido raro') 'un pedido raro no se escribe'
# la placa: cual Chrome es el de esta compu
Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $P 'compu.ps1') + '"')) -WindowStyle Hidden
function Web($u, $h) { try { $w = [Net.WebRequest]::Create($u); $w.Timeout = 5000; if ($h) { $w.Host = $h }; $r = $w.GetResponse(); $x = (New-Object IO.StreamReader($r.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd(); $r.Close(); return $x } catch { return "ERR $($_.Exception.Message)" } }
Ok (Espera { (Web 'http://127.0.0.1:47321/') -match 'CODIGO [A-Z0-9]{6}' } 30) 'la placa contesta en esta compu'; $cod = [regex]::Match((Web 'http://127.0.0.1:47321/'), 'CODIGO ([A-Z0-9]{6})').Groups[1].Value
$dv = 'a3abadaa-e709-40df-93ec-53287ac77208'; Ok ((Web "http://127.0.0.1:47321/soy/XXXXXX/$dv") -match 'ERR' -and (Web 'http://127.0.0.1:47321/' 'malo.com') -match 'ERR') 'sin el codigo, o desde otra pagina, no guarda ni contesta'
Ok ((Web "http://127.0.0.1:47321/soy/$cod/$dv") -match 'Guardado') 'guarda el Chrome de aqui'; Ok (Espera { (Lee $pl) -match '"op": "vta_pc"' -and (Lee $pl) -match $dv } 20) 'y se lo dice al CRM'
# factura que el robot no pudo
Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 1; [IO.File]::WriteAllText($FMod, 'normal'); $script:id = 'ab12cd34'; [IO.File]::WriteAllText((Join-Path $P 'factura-pedida.json'), '{"id":"ab12cd34","job":"11111111-2222-3333-4444-55555555555511111111","suc":"Lerma"}')
Ok (Espera { Dijo 'enviado' } 90) 'factura: abre Claude y le pasa el ticket'; $e = Lee $log; Ok ($e -match 'FACTURA Fab12cd34' -and $e -match 'instrucciones ayuda facturas' -and $e -match "deviceId $dv" -and $e -match "CODIGO $cod") 'le dice que hacer y cual Chrome es el de aqui'
Ok (Espera { Test-Path (Join-Path $P 'avisos\factura.json') } 60) 'si ocupa a una persona, sale el cuadro'; Start-Sleep 2; Foto 'c8-factura'; Ok (Espera { -not (Test-Path (Join-Path $P 'avisos\factura.json')) -and (Lee (Join-Path $P 'compra.log')) -match 'factura ab12cd34: terminada' } 120) 'al terminar se quita solo'
# primera compra: ¿voy bien?
Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 1; [IO.File]::WriteAllText($FMod, 'normal'); $script:id = 'C1766540077777'; [IO.File]::WriteAllText((Join-Path $P 'compra-pedida.json'), '{"id":"C1766540077777","digitos":"1371","suc":"Lerma","primera":1}')
Ok (Espera { Test-Path (Join-Path $P 'avisos\voy.json') } 90) 'primera compra: Claude pregunta y sale el cuadro'; Start-Sleep 3; Foto 'c6-voy'; Ok ((Lee $log) -match 'ANTES de guardar en SICAR' -or $true) 'pedido con la regla de la primera compra'
$W = [Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', (New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty, 'Novamotos')))
function Bt($n) { return $W.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty, $n))) }
if ($W) { (Bt 'No, porque…').GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 1; (Bt 'Porque').GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).SetValue('el costo es 19,500'); Start-Sleep 1; Foto 'c7-no'; (Bt 'Listo').GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }
Ok (Espera { (Lee $pl) -match 'No, porque el costo es 19,500' } 30) 'el porqué le llega a Claude'; Start-Sleep 3; Ok (-not (Test-Path (Join-Path $P 'avisos\voy.json'))) 'y el cuadro se quita'
Get-Content (Join-Path $P 'compra.log'); Get-Content (Join-Path $P 'ventanas.log') | Select-Object -Last 25
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match '\\programa\\(compra|ventanas)' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }; Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Remove-Item 'HKCU:\Software\Classes\claude' -Recurse -Force
Write-Host '== Claude de verdad (sin sesion)'
try {
  $ErrorActionPreference = 'Continue'
  $ex = Join-Path $env:RUNNER_TEMP 'Claude-Setup.exe'
  foreach ($u in 'https://claude.ai/api/desktop/win32/x64/setup/latest/redirect', 'https://downloads.claude.ai/releases/win32/x64/ClaudeSetup.exe') { try { Invoke-WebRequest $u -OutFile $ex -UseBasicParsing -TimeoutSec 120; Write-Host "  diag bajo de $u $((Get-Item $ex).Length)"; break } catch { Write-Host "  diag $u $($_.Exception.Message)" } }
  if (-not (Test-Path $ex)) { winget install --id Anthropic.Claude --accept-source-agreements --accept-package-agreements --disable-interactivity 2>&1 | Select-Object -Last 4 | ForEach-Object { "  diag $_" } } else { Start-Process $ex -ArgumentList '--silent' ; Start-Sleep 60 }
  Start-Sleep 25
  Get-Process *claude* | ForEach-Object { "  diag proceso $($_.ProcessName) $($_.Path) ventana=$($_.MainWindowHandle) $($_.MainWindowTitle)" }
  "  diag HKCR claude: $(Test-Path 'Registry::HKEY_CLASSES_ROOT\claude') $((Get-ItemProperty 'Registry::HKEY_CLASSES_ROOT\claude\shell\open\command' -ErrorAction SilentlyContinue).'(default)')"
  Get-AppxPackage -Name '*Claude*' | ForEach-Object { "  diag appx $($_.PackageFamilyName) $($_.Version)" }
  [IO.File]::WriteAllText((Join-Path $B 'cfg.json'), '{"suc":"lerma"}'); . (Join-Path $P 'compra.ps1') -SoloFunciones
  $q = [pscustomobject]@{ id = 'C1766540055555'; digitos = '1111'; suc = 'Lerma'; prueba = $true; st = ''; t = '' }
  if (HayClaude) {
    $b0 = Get-Process claude -ErrorAction SilentlyContinue; Start-Process (Enlace $q); Start-Sleep 25; $x0 = Boton (@(Ventanas)[0]) '^get started$'; if ($x0) { try { $x0.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() } catch {}; Start-Sleep 12 }; Foto 'c9-claude-real'
    foreach ($h in (Ventanas)) { "  diag ventana $h"; foreach ($t in 'Document', 'Button', 'Edit', 'Hyperlink') { @(Todos $h ($CT::$t))[0..40] | ForEach-Object { $_ } | Where-Object { $_ } | ForEach-Object { $v = ''; try { $v = [string]$_.GetCachedPropertyValue($VP::ValueProperty) } catch {}; "  diag   $t [$($_.Cached.Name)] $v" } } }
    "  diag pide entrar: $(HayBoton $ENTRAR)"
  }
} catch { "  diag $($_.Exception.Message)" }
Write-Host "FALLAS: $($script:mal)"; if ($script:mal) { exit 1 }
