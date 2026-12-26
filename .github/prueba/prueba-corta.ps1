$ErrorActionPreference = 'Stop'
[IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'), 'x')
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
$R = $env:GITHUB_WORKSPACE; $Sal = Join-Path $R 'salida'; New-Item -ItemType Directory -Force -Path $Sal | Out-Null
$DA = Join-Path $env:LOCALAPPDATA 'NovamotosImprimir'; $D = Join-Path $env:LOCALAPPDATA 'NovamotosPrueba'; $P = Join-Path $D 'programa'; $script:mal = 0
function Ok($c, $t) { if ($c) { Write-Host "OK    $t" -ForegroundColor Green } else { Write-Host "FALLA $t" -ForegroundColor Red; $script:mal++ } }
function Hasta([scriptblock]$c, $s = 30) { $t = Get-Date; while (((Get-Date) - $t).TotalSeconds -lt $s) { try { if (& $c) { return $true } } catch {}; Start-Sleep -Milliseconds 300 }; return $false }
$AE = [Windows.Automation.AutomationElement]; $PC = [Windows.Automation.PropertyCondition]
function Vent { $AE::RootElement.FindFirst('Children', (New-Object $PC ($AE::NameProperty, 'Novamotos'))) }
function Bot($n) { $w = Vent; if (-not $w) { return $null }; $w.FindFirst('Descendants', (New-Object Windows.Automation.AndCondition (New-Object $PC ($AE::NameProperty, $n)), (New-Object $PC ($AE::ControlTypeProperty, [Windows.Automation.ControlType]::Button)))) }
function Pica($n) { if (-not (Hasta { Bot $n } 20)) { Ok $false "aparece el boton $n"; return }; (Bot $n).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 700 }
function Foto($n) { Start-Sleep -Milliseconds 500; $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save((Join-Path $Sal "$n.png")) }
function Cajas { (Vent).FindAll('Descendants', (New-Object $PC ($AE::ControlTypeProperty, [Windows.Automation.ControlType]::Edit))) }
function Publica0($txt) { $f = Join-Path $sitio 'programa\ventanas.ps1'; [IO.File]::WriteAllText($f, $txt); $v = Join-Path $sitio 'programa\version.json'; $j = Get-Content $v -Raw | ConvertFrom-Json; $j.archivos.'ventanas.ps1' = (Get-FileHash $f -Algorithm SHA256).Hash.ToLower(); [IO.File]::WriteAllText($v, ($j | ConvertTo-Json -Depth 6)) }
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public class Rt{[DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);[DllImport("user32.dll")]public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);public static void Clic(int x,int y){SetCursorPos(x,y);System.Threading.Thread.Sleep(120);mouse_event(2,0,0,0,IntPtr.Zero);System.Threading.Thread.Sleep(60);mouse_event(4,0,0,0,IntPtr.Zero);}}'
function Bur { $AE::RootElement.FindFirst('Children', (New-Object $PC ($AE::NameProperty, 'Pendientes'))) }
function PicaBur { $z = (Bur).Current.BoundingRectangle; [Rt]::Clic([int]($z.X + $z.Width / 2), [int]($z.Y + $z.Height / 2)); [Rt]::SetCursorPos(5, 5); Start-Sleep -Milliseconds 700 }
function Reg($f, $t) { (Test-Path $f) -and ([IO.File]::ReadAllText($f) -match $t) }
$LV = Join-Path $P 'ventanas.log'; $LA = Join-Path $D 'registro.txt'
$sitio = Join-Path $env:RUNNER_TEMP 'sitio'; Copy-Item (Join-Path $R 'programa') (Join-Path $sitio 'programa') -Recurse -Force
Start-Process python -ArgumentList @('-m', 'http.server', '8123', '--bind', '127.0.0.1', '--directory', $sitio) -WindowStyle Hidden; Start-Sleep 3

$b = 'S' + [char]237 + ', datos correctos'
Write-Host '== 8 venta real simulada (SICAR y CRM de mentira)'
$Br = Join-Path $env:RUNNER_TEMP 'real'; Copy-Item (Join-Path $R 'programa') (Join-Path $Br 'programa') -Recurse -Force; New-Item -ItemType Directory -Force (Join-Path $Br 'sicar-trabajo\pdf') | Out-Null
$pl = Join-Path $env:RUNNER_TEMP 'pedidos.txt'; Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\mock.py'), $pl) -WindowStyle Hidden
[IO.File]::WriteAllText((Join-Path $Br 'cfg.json'), '{"suc":"lerma","tok":"falso-de-prueba","url":"http://127.0.0.1:8124/"}')
$dd = [IO.File]::ReadAllText((Join-Path $Br 'programa\datos.json')); [IO.File]::WriteAllText((Join-Path $Br 'programa\datos.json'), $dd)
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosPrueba.*(agente|ventanas|financieras|compra)\.ps1' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
$vj = Join-Path $Br 'sicar-trabajo\ventas-locales.json'; [IO.File]::WriteAllText((Join-Path $Br 'programa\pend-visto.txt'), (Get-Date).ToString('yyyy-MM-dd') + $(if ((Get-Date).Hour -ge 16) { ' tarde' } else { ' manana' }))
function Vta($fo, $min) { '{"es_moto":true,"ticket":999,"serie_vin":"LXXPRUEBA00000001","total":32900,"cliente":{"nombre":"CLIENTE DE PRUEBA"},"articulos":[{"descripcion":"MOTO 125"}],"sugerido":{"enganche":3000,"financiera":27000,"nota_credito_vales":2900},"factura":{"serie_folio":"' + $fo + '","fecha":"' + (Get-Date).AddMinutes(-$min).ToString('yyyy-MM-dd HH:mm:ss') + '","total":32900}}' }
[IO.File]::WriteAllText($vj, '{"ventas":[' + (Vta 'LER-900' 5) + ']}')
Start-Process powershell.exe -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $Br 'programa\ventanas.ps1') + '"')) -WindowStyle Hidden
Ok (Hasta { Reg (Join-Path $Br 'programa\ventanas.log') 'el CRM ya recibe los cuadros' } 40) 'avisa al CRM que tiene los cuadros'; Start-Sleep 4; Ok (-not (Vent)) 'la primera vez no abre ventas viejas'
$t0 = Get-Date; [IO.File]::WriteAllText($vj, '{"ventas":[' + (Vta 'LER-900' 5) + ',' + (Vta 'LER-901' 0) + ']}')
Ok (Hasta { Bot 'Listo' } 10) ("se abre solo al facturar ({0:N1} s)" -f ((Get-Date) - $t0).TotalSeconds)
Pica 'Listo'; Pica $b; Pica 'Daniel'; Pica 'Cambaceo'; Ok (-not (Vent)) 'mientras el reporte llega no hay pantallas de espera'
Ok (Hasta { Reg $pl '"op": "vta_abre"' } 5) 'avisa que se abrio el cuadro de esa factura'; Ok (Hasta { Reg $pl '"precio": 30000.0, |"precio": 30000' } 45) 'manda el precio real (factura menos nota de credito)'; Ok (Test-Path (Join-Path $Br 'sicar-trabajo\corte-pedido.txt')) 'pide el corte de SICAR para el reporte'
Ok (Hasta { Reg $pl '"op": "vta_quien"' } 60) 'sin internet reintenta vendedor y origen'
Ok (Hasta { Reg (Join-Path $Br 'programa\ventanas.log') 'reporte en pantalla completa: si' } 90) 'el reporte se abre cuando el CRM confirma'; $rs = Get-ChildItem (Join-Path $env:USERPROFILE 'Downloads') -Filter 'REPVENTAS LERMA SIMULADO*' | Select-Object -First 1; Ok ($rs -and $rs.Length -eq 3000002) "llego completo aunque venga en partes ($($rs.Length))"; Foto '10-real'
Write-Host '== 8b telefono cortado en SICAR (numeros inventados)'
[void](Hasta { -not (Vent) } 20); $fk = Start-Job { while ($true) { Get-Process OpenWith -EA SilentlyContinue | Stop-Process -Force; Start-Sleep 1 } }; $vt = (Vta 'LER-902' 0).Replace('"nombre":"CLIENTE DE PRUEBA"', '"nombre":"CLIENTE DE PRUEBA","celular":"722000008","telefono":null'); [IO.File]::WriteAllText($vj, '{"ventas":[' + (Vta 'LER-901' 0) + ',' + $vt + ']}')
Get-Process OpenWith -EA SilentlyContinue | Stop-Process -Force; Pica 'Listo'; Ok (Hasta { @(Cajas | Where-Object { -not $_.Current.IsOffscreen }).Count -eq 3 } 8) 'pide el telefono porque SICAR lo trae de 9'; Foto '14-telefono'
$c = Cajas; $c[2].SetFocus(); Start-Sleep -Milliseconds 400; [Windows.Forms.SendKeys]::SendWait('722000008'); Start-Sleep -Milliseconds 500; Ok (-not (Bot $b).Current.IsEnabled) 'con 9 digitos no deja confirmar'; Foto '14b-telefono-corto'
[Windows.Forms.SendKeys]::SendWait('8'); Start-Sleep -Milliseconds 500; Ok ((Bot $b).Current.IsEnabled) 'con 10 si'; Foto '14c-telefono-bien'; Pica $b
Ok (Hasta { Reg $pl '"tel": "7220000088", "folio": "LER-902"|"folio": "LER-902".*"tel": "7220000088"' } 10) 'lo manda al CRM'; Ok (Reg (Join-Path $Br 'programa\ventas\LER-902.json') '"tel":\s+"7220000088"') 'y queda para armar los papeles'; Ok (-not (Reg (Join-Path $Br 'programa\ventanas.log') '7220000088')) 'el telefono no queda en el registro'
Pica 'Regresar'; $c = Cajas; $c[2].SetFocus(); Start-Sleep -Milliseconds 300; [Windows.Forms.SendKeys]::SendWait('^a7220000077'); Start-Sleep -Milliseconds 400; Pica $b; Ok (Hasta { Reg $pl '"tel": "7220000077", "folio": "LER-902"|"folio": "LER-902".*"tel": "7220000077"' } 10) 'si lo corrigen se manda otra vez'
Pica 'Daniel'; Ok (Hasta { Reg (Join-Path $Br 'programa\ventas\LER-902.json') '"vend":\s+"Daniel"' } 5) 'el vendedor queda para el checklist'; Pica 'Tienda'; Ok (-not (Vent)) 'termina'
$vt = (Vta 'LER-903' 0).Replace('"nombre":"CLIENTE DE PRUEBA"', '"nombre":"CLIENTE DE PRUEBA","celular":"7220000088","telefono":null'); [IO.File]::WriteAllText($vj, '{"ventas":[' + (Vta 'LER-901' 0) + ',' + $vt + ']}'); Pica 'Listo'; Start-Sleep 1; Foto '14d-sin-telefono'; Write-Host "   cajas: $(@(Cajas | ForEach-Object { $_.Current.Name + $(if ($_.Current.IsOffscreen) { '(oculta)' }) }) -join ' | ')"; Ok (@(Cajas | Where-Object { -not $_.Current.IsOffscreen }).Count -eq 2) 'si SICAR lo trae bien, no pregunta nada'; Pica $b; Pica 'Daniel'; Pica 'Tienda'
Get-Content (Join-Path $Br 'programa\ventanas.log') -Tail 25
Write-Host "FALLAS: $($script:mal)"; if ($script:mal) { exit 1 }