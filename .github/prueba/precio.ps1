# (Fer 31-dic) Pendientes > Precios: [Cambiar a $X] [Dejar en $Y] en vez de Confirmar. CRM falso; no imprime ni cambia nada
$ErrorActionPreference = 'Stop'; $script:mal = 0
[IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'), 'x')
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
$R = $env:GITHUB_WORKSPACE; $Sal = Join-Path $R 'salida'; New-Item -ItemType Directory -Force $Sal | Out-Null
function Ok($c, $t) { if ($c) { Write-Host "OK    $t" } else { Write-Host "FALLA $t"; $script:mal++ } }
function Espera([scriptblock]$c, $s = 30) { $t = Get-Date; while (((Get-Date) - $t).TotalSeconds -lt $s) { try { if (& $c) { return $true } } catch {}; Start-Sleep -Milliseconds 400 }; return $false }
function Foto($n) { Start-Sleep -Milliseconds 700; $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save((Join-Path $Sal "$n.png")) }
function Lee($f) { if (Test-Path $f) { return [IO.File]::ReadAllText($f) }; return '' }
$B = Join-Path $env:RUNNER_TEMP 'precio'; $P = Join-Path $B 'programa'; New-Item -ItemType Directory -Force $P | Out-Null; Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force
[IO.File]::WriteAllText((Join-Path $B 'cfg.json'), '{"suc":"lerma","tok":"gte-yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy","url":"http://127.0.0.1:8124/","claude_proc":"nadie"}')
foreach ($q in 'energia-visto.txt', 'alto-visto.txt') { [IO.File]::WriteAllText((Join-Path $P $q), '2099-01-01T00:00:00|1') }; [IO.File]::WriteAllText((Join-Path $P 'pend-visto.txt'), (Get-Date).ToString('yyyy-MM-dd') + $(if ((Get-Date).Hour -ge 16) { ' tarde' } else { ' manana' }))
$pl = Join-Path $env:RUNNER_TEMP 'pedidos.txt'; Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\precio-crm.py'), $pl) -WindowStyle Hidden
Start-Process powershell.exe -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $P 'ventanas.ps1') + '"')) -WindowStyle Hidden
$lv = Join-Path $P 'ventanas.log'; [void](Espera { (Lee $lv) -match 'listo para ventas' } 60); $AE = [Windows.Automation.AutomationElement]
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class Ra{[DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);[DllImport("user32.dll")]public static extern void mouse_event(uint f,int x,int y,uint d,UIntPtr e);}'
function Bt($n) { foreach ($w in $AE::RootElement.FindAll('Children', (New-Object Windows.Automation.PropertyCondition ($AE::NameProperty, 'Novamotos')))) { $x = $w.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition ($AE::NameProperty, $n))); if ($x) { return $x } }; return $null }
function Pica($n) { $b = Bt $n; if (-not $b) { Ok $false "no esta $n"; return }; $r = $b.Current.BoundingRectangle; [void][Ra]::SetCursorPos([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2)); Start-Sleep -Milliseconds 300; [Ra]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [Ra]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 900 }
function Pidio($re) { return @(Get-Content $pl -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match $re }).Count }
$c1 = 'Cambiar a $53,000 Winmex 250/MH 250CC'; $d1 = 'Dejar en $52,900 Winmex 250/MH 250CC'; $c2 = 'Cambiar a $11,500 Winmex MH50'; $d2 = 'Dejar en $12,900 Winmex MH50'; $c3 = 'Cambiar a $1,409,900 AODES Workcross 1000 X3 (HVAC)'; $d3 = 'Dejar en $1,409,000 AODES Workcross 1000 X3 (HVAC)'
[IO.File]::WriteAllText((Join-Path $P 'pend-abre.txt'), ''); Ok (Espera { Bt 'Precios' } 40) 'sale Pendientes'; Start-Sleep 2; Pica 'Precios'; Ok (Espera { Bt $c1 } 10) 'sale Cambiar con el precio de la venta'; Foto 'p1-precios'
Ok ([bool](Bt $d1) -and [bool](Bt $c2) -and [bool](Bt $d2)) 'y Dejar con el de Ana, en cada moto'; Ok (-not (Bt 'Confirmar')) 'ya no dice Confirmar'; Ok ([bool](Bt 'Cambiar lo pone en el CRM y en Ana, para las 7 agencias.')) 'dice que hace Cambiar'
$a = (Bt $c3).Current.BoundingRectangle; $z = (Bt $d3).Current.BoundingRectangle; $f = (Bt 'AODES Workcross 1000 X3 (HVAC)').Current.BoundingRectangle; Write-Host "  diag $a | $z | $f"; Ok ($a.Width -gt 60 -and $z.Right -le $f.Right -and $z.Bottom -le $f.Bottom) 'caben aun con precio largo'
Ok ((Pidio 'pnd_prc|pnd_pok') -eq 0) 'sin picar no manda nada'
$q = (Bt 'Winmex MH50').Current.BoundingRectangle; [void][Ra]::SetCursorPos([int]($q.Right - 30), [int]($q.Top + 18)); Start-Sleep -Milliseconds 300; [Ra]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [Ra]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero); Start-Sleep 1; Ok ((Pidio 'pnd_prc|pnd_pok') -eq 0) 'picar el renglon no decide nada'
Pica $d2; Ok (-not (Bt $c2)) 'Dejar lo quita'; Ok (Espera { (Pidio '"op": "pnd_pok", "m": "Winmex MH50"|"m": "Winmex MH50".*"op": "pnd_pok"') -eq 1 } 15) 'y avisa al CRM'; Ok ((Pidio '"p": 11500') -eq 1) 'con el precio'
Pica $c1; Ok (-not (Bt $c1)) 'Cambiar lo quita'; Ok (Espera { (Pidio 'pnd_prc') -eq 1 } 15) 'y pide el cambio al CRM una vez'; $x = @(Get-Content $pl -Encoding UTF8 | Where-Object { $_ -match 'pnd_prc' })[0]; Write-Host "  $x"; Ok ($x -match '"p": 53000' -and $x -match '"a": 52900' -and $x -match 'Winmex 250/MH 250CC') 'de que moto, de cuanto a cuanto'
Pica $c3; Ok (Espera { Bt $c3 } 20) 'si el CRM no lo acepta, vuelve a salir'; Foto 'p2-vuelve'; Pica $d3; Ok (Espera { Bt 'Nada pendiente.' } 15) 'al terminar queda vacio'; Foto 'p3-vacio'
Ok ((Lee $lv) -match 'precio de Winmex 250/MH 250CC: cambiar 52900 a 53000') 'queda anotado'; Ok ((Lee $lv) -notmatch 'ERROR') 'sin errores'
Get-Content $lv -Encoding UTF8 | Select-Object -Last 25; "FALLAS: $script:mal"; exit $script:mal
