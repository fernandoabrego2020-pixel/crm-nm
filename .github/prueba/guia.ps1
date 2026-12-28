$ErrorActionPreference = 'Stop'; $script:mal = 0
[IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'), 'x')
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
$R = $env:GITHUB_WORKSPACE; $Sal = Join-Path $R 'salida'; New-Item -ItemType Directory -Force $Sal | Out-Null
function Ok($c, $t) { if ($c) { Write-Host "OK    $t" } else { Write-Host "FALLA $t"; $script:mal++ } }
function Espera([scriptblock]$c, $s = 30) { $t = Get-Date; while (((Get-Date) - $t).TotalSeconds -lt $s) { try { if (& $c) { return $true } } catch {}; Start-Sleep -Milliseconds 400 }; return $false }
function Foto($n) { Start-Sleep -Milliseconds 700; $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save((Join-Path $Sal "$n.png")) }
function Lee($f) { if (Test-Path $f) { return [IO.File]::ReadAllText($f) }; return '' }
$B = Join-Path $env:RUNNER_TEMP 'guia'; $P = Join-Path $B 'programa'; New-Item -ItemType Directory -Force $P | Out-Null; Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force
[IO.File]::WriteAllText((Join-Path $B 'cfg.json'), '{"suc":"lerma","tok":"tok-de-prueba","url":"http://127.0.0.1:8124/","claude_proc":"nadie"}')
New-Item 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Force | Out-Null; Set-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' HideFirstRunExperience 1 -Type DWord
$pl = Join-Path $env:RUNNER_TEMP 'pedidos.txt'; $po = Join-Path $env:RUNNER_TEMP 'portal.txt'
Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\guia-crm.py'), $pl) -WindowStyle Hidden; Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\portal.py'), $po) -WindowStyle Hidden
Start-Process powershell.exe -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $P 'ventanas.ps1') + '"')) -WindowStyle Hidden
$lz = Join-Path $env:RUNNER_TEMP 'lanza.ps1'; [IO.File]::WriteAllText($lz, "while (`$true) { powershell.exe -NoProfile -Sta -ExecutionPolicy Bypass -File '$(Join-Path $P 'compra.ps1')'; Start-Sleep 1 }")
Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $lz) -WindowStyle Hidden
[void](Espera { (Lee (Join-Path $P 'ventanas.log')) -match 'listo para ventas' } 60)
$AE = [Windows.Automation.AutomationElement]
function Pide($id, $u) { $g = @{ u = $u; p = 'Escribe las letras azules y pica Agregar'; t = 'SUPER SERVICIO DE PRUEBA $500'; d = @(@('Estación', 'E06523'), @('Folio', '881198'), @('Web ID', '75014140'), @('Total', '500.00'), @('Forma de pago', 'Efectivo')); f = @(@('RFC', 'VSU210923DY0'), @('Razón social', 'VENTUARA DEL SUR'), @('Código postal', '52227'), @('Régimen', '626 RESICO'), @('Uso', 'G03 Gastos en general'), @('Correo', 'prueba@ejemplo.com')) }; [IO.File]::WriteAllText((Join-Path $P 'factura-pedida.json'), (@{ id = $id; job = '11111111-2222-3333-4444-55555555555511111111'; suc = 'Lerma'; g = $g } | ConvertTo-Json -Compress -Depth 6)) }
function Vent { foreach ($w in $AE::RootElement.FindAll('Children', (New-Object Windows.Automation.PropertyCondition ($AE::NameProperty, 'Novamotos')))) { if ($w.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition ($AE::NameProperty, 'No puedo')))) { return $w } }; return $null }
function Bt($n) { $w = Vent; if (-not $w) { return $null }; return $w.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition ($AE::NameProperty, $n))) }
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class Ra{[DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);[DllImport("user32.dll")]public static extern void mouse_event(uint f,int x,int y,uint d,UIntPtr e);}'
function Pica($n) { $b = Bt $n; if (-not $b) { Write-Host "  no esta $n"; return }; $r = $b.Current.BoundingRectangle; [void][Ra]::SetCursorPos([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2)); Start-Sleep -Milliseconds 200; [Ra]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [Ra]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }   # con raton de verdad
function Dijo($id, $st) { return @(Get-Content $pl -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match $id -and $_ -match ('"st": "' + $st + '"') }).Count }
$lc = Join-Path $P 'compra.log'; $av = Join-Path $P 'avisos\factura.json'
Pide 'ab12cd34' 'http://127.0.0.1:8126/facturar'
Ok (Espera { Bt 'Abrir página' } 60) 'sale el cuadro sin abrir Claude'; Foto 'g1-abrir'; Ok ((Lee $lc) -match 'cuadro para hacerla a mano' -and (Lee $lc) -notmatch 'abro un chat nuevo') 'no usa Claude'
Pica 'Abrir página'; Ok (Espera { (Lee $po) -match '/abrio' } 60) 'abre la pagina del portal'; Ok (Espera { (Dijo 'ab12cd34' 'abrio') -eq 1 } 20) 'le avisa al CRM que la abrieron'; Ok (Espera { Bt 'Folio' } 15) 'salen los datos'; Start-Sleep 6; Foto 'g2-datos'
$w = Vent; $wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea; $y = Bt 'Ya quedó'; $y0 = $y.Current.BoundingRectangle; Write-Host "  diag cuadro $($w.Current.BoundingRectangle) boton $y0 pantalla $wa"; Ok ($y0.Bottom -le $wa.Bottom -and $y0.X -gt $wa.Width / 2) 'cabe y queda a la orilla'
foreach ($n in 'Estación', 'Folio', 'Web ID', 'Total', 'Forma de pago', 'RFC', 'Razón social', 'Código postal', 'Régimen', 'Uso', 'Correo') { if (-not (Bt $n)) { Ok $false "falta el dato $n" } }
# otra ventana del navegador puede salir encima la primera vez: se pica la pagina, como lo haria una persona
[void][Ra]::SetCursorPos(200, [int]($wa.Height - 120)); [Ra]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [Ra]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep 1
$e = $null; foreach ($h in $AE::RootElement.FindAll('Children', [Windows.Automation.Condition]::TrueCondition)) { if ($h.Current.Name -match 'Portal de prueba') { $e = $h.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition ($AE::AutomationIdProperty, 'folio'))); if ($e) { break } } }
if ($e) { $r = $e.Current.BoundingRectangle; [void][Ra]::SetCursorPos([int]($r.X + 40), [int]($r.Y + $r.Height / 2)); [Ra]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [Ra]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) } else { Write-Host '  diag no se vio el campo folio' }; Start-Sleep 1
Pica 'Folio'; Ok (Espera { (Lee $po) -match '/dato\?folio=881198' } 10) 'el dato se pega en el campo (y quita lo viejo)'; Start-Sleep 1; Pica 'RFC'; Ok (Espera { (Lee $po) -match '/dato\?rfc=VSU210923DY0' } 10) 'el siguiente tambien'; Foto 'g3-pegado'; Ok ((Lee $po) -notmatch 'folio=v$') 'no escribe letras sueltas'
Pica 'Ya quedó'; Ok (Espera { (Dijo 'ab12cd34' 'listo') -eq 1 } 20) 'le avisa al CRM que ya quedo'; Ok (Espera { -not (Vent) } 10) 'se quita el cuadro'; Ok (Espera { (Lee $lc) -match 'factura ab12cd34: ya llego la factura' } 60) 'espera a que llegue la factura'
Pide 'ab12cd35' 'http://127.0.0.1:8126/otra'; Ok (Espera { Bt 'Abrir página' } 60) 'el siguiente ticket sale solo'; Foto 'g4-segundo'; $x = (Vent).Current.BoundingRectangle; Ok ([math]::Abs($x.X + $x.Width / 2 - $wa.Width / 2) -lt 40) 'y otra vez al centro'
Pica 'No puedo'; Ok (Espera { (Dijo 'ab12cd35' 'nopuedo') -eq 1 } 20) 'No puedo: pasa a otra agencia'; Ok (Espera { -not (Test-Path $av) } 10) 'y se quita'
Pide 'ab12cd36' 'file:///C:/Windows/System32/calc.exe'; Start-Sleep 8; Ok (-not (Bt 'Abrir página')) 'una direccion que no es pagina web no sale'
Get-Content $lc -Encoding UTF8; Get-Content (Join-Path $P 'ventanas.log') -Encoding UTF8 | Select-Object -Last 25; Get-Content $po -Encoding UTF8 -ErrorAction SilentlyContinue
Write-Host "FALLAS: $($script:mal)"; if ($script:mal) { exit 1 }
