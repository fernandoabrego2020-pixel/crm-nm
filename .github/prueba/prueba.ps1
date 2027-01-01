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
function Pica($n) { if (-not (Hasta { Bot $n } 20)) { Ok $false "aparece el boton $n"; return }; for ($z = 0; $z -lt 5; $z++) { $e = Bot $n; if ($e) { try { $e.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); break } catch { Write-Host "  otra vez $n" } }; Start-Sleep -Milliseconds 400 }; if ($z -ge 5) { Ok $false "se pudo picar $n" }; Start-Sleep -Milliseconds 700 }   # Windows a veces suelta el boton entre buscarlo y picarlo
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

Write-Host '== 1 instalador (en una compu que ya trabaja para una agencia)'
New-Item -ItemType Directory -Force $DA | Out-Null; [IO.File]::WriteAllText((Join-Path $DA 'cfg.json'), '{"suc":"santiago","tok":"no-tocar"}')
[IO.File]::WriteAllText((Join-Path $DA 'agente.ps1'), '$m = New-Object Threading.Mutex($false, "Local\NovamotosImprimir"); [void]$m.WaitOne(0); Start-Sleep 3000')
$pa = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $DA 'agente.ps1') + '"')) -WindowStyle Hidden -PassThru; Start-Sleep 2
$env:NM_PAGINA = 'http://127.0.0.1:8123/'; $env:NM_OPCION = '0'; $env:NM_SINPAUSA = '1'
New-Item -ItemType Directory -Force (Join-Path $D 'programa') | Out-Null; [IO.File]::WriteAllText((Join-Path $D 'programa\pend-visto.txt'), 'x')
cmd /c (Join-Path $sitio 'programa\instalar-novamotos.bat')
Ok (Hasta { Reg $LV 'arranca' } 40) 'el agente prende las ventanas'
$es = [Environment]::GetFolderPath('Desktop'); Ok (-not (Test-Path (Join-Path $es 'Probar venta.lnk')) -and -not (Test-Path (Join-Path $es 'Probar compra.lnk'))) 'sin iconos de prueba en el escritorio'
Ok (Hasta { Test-Path (Join-Path $es 'CRM Novamotos.lnk') } 60) 'CRM como app en el escritorio'; $lk = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $es 'CRM Novamotos.lnk')); Write-Host "  $($lk.TargetPath) $($lk.Arguments) $($lk.IconLocation)"
Add-Type 'using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;public class Vb{delegate bool E(IntPtr h,IntPtr l);[DllImport("user32.dll")]static extern bool EnumWindows(E e,IntPtr l);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetClassName(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll")]static extern bool IsWindowVisible(IntPtr h);[DllImport("user32.dll")]public static extern bool IsIconic(IntPtr h);[DllImport("user32.dll")]public static extern bool ShowWindowAsync(IntPtr h,int n);public static IntPtr De(string t,string cl){var r=IntPtr.Zero;EnumWindows((h,l)=>{var s=new StringBuilder(300);GetWindowText(h,s,300);var c=new StringBuilder(200);GetClassName(h,c,200);if(IsWindowVisible(h)&&s.ToString().StartsWith(t)&&c.ToString().StartsWith(cl)){r=h;return false;}return true;},IntPtr.Zero);return r;}}'
Ok (Hasta { [Vb]::De('CRM Novamotos', 'HwndWrapper') -ne [IntPtr]::Zero } 30) 'boton del CRM en la barra'; $vb = [Vb]::De('CRM Novamotos', 'HwndWrapper'); Foto '0-barra'
[void][Vb]::ShowWindowAsync($vb, 9); Ok (Hasta { [Vb]::De('CRM Novamotos', 'Chrome_WidgetWin') -ne [IntPtr]::Zero } 45) 'al picarlo abre el CRM en su propia ventana'; Start-Sleep 6; Foto '0-crm'
Ok (Hasta { [Vb]::De('CRM Novamotos', 'HwndWrapper') -eq [IntPtr]::Zero } 10) 'abierto el CRM, no salen dos iconos'
Get-Process chrome, msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Ok (Hasta { [Vb]::De('CRM Novamotos', 'HwndWrapper') -ne [IntPtr]::Zero } 10) 'al cerrarlo regresa el boton'
Ok (-not $pa.HasExited -and (Get-Content (Join-Path $DA 'cfg.json') -Raw) -match 'no-tocar') 'el programa de la agencia sigue igual y prendido'

New-Item 'HKCU:\Software\Classes\nmprueba\shell\open\command' -Force -Value 'cmd.exe /c start "x" /normal notepad.exe "%1"' | Out-Null; New-Item 'HKCU:\Software\Classes\.xlsx' -Force -Value 'nmprueba' | Out-Null
Pica 'Listo'; Pica ('S' + [char]237 + ', datos correctos'); Pica 'Daniel'; Pica 'Tienda'   # la venta de prueba que abre el instalador
[IO.File]::WriteAllText((Join-Path $D 'cfg.json'), '{"prueba":true,"suc":"lerma","pagina":"http://127.0.0.1:8123/"}'); Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosPrueba.*ventanas\.ps1' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }   # como la compu de Fer: sin rol
$nl = ([regex]::Matches([IO.File]::ReadAllText($LV), 'listo para ventas')).Count; [void](Hasta { ([regex]::Matches([IO.File]::ReadAllText($LV), 'listo para ventas')).Count -gt $nl } 60); [IO.File]::WriteAllText((Join-Path $P 'pend-visto.txt'), 'x'); Start-Sleep 3; if (Vent) { Pica 'Cerrar' }
$oc = Join-Path $P 'ocupado.txt'; $nc = 'Nota de cr' + [char]233 + 'dito'; Ok (Hasta { Bur } 20) 'burbuja azul'; Foto '0-burbuja'
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public class Wt{[StructLayout(LayoutKind.Sequential)]public struct P{public int x,y;}[DllImport("user32.dll")]public static extern bool SetWindowPos(IntPtr h,IntPtr a,int x,int y,int w,int z,uint f);[DllImport("user32.dll")]static extern IntPtr WindowFromPoint(P p);[DllImport("user32.dll")]static extern IntPtr GetAncestor(IntPtr h,uint f);public static bool Arriba(IntPtr h,int x,int y){return GetAncestor(WindowFromPoint(new P{x=x,y=y}),2)==h;}}'
$bz = (Bur).Current.BoundingRectangle; $bh = [IntPtr](Bur).Current.NativeWindowHandle; $bx = [int]($bz.X + $bz.Width / 2); $by = [int]($bz.Y + $bz.Height / 2); $np = Start-Process notepad.exe -PassThru; Start-Sleep 3; $np.Refresh(); $hw = $np.MainWindowHandle
[void][Wt]::SetWindowPos($hw, [IntPtr](-1), $bx - 150, $by - 150, 400, 300, 0x10); Start-Sleep -Milliseconds 300; Ok (-not [Wt]::Arriba($bh, $bx, $by)) 'otro programa tapa el circulo de Pendientes'; Ok (Hasta { [Wt]::Arriba($bh, $bx, $by) } 15) 'y se vuelve a subir solo'; Foto '0-burbuja-tapada'; Stop-Process -Id $np.Id -Force -EA SilentlyContinue
[void][Wt]::SetWindowPos($bh, [IntPtr]::Zero, 9000, 9000, 0, 0, 0x15); Start-Sleep -Milliseconds 300; Ok (Hasta { $q = (Bur).Current.BoundingRectangle; $q.X -lt 3000 -and $q.X -gt 0 -and [Wt]::Arriba($bh, [int]($q.X + 32), [int]($q.Y + 32)) } 15) 'fuera de la pantalla: regresa a su esquina'
[void](Hasta { -not (Test-Path $oc) } 60); PicaBur; Ok (Hasta { Bot $nc } 15) 'al picar la burbuja sale el cuadro (gerentes)'; Ok (-not (Bur)) 'y la burbuja se quita'; Ok (-not (Bot 'Citas')) 'el de gerentes no trae lo de vendedores'; Foto '0-pend-gerente'
$q1 = 'Ejemplo: la moto sali' + [char]243 + ' con falla'; Pica 'Quejas'; Ok ([bool](Bot $q1)) 'las quejas salen en el mismo cuadro'; Foto '0-pend-quejas'; Pica $q1; Ok ([bool](Bot 'Queja resuelta')) 'al picarla se abre'; Foto '0-pend-queja'
$c = Cajas; $c[0].SetFocus(); Start-Sleep -Milliseconds 300; [Windows.Forms.SendKeys]::SendWait('ya se le aviso'); Pica 'Comentar'; Ok (Hasta { (Vent).FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, 'ya se le aviso'))) } 5) 'se puede comentar'; Foto '0-pend-queja2'; Pica 'Queja resuelta'; Ok (-not (Bot $q1)) 'Queja resuelta la quita'
Pica 'Regresar'; Pica 'Precios'; Foto '0-pend-precios'; $dj = 'Dejar en $27,500 Winmex Classic 190'; Ok ([bool](Bot $dj) -and [bool](Bot 'Cambiar a $29,900 Winmex Classic 190')) 'precios: Cambiar o Dejar'; Pica $dj; Ok (-not (Bot $dj)) 'al decidir el precio desaparece'; Pica 'Regresar'; Ok ([bool](Bot $nc)) 'se puede regresar'
$ax = Join-Path $P 'asistente-apagado.txt'; Pica 'Asistente de financieras'; Ok (Test-Path $ax) 'se apaga el asistente desde Pendientes'; Foto '0-pend-asistente'; Pica 'Asistente de financieras'; Ok (-not (Test-Path $ax)) 'y se vuelve a prender'
function Asi { $AE::RootElement.FindFirst('Children', (New-Object $PC ($AE::NameProperty, 'Asistente de financieras'))) }; function AsiPica($n) { (Asi).FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, $n))).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 900 }
$aa = Join-Path $P 'asistente-activo.txt'; Ok (-not (Asi)) 'sin consulta no sale el cuadro del asistente'; [IO.File]::WriteAllText($aa, 'c1'); Ok (Hasta { Asi } 6) 'en una consulta sale su cuadro'; Foto '0-asistente'; AsiPica 'Quitar'; Ok (-not (Asi)) 'se puede quitar'; [IO.File]::WriteAllText($aa, 'c1'); Start-Sleep 2; Ok (-not (Asi)) 'y no regresa en la misma consulta'
[IO.File]::WriteAllText($aa, 'c2'); Ok (Hasta { Asi } 6) 'en la siguiente si'; AsiPica 'Apagar'; Ok ((Test-Path $ax) -and -not (Test-Path $aa)) 'Apagar lo apaga'; Foto '0-asistente-no'; AsiPica 'Prender'; Ok (-not (Test-Path $ax)) 'Prender lo prende'; Ok (Hasta { -not (Asi) } 14) 'y el cuadro se va solo'
Ok (-not (Test-Path $oc)) 'Pendientes no detiene las actualizaciones'; [IO.File]::WriteAllText((Join-Path $P 'probar.txt'), ''); Ok (Hasta { Bot 'Listo' } 15) 'si llega una venta, la venta va primero'; Pica 'Listo'; Pica ('S' + [char]237 + ', datos correctos'); Pica 'Daniel'; Pica 'Tienda'; Ok (Hasta { Bot $nc } 10) 'y luego regresa Pendientes'; Remove-Item (Join-Path $P 'pend-visto.txt') -Force -EA SilentlyContinue; Pica 'Cerrar'
Ok (Hasta { Bot 'Citas' } 40) 'sigue el de vendedores'; Ok (-not (Bot $nc)) 'el de vendedores no trae lo de gerentes'; Foto '0-pend-vendedor'; Pica 'Esperando respuesta'; Foto '0-pend-lista'; Pica 'Cliente de ejemplo 1'; Ok (-not (Bot 'Cliente de ejemplo 1') -and [bool](Bot 'Cliente de ejemplo 2')) 'al abrir WhatsApp se quita de la lista'
Pica 'Regresar'; Pica 'Cerrar'; Start-Sleep 3; Ok (-not (Vent)) 'y ya no sale solo';
function Con { $AE::RootElement.FindFirst('Children', (New-Object $PC ($AE::NameProperty, 'Principales funciones'))) }
Write-Host '== consejo del dia'; $cf = Join-Path $P 'consejos-vistos.txt'; Write-Host "  vistos: $(if (Test-Path $cf) { (Get-Content $cf) -join ' ' })"; Ok ((Test-Path $cf) -and @(Get-Content $cf).Count -eq 1) 'salio uno solo'
[void](Hasta { Con } 40); Start-Sleep 1; Ok ([bool](Con)) 'regresa al cerrar el otro cuadro'; Foto '0-consejo'; if (Con) { (Con).FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, 'Cerrar'))).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 2; Ok (-not (Con)) 'el consejo se puede cerrar' }
[IO.File]::WriteAllText($cf, "2026-01-01|imagenes`r`n2026-01-02|creditos`r`n"); Ok (Hasta { Con } 50) 'al otro dia sale otro'; Foto '0-consejo2'; if (Con) { (Con).FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, 'Cerrar'))).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep 35; Ok (-not (Con)) 'y ya no regresa ese dia' }; Get-Content $cf | ForEach-Object { Write-Host "  $_" }
 [void](Hasta { -not (Test-Path $oc) } 60); Get-Content $LV | ForEach-Object { Write-Host "   $_" }; [IO.File]::WriteAllText($LV, '')
if (-not $env:NM_RAPIDA) {
# en lugar de Excel: el bloc de notas, abierto a proposito en chico
Start-Sleep 4; Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force; Get-ChildItem (Join-Path $env:USERPROFILE 'Downloads') -Filter 'REPVENTAS PRUEBA*' | Remove-Item -Force
Write-Host '== 2 venta de prueba completa'
[IO.File]::WriteAllText((Join-Path $P 'probar.txt'), '')
Ok (Hasta { Bot 'Listo' } 10) 'sale «Pon 1 hoja VERDE»'; Foto '1-verde'
Pica 'Listo'; Foto '2-datos'
$b = 'S' + [char]237 + ', datos correctos'; Ok ([bool](Bot $b)) 'pasa directo a los datos'
$c = Cajas; $c[1].SetFocus(); Start-Sleep -Milliseconds 400; [Windows.Forms.SendKeys]::SendWait('4500'); Start-Sleep -Milliseconds 500; Foto '3-editando'
$t0 = Get-Date; Pica $b; Ok ([bool](Bot 'Daniel')) 'primero pregunta de quien es'; Foto '4-quien'
Ok (Hasta { Reg $LV 'datos confirmados, precio 32900, enganche 4500' } 3) 'al picar Si sale de inmediato'
Pica 'Regresar'; Ok ([bool](Bot $b)) 'se puede regresar a corregir'; Foto '5-regreso'; Pica $b; Start-Sleep 2; Ok (([regex]::Matches([IO.File]::ReadAllText($LV), 'datos confirmados')).Count -eq 1) 'si no cambia nada, no sale otra vez'
Pica 'Regresar'; $c = Cajas; $c[1].SetFocus(); Start-Sleep -Milliseconds 400; [Windows.Forms.SendKeys]::SendWait('5000'); Start-Sleep -Milliseconds 400; Pica $b; Ok (Hasta { Reg $LV 'datos confirmados, precio 32900, enganche 5000' } 3) 'si corrigen, se manda otra vez con el dato nuevo'
# (Fer 26-dic) enganche 0 = credito sin enganche; vacio no deja seguir
Pica 'Regresar'; $c = Cajas; $c[1].SetFocus(); Start-Sleep -Milliseconds 400; [Windows.Forms.SendKeys]::SendWait('{DEL}'); Start-Sleep -Milliseconds 500; $bs = Bot $b; Ok (-not $bs.Current.IsEnabled) 'enganche vacio: no deja confirmar'; Foto '5b-vacio'
[Windows.Forms.SendKeys]::SendWait('0'); Start-Sleep -Milliseconds 500; Ok ((Bot $b).Current.IsEnabled) 'con 0 si deja'; Foto '5c-cero'; Pica $b; Ok (Hasta { Reg $LV 'datos confirmados, precio 32900, enganche 0(\D|$)' } 3) 'enganche 0 sale'
Pica 'Regresar'; $c = Cajas; $c[1].SetFocus(); Start-Sleep -Milliseconds 400; [Windows.Forms.SendKeys]::SendWait('5000'); Start-Sleep -Milliseconds 400; Pica $b; Start-Sleep 1
Pica 'Otro'; Start-Sleep -Milliseconds 300; [Windows.Forms.SendKeys]::SendWait('Luis Prueba'); Foto '6-otro'; Pica 'Listo'
Ok ([bool](Bot 'Facebook')) 'la ultima pregunta es de donde llego'; Foto '7-donde'; Pica 'Facebook'
Ok (-not (Vent)) 'al elegir de donde llego ya no hay mas cuadros'
Ok (Hasta { Reg $LV 'reporte en pantalla completa: si' } 20) 'el reporte se abre solo en pantalla completa'; Foto '8-abierto'
Add-Type 'using System;using System.Runtime.InteropServices;public class Fr{[DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();[DllImport("user32.dll")]public static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);}'
$pf = [uint32]0; [void][Fr]::GetWindowThreadProcessId([Fr]::GetForegroundWindow(), [ref]$pf); Ok ((Get-Process -Id $pf).ProcessName -match 'notepad') "el reporte queda al frente ($((Get-Process -Id $pf).ProcessName))"
Get-Process notepad -ErrorAction SilentlyContinue | Stop-Process -Force
$x = Get-ChildItem (Join-Path $env:USERPROFILE 'Downloads') -Filter 'REPVENTAS PRUEBA*.xlsx' | Select-Object -First 1; Ok ([bool]$x) "reporte en Descargas: $($x.Name)"; if ($x) { Copy-Item $x.FullName $Sal }

Write-Host '== 3 sin tocar nada'
Ok (-not (Vent)) 'sin venta no hay ningun cuadro'
[IO.File]::WriteAllText((Join-Path $P 'probar.txt'), ''); Pica 'Listo'; $t0 = Get-Date
$q = [char]191 + 'De qui' + [char]233 + 'n es la venta?'
Ok (Hasta { Bot 'Daniel' } 40) 'a los 30 s imprime solo y pasa a la pregunta'; $s = ((Get-Date) - $t0).TotalSeconds; Ok ($s -ge 27 -and $s -le 34) ("fueron {0:N0} s" -f $s)
$rg = Bot 'Regresar'; Ok ([bool]$rg) 'se puede regresar aunque ya se haya mandado'; Foto '3b-sin-regresar'

$tb = @([IO.File]::ReadAllLines($LV) | Where-Object { $_ -match 'se trabo' -and $_ -notmatch '(verde)' }); Get-Content $LV | ForEach-Object { Write-Host "   $_" }; $tb | ForEach-Object { Write-Host $_ }; Ok ($tb.Count -eq 0) "el cuadro nunca se traba ($($tb.Count))"
Write-Host '== 4 no se actualiza a media venta; al terminar si'
$vf = Join-Path $sitio 'programa\version.json'
function Publica($v, $arch, $txt) {
  $u = New-Object Text.UTF8Encoding $true; $f = Join-Path $sitio "programa\$arch"; if ($txt -ne $null) { [IO.File]::WriteAllText($f, $txt, $u) }
  $j = Get-Content $vf -Raw | ConvertFrom-Json; $j.version = $v; $j.archivos.$arch = (Get-FileHash $f -Algorithm SHA256).Hash.ToLower(); [IO.File]::WriteAllText($vf, ($j | ConvertTo-Json -Depth 6))
  [IO.File]::WriteAllText((Join-Path $D 'actualizar.txt'), '')
}
$dj = [IO.File]::ReadAllText((Join-Path $sitio 'programa\datos.json')).Replace('"Daniel"', '"Daniel", "Nuevo"'); Publica '1.1.0b' 'datos.json' $dj
Start-Sleep 12; Ok (-not (Reg $LA '-> 1.1.0b')) 'espera a que termine la venta'
Pica 'Daniel'; Pica 'Tienda'
Ok (Hasta { Reg $LA '-> 1.1.0b' } 30) 'se actualiza solo'
Start-Sleep 5; [IO.File]::WriteAllText((Join-Path $P 'probar.txt'), ''); Pica 'Listo'; Pica $b; Ok (Hasta { Bot 'Nuevo' } 5) 'el cambio a distancia ya se ve'; Foto '9-actualizado'
Pica 'Nuevo'; Pica 'Tienda'; Start-Sleep 32

Write-Host '== 5 actualizacion descompuesta: regresa sola'
$bueno = [IO.File]::ReadAllText((Join-Path $sitio 'programa\ventanas.ps1'))
Publica '1.1.0c' 'ventanas.ps1' 'exit 3'
Ok (Hasta { Reg $LA 'REGRESO a 1.1.0b' } 60) 'regresa a la anterior'
Start-Sleep 6; [IO.File]::WriteAllText((Join-Path $P 'probar.txt'), ''); Ok (Hasta { Bot 'Listo' } 15) 'y sigue funcionando'
Pica 'Listo'; Foto 'r5'; Pica $b; Foto 'r5b'; Pica 'Fer'; Pica 'Tienda'; Start-Sleep 32
Publica '1.1.0d' 'ventanas.ps1' ($bueno + "`r`nif (")
Ok (Hasta { Reg $LA 'ventanas.ps1 tiene un error' } 20) 'un archivo con error no se instala'

Write-Host '== 6 el programa base tambien se actualiza'
[IO.File]::WriteAllText((Join-Path $sitio 'programa\ventanas.ps1'), $bueno, (New-Object Text.UTF8Encoding $true))
$j = Get-Content $vf -Raw | ConvertFrom-Json; $j.archivos.'ventanas.ps1' = (Get-FileHash (Join-Path $sitio 'programa\ventanas.ps1') -Algorithm SHA256).Hash.ToLower(); [IO.File]::WriteAllText($vf, ($j | ConvertTo-Json -Depth 6))
$ag = [IO.File]::ReadAllText((Join-Path $sitio 'programa\agente.ps1')); $n0 = ([regex]::Matches([IO.File]::ReadAllText($LA), 'arranca \(programa')).Count
Publica '1.1.0e' 'agente.ps1' ($ag + "`r`n# cambio")
$ba = Hasta { Reg $LA '-> 1.1.0e' } 90; if (-not $ba) { Write-Host "  venta abierta: $(Test-Path (Join-Path $P 'ocupado.txt'))"; ([IO.File]::ReadAllText($LA) -split "`n" | Select-Object -Last 12) | ForEach-Object { Write-Host "  $($_.Trim())" }; Foto 'r6-atorado' }; Ok $ba 'baja la version con agente nuevo'
Ok (Hasta { ([regex]::Matches([IO.File]::ReadAllText($LA), 'arranca \(programa')).Count -gt $n0 } 40) 'el agente nuevo toma el lugar'
Start-Sleep 5; $np = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosPrueba.*agente\.ps1' }).Count; Ok ($np -eq 1) "queda un solo agente ($np)"
Publica '1.1.0f' 'agente.ps1' 'exit 1'
Ok (Hasta { Reg $LA 'se queda el de antes' } 90) 'agente descompuesto: se queda el de antes'
$nv = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosPrueba.*ventanas\.ps1' }).Count; Ok (Hasta { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosPrueba.*ventanas\.ps1' }).Count -eq 1 } 30) 'queda una sola de ventanas'

Write-Host '== 7 modulo nuevo agregado a distancia'
[IO.File]::WriteAllText((Join-Path $sitio 'programa\nuevo.ps1'), "[IO.File]::WriteAllText((Join-Path (Split-Path `$MyInvocation.MyCommand.Path) 'nuevo-corrio.txt'), 'si')")
[IO.File]::WriteAllText((Join-Path $sitio 'programa\agente.ps1'), $ag + "`r`n# cambio", (New-Object Text.UTF8Encoding $true))
$j = Get-Content $vf -Raw | ConvertFrom-Json; $j.version = '1.1.0g'; $j.archivos.'agente.ps1' = (Get-FileHash (Join-Path $sitio 'programa\agente.ps1') -Algorithm SHA256).Hash.ToLower(); $j.archivos | Add-Member 'nuevo.ps1' (Get-FileHash (Join-Path $sitio 'programa\nuevo.ps1') -Algorithm SHA256).Hash.ToLower()
$j.modulos = @($j.modulos) + [pscustomobject]@{ id = 'nuevo'; archivo = 'nuevo.ps1'; tipo = 'cada'; minutos = 1; sucs = @('*') }; [IO.File]::WriteAllText($vf, ($j | ConvertTo-Json -Depth 6)); [IO.File]::WriteAllText((Join-Path $D 'actualizar.txt'), '')
Ok (Hasta { Test-Path (Join-Path $P 'nuevo-corrio.txt') } 40) 'el modulo nuevo corre sin reinstalar'
Copy-Item $LA, $LV $Sal
if ($env:NM_SOLO7) { Get-Content $LV -Tail 90; '-- agente'; Get-Content $LA -Tail 60; "FALLAS: $mal"; exit $mal }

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
Ok (Hasta { Reg $pl '"op": "vta_abre"' } 5) 'avisa que se abrio el cuadro de esa factura'; Ok (Hasta { Reg $pl '"precio": 30000.0, |"precio": 30000' } 45) 'manda el precio real (factura menos nota de credito)'; Ok (Reg $pl '"art": "MOTO 125"') 'y de que moto, para compararlo con el de Ana'; Ok (Test-Path (Join-Path $Br 'sicar-trabajo\corte-pedido.txt')) 'pide el corte de SICAR para el reporte'
Ok (Hasta { Reg $pl '"op": "vta_quien"' } 60) 'sin internet reintenta vendedor y origen'
Ok (Hasta { Reg (Join-Path $Br 'programa\ventanas.log') 'reporte en pantalla completa: si' } 90) 'el reporte se abre cuando el CRM confirma'; $rs = Get-ChildItem (Join-Path $env:USERPROFILE 'Downloads') -Filter 'REPVENTAS LERMA SIMULADO*' | Select-Object -First 1; Ok ($rs -and $rs.Length -eq 3000002) "llego completo aunque venga en partes ($($rs.Length))"; Foto '10-real'
Write-Host '== 8b telefono cortado en SICAR (numeros inventados)'
[void](Hasta { -not (Vent) } 20); $vt = (Vta 'LER-902' 0).Replace('"nombre":"CLIENTE DE PRUEBA"', '"nombre":"CLIENTE DE PRUEBA","celular":"722000008","telefono":null'); [IO.File]::WriteAllText($vj, '{"ventas":[' + (Vta 'LER-901' 0) + ',' + $vt + ']}')
Get-Process OpenWith -EA SilentlyContinue | Stop-Process -Force; Pica 'Listo'; Ok (Hasta { @(Cajas | Where-Object { -not $_.Current.IsOffscreen }).Count -eq 3 } 8) 'pide el telefono porque SICAR lo trae de 9'; Foto '14-telefono'
$c = Cajas; $c[2].SetFocus(); Start-Sleep -Milliseconds 400; [Windows.Forms.SendKeys]::SendWait('722000008'); Start-Sleep -Milliseconds 500; Ok (-not (Bot $b).Current.IsEnabled) 'con 9 digitos no deja confirmar'; Foto '14b-telefono-corto'
[Windows.Forms.SendKeys]::SendWait('8'); Start-Sleep -Milliseconds 500; Ok ((Bot $b).Current.IsEnabled) 'con 10 si'; Foto '14c-telefono-bien'; Pica $b
Ok (Hasta { Reg $pl '"tel": "7220000088", "folio": "LER-902"|"folio": "LER-902".*"tel": "7220000088"' } 10) 'lo manda al CRM'; Ok (Reg (Join-Path $Br 'programa\ventas\LER-902.json') '"tel":\s+"7220000088"') 'y queda para armar los papeles'; Ok (-not (Reg (Join-Path $Br 'programa\ventanas.log') '7220000088')) 'el telefono no queda en el registro'
Pica 'Regresar'; $c = Cajas; $c[2].SetFocus(); Start-Sleep -Milliseconds 300; [Windows.Forms.SendKeys]::SendWait('^a7220000077'); Start-Sleep -Milliseconds 400; Pica $b; Ok (Hasta { Reg $pl '"tel": "7220000077", "folio": "LER-902"|"folio": "LER-902".*"tel": "7220000077"' } 10) 'si lo corrigen se manda otra vez'
Pica 'Daniel'; Ok (Hasta { Reg (Join-Path $Br 'programa\ventas\LER-902.json') '"vend":\s+"Daniel"' } 5) 'el vendedor queda para el checklist'; Pica 'Tienda'; Ok (-not (Vent)) 'termina'
$vt = (Vta 'LER-903' 0).Replace('"nombre":"CLIENTE DE PRUEBA"', '"nombre":"CLIENTE DE PRUEBA","celular":"7220000088","telefono":null'); [IO.File]::WriteAllText($vj, '{"ventas":[' + (Vta 'LER-901' 0) + ',' + $vt + ']}'); Pica 'Listo'; Start-Sleep 1; Foto '14d-sin-telefono'; Write-Host "   cajas: $(@(Cajas | ForEach-Object { $_.Current.Name + $(if ($_.Current.IsOffscreen) { '(oculta)' }) }) -join ' | ')"; Ok (@(Cajas | Where-Object { -not $_.Current.IsOffscreen }).Count -eq 2) 'si SICAR lo trae bien, no pregunta nada'; Pica $b; Pica 'Daniel'; Pica 'Tienda'
$n0 = @([IO.File]::ReadAllLines($pl)).Count; $h0 = @(Get-Process | Where-Object { $_.MainWindowTitle }).Count; [IO.File]::WriteAllText((Join-Path $Br 'sicar-trabajo\registro-subido.txt'), 'x'); $pa8 = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $Br 'programa\autoprueba.ps1') + '"')) -WindowStyle Hidden -PassThru
$sv = $false; while (-not $pa8.HasExited -and ((Get-Date) - $pa8.StartTime).TotalSeconds -lt 90) { if (Vent) { $sv = $true }; Start-Sleep -Milliseconds 200 }; $ra = Get-Content (Join-Path $Br 'registro.txt') -Encoding UTF8 -ErrorAction SilentlyContinue; $ra | ForEach-Object { Write-Host "   $_" }
Ok (($ra -join "`n") -match 'RESULTADO \d+ bien') 'prueba silenciosa: termina'; Ok (-not $sv) 'no enseno ningun cuadro'; $on = @([IO.File]::ReadAllLines($pl) | Select-Object -Skip $n0 | ForEach-Object { if ($_ -match '"op": "(\w+)"') { $matches[1] } } | Sort-Object -Unique); Ok (-not @($on | Where-Object { @('vta_on', 'vta_rep', 'pnd_ver') -notcontains $_ }).Count) "no creo ni mando ninguna venta ($($on -join ', '))"; Ok (@($ra | Where-Object { $_ -match 'BIEN (cuadros|conexion|ventas de SICAR|datos de una venta|respuesta)' }).Count -eq 5) 'lee cuadros, conexion, ventas y respuesta'; Ok (-not (Test-Path (Join-Path $Br 'sicar-trabajo\registro-subido.txt'))) 'el registro sube enseguida'; Ok (@($ra | Where-Object { $_ -match 'autoprueba: barra \{.*CurrentBuild' }).Count -eq 1) 'lee como esta la barra de tareas'
Copy-Item $pl, (Join-Path $Br 'programa\ventanas.log') (New-Item -ItemType Directory -Force (Join-Path $Sal 'real'))
Get-Content $pl; Get-Content (Join-Path $Br 'programa\ventanas.log') | ForEach-Object { Write-Host "   $_" }
}
$uh = (Get-Date).ToUniversalTime().Hour; $z = @([TimeZoneInfo]::GetSystemTimeZones() | Where-Object { $x = ($uh + $_.GetUtcOffset((Get-Date)).TotalHours + 24) % 24; $x -ge 12 -and $x -lt 15 })[0].Id; Write-Host "  zona de prueba: $z"; tzutil /s $z; [TimeZoneInfo]::ClearCachedData()
Write-Host '== 10 se instala solo en una agencia que ya tenia el programa de antes'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match '\\real\\programa' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
if (-not (Get-CimInstance Win32_Process -Filter "Name='python.exe'" | Where-Object { $_.CommandLine -match 'mock' })) { $pl = Join-Path $env:RUNNER_TEMP 'pedidos.txt'; Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\mock.py'), $pl) -WindowStyle Hidden; Start-Sleep 2 }
Copy-Item (Join-Path $R 'sicar-subir.ps1') $DA -Force; Copy-Item (Join-Path $R 'sicar-subir.ps1') $sitio -Force; Copy-Item (Join-Path $R 'programa\*') (Join-Path $sitio 'programa') -Recurse -Force
$cfg0 = '{"suc":"lerma","tok":"no-tocar-' + ('x' * 40) + '","url":"http://127.0.0.1:8124/","pagina":"http://127.0.0.1:8123/"}'; [IO.File]::WriteAllText((Join-Path $DA 'cfg.json'), $cfg0); $env:NM_URL = 'http://127.0.0.1:8124/'; Remove-Item Env:NM_OPCION, Env:NM_PAGINA
New-Item -ItemType Directory -Force (Join-Path $DA 'sicar-trabajo') | Out-Null
$ss = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $DA 'sicar-subir.ps1') + '"')) -WindowStyle Hidden -PassThru; [void]$ss.WaitForExit(90000)
Get-Content (Join-Path $DA 'sicar-subir.log'); $LVA = Join-Path $DA 'programa\ventanas.log'
Ok (Hasta { Reg $LVA 'el CRM ya recibe los cuadros' } 120) 'se instalo solo y quedo conectado'; if (Test-Path (Join-Path $DA 'sicar-trabajo\instalar.log')) { Get-Content (Join-Path $DA 'sicar-trabajo\instalar.log') }
Ok (Hasta { Bot 'Precios' } 60) 'al empezar el dia sale Pendientes con lo que dice el CRM'; Ok (-not (Bot 'Insistir')) 'compu de gerente: sin lo de vendedores'; Foto '12-pendientes'; Pica 'Quejas'; Foto '12b-quejas'; Pica 'Queja de prueba 0'; Pica 'Queja resuelta'; Ok (Hasta { Reg $pl '"op": "pnd_qres"' } 15) 'queja resuelta se guarda en el CRM'; Pica 'Queja de prueba 1'; $c = Cajas; $c[0].SetFocus(); Start-Sleep -Milliseconds 300; [Windows.Forms.SendKeys]::SendWait('listo'); Pica 'Comentar'; Ok (Hasta { (Vent).FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, 'Comentario guardado'))) } 10) 'el comentario se guarda en el CRM'; Foto '12c-comentario'; Pica 'Regresar'; Pica 'Cerrar'; Start-Sleep 2; Ok (-not (Vent)) 'y el cuadro se quita'
Ok ((Get-Content (Join-Path $DA 'programa\pend-visto.txt') -Raw) -match 'manana') 'no vuelve a salir hasta la tarde'
Ok ($pa.HasExited) 'el programa viejo se apago (solo queda uno)'; $c9 = Get-Content (Join-Path $DA 'cfg.json') -Raw | ConvertFrom-Json; Ok ($c9.tok -match '^no-tocar' -and $c9.suc -eq 'lerma') 'conserva la llave de la agencia'
function MisPs { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosImprimir' -and $_.CommandLine -match '(agente|ventanas|financieras|compra|asistente|compu)\.ps1' }) }
Start-Sleep 25; $m0 = @{}; foreach ($q in (MisPs)) { $g = Get-Process -Id $q.ProcessId; $m0[$q.ProcessId] = $g.TotalProcessorTime.TotalMilliseconds }; Start-Sleep 40
$tot = 0; foreach ($q in (MisPs)) { $g = Get-Process -Id $q.ProcessId; $n = [regex]::Match($q.CommandLine, '(\w+)\.ps1').Groups[1].Value; $mb = [math]::Round($g.PrivateMemorySize64 / 1MB); $tot += $mb; Write-Host ("  peso {0}: {1} MB (en memoria {2} MB), procesador {3:N1}%" -f $n, $mb, [math]::Round($g.WorkingSet64 / 1MB), (($g.TotalProcessorTime.TotalMilliseconds - $m0[$q.ProcessId]) / 400)) }; Write-Host "  peso total: $tot MB"
$np = @(MisPs).Count; Ok ($np -eq 2) "sin nada que hacer solo quedan 2 procesos ($np)"
function Web($u) { try { $r = [Net.WebRequest]::Create($u).GetResponse(); $x = (New-Object IO.StreamReader($r.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd(); $r.Close(); return $x } catch { return "ERR $($_.Exception.Message)" } }
$w1 = Web 'http://127.0.0.1:47321/'; $cod = [regex]::Match($w1, 'CODIGO ([A-Z0-9]{6})').Groups[1].Value; Ok ($cod -and $w1 -match 'lerma') 'la placa contesta'; $dv = 'a3abadaa-e709-40df-93ec-53287ac77208'
Ok ((Web "http://127.0.0.1:47321/soy/XXXXXX/$dv") -match 'ERR' -and (Web "http://127.0.0.1:47321/soy/$cod/$dv") -match 'Guardado') 'solo guarda con su codigo'; Ok (Hasta { Reg $pl '"op": "vta_pc"' } 30) 'y se lo dice al CRM'
[IO.File]::WriteAllText((Join-Path $sitio 't.html'), '<title>Maxi Web</title><p>hola'); Start-Process 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe' -ArgumentList @('--no-first-run', "--user-data-dir=$($env:RUNNER_TEMP)\ped", '--app=http://127.0.0.1:8123/t.html')
Ok (Hasta { Reg (Join-Path $DA 'programa\financieras.log') 'arranca' } 40) 'el lector prende solo al abrir una financiera'; Get-Process msedge -EA SilentlyContinue | Stop-Process -Force -EA SilentlyContinue
[IO.File]::WriteAllText((Join-Path $DA 'programa\probar-compra.txt'), ''); $lc = Join-Path $DA 'programa\compra.log'; Ok (Hasta { Reg $lc 'arranca' } 30) 'compra prende solo cuando se ocupa'; Ok (Hasta { Reg $lc 'se apaga' } 120) 'y se apaga sola'
Ok (Hasta { Reg $pl '"op": "imp_cola"' } 40) 'sigue preguntando por hojas para imprimir'
Ok (-not (Test-Path (Join-Path ([Environment]::GetFolderPath('Desktop')) 'x'))) 'sin nada nuevo en el escritorio'
$fd = Join-Path $DA 'sicar-trabajo\pdf'; New-Item -ItemType Directory -Force $fd | Out-Null; $dw = Join-Path $env:USERPROFILE 'Downloads'; $rell = 'x' * 400
[IO.File]::WriteAllText("$fd\LER-900 factura.pdf", "%PDF-1.4 $rell"); (Get-Item "$fd\LER-900 factura.pdf").LastWriteTime = (Get-Date).AddDays(-2); [IO.File]::WriteAllText("$dw\LER-952 factura.pdf", 'otra')
[IO.File]::WriteAllText("$fd\LER-951 factura.pdf", "%PDF-1.4 $rell"); [IO.File]::WriteAllText("$fd\LER-952 factura.pdf", "%PDF-1.4 $rell"); $hh = [IO.File]::Open("$fd\LER-953 factura.pdf", 'Create', 'Write', 'None'); Start-Sleep 5; [IO.File]::WriteAllText("$fd\LER-951 factura.xml", "<?xml version=`"1.0`"?><cfdi>$rell</cfdi>")
Ok (Hasta { (Test-Path "$dw\LER-951 factura.pdf") -and (Test-Path "$dw\LER-951 factura.xml") } 25) 'al facturar, la factura y el XML quedan en Descargas'; Ok ((Get-Content "$dw\LER-952 factura.pdf" -Raw) -eq 'otra' -and (Test-Path "$dw\LER-952 factura (2).pdf")) 'no pisa un archivo que ya estaba'
Ok (-not (Test-Path "$dw\LER-953 factura.pdf")) 'no copia una a medio escribir'; $bb = [Text.Encoding]::ASCII.GetBytes("%PDF-1.4 $rell"); $hh.Write($bb, 0, $bb.Length); $hh.Close(); Ok (Hasta { Test-Path "$dw\LER-953 factura.pdf" } 25) 'y la copia en cuanto termina'
Remove-Item "$dw\LER-951 factura.pdf"; [IO.File]::WriteAllText("$fd\LER-951 factura.pdf", "%PDF-1.4 $rell"); Start-Sleep 12; Ok (-not (Test-Path "$dw\LER-951 factura.pdf") -and -not (Test-Path "$dw\LER-900 factura.pdf")) 'si la borran no regresa, y no saca facturas viejas'
$vja = Join-Path $DA 'sicar-trabajo\ventas-locales.json'; [IO.File]::WriteAllText($vja, '{"ventas":[]}'); Start-Sleep 3
$vv = '{"ventas":[{"es_moto":true,"ticket":1000,"serie_vin":"SYMYT3104V1000989","cliente":{"nombre":"X"},"articulos":[{"descripcion":"MOTO"}],"sugerido":{"enganche":900,"financiera":0},"factura":{"serie_folio":"LER-950","fecha":"' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '","total":20000}}]}'; [IO.File]::WriteAllText($vja, $vv); Ok (Hasta { Bot 'Listo' } 12) 'y ahi mismo abre el cuadro de una venta nueva'; Foto '11-agencia'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosImprimir' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }; $script:hubo10 = $true
Write-Host '== 11 paquete de vendedores'
$LlP = Join-Path $env:RUNNER_TEMP 'llave-prueba'; pip install --quiet cryptography; python .github\prueba\firma-cambia.py llave $sitio $LlP; Ok ($LASTEXITCODE -eq 0) 'el sitio de prueba firma con su llave'; $DV = Join-Path $env:LOCALAPPDATA 'NovamotosVendedor'; $env:NM_PAGINA = 'http://127.0.0.1:8123/'; $env:NM_OPCION = '1'; $iv = Join-Path $sitio 'programa\instalar-vendedores.bat'
$o = cmd /c $iv 2>&1 | Out-String; Ok ($o -match 'ya tiene el paquete de gerentes' -and -not (Test-Path $DV)) 'no se instala encima del de gerentes'
Rename-Item (Join-Path $DA 'cfg.json') 'cfg.guardada'; Remove-Item (Join-Path $es 'CRM Novamotos.lnk') -Force -ErrorAction SilentlyContinue; $n0 = @(Get-Content $pl).Count; $env:NM_EQUIPO = '1'; $o = cmd /c $iv 2>&1 | Out-String; Write-Host $o; Ok ($o -match 'Listo \(version') 'pide permiso, lo aprueban y se instala'
$PV = Join-Path $DV 'programa'; Ok (-not (Test-Path (Join-Path $PV 'compra.ps1')) -and (Test-Path (Join-Path $PV 'financieras.ps1')) -and (Test-Path (Join-Path $PV 'asistente.ps1')) -and -not (Test-Path (Join-Path $PV 'extension')) -and -not (Test-Path (Join-Path $DV 'SumatraPDF.exe')) -and -not (Test-Path (Join-Path $DV 'sicar-subir.ps1'))) 'solo trae el CRM, Pendientes y financieras'; Remove-Item Env:NM_EQUIPO; $eq = Get-Content (Join-Path $DV 'equipo.log') -Raw -Encoding UTF8; Ok ($eq -match 'WhatsApp: (instalado|ya estaba)' -and $eq -match 'a la barra: \d' -and $eq -notmatch 'horario|NO SE PUDO') 'WhatsApp, accesos e iconos; sin horario en compus de vendedores'
Ok (Hasta { Bot 'Insistir' } 60) 'sale Pendientes de vendedores'; Ok (-not (Bot 'Quejas')) 'sin lo de gerentes'; Foto '13-vendedor'; Pica 'Esperando respuesta'; Foto '13b-desconectado'; Pica 'Regresar'; Pica 'Citas'; Foto '13c-citas'
$mc = 'Mar' + [char]237 + 'a Falsa'; Pica $mc; Ok (Hasta { @(Get-Content $pl | Where-Object { $_ -match 'pnd_wa' -and $_ -match '7220000077' }).Count -eq 1 } 15) 'al picar un cliente avisa al CRM'; Ok (Hasta { Reg (Join-Path $PV 'ventanas.log') 'WhatsApp desde ci \(app\)' } 15) 'y abre su WhatsApp en la app'; Start-Sleep 12; Foto '13d-whatsapp'; Ok (-not (Bot $mc)) 'se quita de la lista'
Pica 'Pedro Falso'; Start-Sleep 8; Foto '13e-whatsapp2'; $ws = @(Get-Process | Where-Object { $_.ProcessName -match 'WhatsApp' }); Write-Host "  WhatsApp: $(@($ws | ForEach-Object { $_.ProcessName + '|' + $_.MainWindowTitle }) -join ', ')"; Ok (@($ws | Where-Object { $_.MainWindowTitle }).Count -le 1 -and $ws.Count -ge 1) 'dos clientes, una sola ventana de WhatsApp'; Ok (@(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'wa\.me' }).Count -eq 0) 'y ninguna pestana en el navegador'
Ok (Test-Path (Join-Path $es 'CRM Novamotos.lnk')) 'CRM como app'; Pica 'Cerrar'; Ok (Hasta { Bur } 10) 'al cerrar se hace burbuja'; PicaBur; Ok (Hasta { Bot 'Citas' } 10) 'y se abre otra vez'; Start-Sleep 15
$bj = Join-Path $env:USERPROFILE 'Downloads'; New-Item -ItemType Directory -Force $bj | Out-Null; [IO.File]::WriteAllBytes((Join-Path $bj 'wats-ab12-1de2-rabbit-125.mp4'), (New-Object byte[] 5000)); Start-Sleep 4; Ok (-not (Reg (Join-Path $PV 'ventanas.log') 'a WhatsApp')) 'videos: espera a que bajen todos'
[IO.File]::WriteAllBytes((Join-Path $bj 'wats-ab12-2de2-rabbit-125.jpg'), (New-Object byte[] 900)); Ok (Hasta { Reg (Join-Path $PV 'ventanas.log') 'a WhatsApp: 2 copiado' } 20) 'videos: los copia'; Start-Sleep 5; $fd = @(powershell.exe -NoProfile -Sta -Command "Add-Type -AssemblyName System.Windows.Forms; [Windows.Forms.Clipboard]::GetFileDropList()"); Write-Host "  $($fd -join ' | ')"; Ok ($fd.Count -eq 2 -and (Test-Path $fd[0]) -and @(Get-ChildItem $bj -Filter 'wats-*').Count -eq 0) 'quedan en el portapapeles como archivos y no ensucian Descargas'; Foto '13f-wats'
function CrmN { return @([Vb]::De('CRM Novamotos', 'Chrome_WidgetWin') | Where-Object { $_ -ne [IntPtr]::Zero }).Count }
function Naveg { return @($AE::RootElement.FindAll('Children', (New-Object $PC ($AE::ClassNameProperty, 'Chrome_WidgetWin_1'))) | Where-Object { $_.Current.Name -match 'CRM Novamotos|crm-nm' }).Count }
Remove-Item (Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'), (Join-Path $env:LOCALAPPDATA 'novamotos-crm.txt') -Force -ErrorAction SilentlyContinue; Ok (Hasta { (CrmN) -eq 1 } 60) 'CRM cerrado: el programa lo vuelve a abrir solo'; Start-Sleep 50; Ok ((Naveg) -eq 1) "y no abre dos ($(Naveg))"
Remove-Item (Join-Path $env:LOCALAPPDATA 'novamotos-crm.txt') -Force -EA SilentlyContinue; Get-Process chrome, msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Ok (Hasta { (CrmN) -eq 1 } 60) 'si lo cierran otra vez, tambien'; Foto '0-crm2'
[IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'), 'x'); Start-Sleep 4; Get-Process chrome, msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
$ops = @(Get-Content $pl | Select-Object -Skip $n0 | ForEach-Object { ($_ | ConvertFrom-Json).op } | Sort-Object -Unique); Write-Host "  $ops"; Ok (@($ops | Where-Object { $_ -notlike 'pnd_*' }).Count -eq 0) 'no toca SICAR, impresora ni ventas'; Ok (@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosVendedor' }).Count -eq 2) 'dos procesos nada mas'
Start-Process 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe' -ArgumentList @('--no-first-run', "--user-data-dir=$($env:RUNNER_TEMP)\ped", '--app=http://127.0.0.1:8123/t.html'); Ok (Hasta { Reg (Join-Path $PV 'financieras.log') 'arranca' } 40) 'el lector prende solo al abrir una financiera'
Ok (Hasta { (Test-Path (Join-Path $DV 'version-avisada.txt')) -and (Reg $pl '"op": "pnd_aqui"') } 40) 'el de vendedores le confirma su version al CRM'; Remove-Item (Join-Path $DV 'uso-enviado.txt') -Force -EA SilentlyContinue; $uh = (Get-Date).ToString('yyyy-MM-dd'); Get-Content (Join-Path $PV "uso-$uh.txt") | ForEach-Object { Write-Host "  uso $_" }; Ok (Reg (Join-Path $PV "uso-$uh.txt") '\|pen' -and (Reg (Join-Path $PV "uso-$uh.txt") '\|wat')) 'anota que usaron Pendientes y los videos'; Ok (Hasta { Reg $pl ('"uso": "' + $uh + ':pen=\d+@\d\d:\d\d,wat=1@') } 330) 'y se lo manda al CRM'; Ok (Test-Path (Join-Path $PV 'actividad-on.txt')) 'el CRM prende la medicion'; [IO.File]::WriteAllText((Join-Path $PV "act-$uh.json"), '{"s":{"SIC":120}}'); Ok (Hasta { Reg $pl '"op": "pnd_act"' } 100) 'y manda los totales del dia'; Select-String -Path $pl -Pattern 'pnd_act"' | Select-Object -Last 1 | ForEach-Object { Write-Host "  $($_.Line.Substring(0, [math]::Min(260, $_.Line.Length)))" }; Select-String -Path $pl -Pattern 'pnd_aqui' | Select-Object -Last 1 | ForEach-Object { Write-Host "  $($_.Line.Substring(0, [math]::Min(300, $_.Line.Length)))" }
Get-Content (Join-Path $PV 'ventanas.log'), (Join-Path $DV 'registro.txt') | ForEach-Object { Write-Host "   $_" }; Get-Process chrome, msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
$vf = Join-Path $sitio 'programa\version.json'; $j = Get-Content $vf -Raw | ConvertFrom-Json; $j.version = '9.9.9'; [IO.File]::WriteAllText($vf, ($j | ConvertTo-Json -Depth 6)); [IO.File]::WriteAllText((Join-Path $DV 'actualizar.txt'), ''); Ok (Hasta { Reg (Join-Path $DV 'registro.txt') 'SIN FIRMA: la version 9.9.9' } 40) 'compu de vendedor: sin firma no se instala'; Ok (-not (Reg (Join-Path $DV 'registro.txt') '-> 9.9.9')) 'y se queda como estaba'; python .github\prueba\firma-cambia.py firma $sitio $LlP; [IO.File]::WriteAllText((Join-Path $DV 'actualizar.txt'), ''); Ok (Hasta { Reg (Join-Path $DV 'registro.txt') '-> 9.9.9' } 40) 'se actualiza a distancia (aunque el cuadro este abierto)'; Ok (-not (Test-Path (Join-Path $PV 'compra.ps1'))) 'y sigue trayendo solo lo suyo'; Foto '14-barra-vendedor'
$env:NM_OPCION = '9'; cmd /c $iv | Out-Null; Ok (-not (Test-Path $DV)) 'se quita completo'; Rename-Item (Join-Path $DA 'cfg.guardada') 'cfg.json'
Write-Host '== 10b serie desde el articulo de SICAR y ventas locales'
$tx = [IO.File]::ReadAllText((Join-Path $R 'sicar-subir.ps1')); $Utf8 = New-Object Text.UTF8Encoding $false
$Aqui = $DA; $Trabajo = Join-Path $DA 'sicar-trabajo'; function L($t) { Write-Host "   $t" }; function A($x) { $r = New-Object Collections.ArrayList; if ($null -ne $x) { foreach ($i in $x) { [void]$r.Add($i) } }; return , $r.ToArray() }
$VIN = New-Object Text.RegularExpressions.Regex '(?<![A-Z0-9])[A-HJ-NPR-Z0-9]{17}(?![A-Z0-9])'
function Q($sql, $db) { $script:sql = $sql; $f = New-Object Collections.Generic.List[object]; $f.Add([object[]]@("0989KB250BLANCO/GRIS", "VEHICULO NUEVO MARCA:Winmex NUMERO DE SERIE: SYMYT3104V1000989 NUMERO DE PEDIMENTO:261617856002895")); return , $f }
$items = @{ '1' = @([ordered]@{ cantidad = 1; clave = '0989KB250BLANCO/GRIS'; descripcion = 'KB 250'; importe = 32000.0 }); '2' = @([ordered]@{ cantidad = 1; clave = "O'BR"; descripcion = 'CASCO'; importe = 900.0 }) }
Invoke-Expression ([regex]::Match($tx, '(?s)\$vinArt = @\{\}.*?\$vinArt = @\{\} \}').Value); Ok ($vinArt['0989KB250BLANCO/GRIS'] -eq 'SYMYT3104V1000989') "toma la serie del articulo: $($vinArt.Values)"
$lista = @([ordered]@{ ticket = 480; es_moto = $true; serie_vin = 'SYMYT3104V1000989'; total = 32000.0; cliente = @{ nombre = 'X'; ficha = 'privado' }; articulos = @(@{ descripcion = 'KB' }); sugerido = @{ enganche = 0 }; factura = [ordered]@{ serie_folio = 'VALL-299'; fecha = (Get-Date).ToString('yyyy-MM-dd') + ' 13:20:52'; total = 32000.0; xml = 'pesado' } })
Invoke-Expression ([regex]::Match($tx, "(?s)  if \(Test-Path \(Join-Path \`$Aqui 'programa\\version.json'\)\) \{\r?\n    try \{\r?\n      \`$hoyL.*?ventas-locales: .*?\r?\n  \}").Value); $lo = Get-Content (Join-Path $Trabajo 'ventas-locales.json') -Raw; Ok ($lo -match 'VALL-299' -and $lo -notmatch 'pesado|privado') 'deja la venta en la compu, sin XML ni datos personales de mas'
Write-Host '== 9 quitar y diagnostico'
$env:NM_PAGINA = 'http://127.0.0.1:8123/'; $env:NM_OPCION = '9'; cmd /c (Join-Path $sitio 'programa\instalar-novamotos.bat'); Ok (-not (Test-Path $D)) 'quitar borra la prueba'; Ok ((Test-Path (Join-Path $DA 'cfg.json'))) 'quitar no toca la agencia'
Publica0 'exit 9'; $env:NM_OPCION = '0'; $o = cmd /c (Join-Path $sitio 'programa\instalar-novamotos.bat') 2>&1 | Out-String; Write-Host $o; Ok ($o -match 'NO SALIO EL CUADRO') 'si no abre, el instalador dice por que'
Write-Host "FALLAS: $($script:mal)"; if ($script:mal) { exit 1 }
