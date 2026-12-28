# banca.ps1 - Novamotos: movimientos de la banca en linea para los gastos del Ejecutivo (Fer 27-dic: «solo lectura y que Sergio lo autorice con un permiso en la compu y aparte salga el cuadro»)
# SOLO LECTURA. Lee el texto que la pagina ya tiene en pantalla cuando Sergio entro por su cuenta y abrio sus movimientos. No pica, no escribe, no navega, no guarda la pagina y no usa la sesion.
# No trabaja si: no es la compu de Sergio (lo decide el CRM), el no dijo que si, la pagina no es del banco, o hay un cuadro de contrasena o token a la vista.
# Mientras esta el banco al frente se ve su cuadro, con «Desconectar». Si el cuadro no se puede ver, no se lee.
# Etapa 1: manda una muestra TAPADA (letras en x, numeros en 9) para saber como viene la tabla. No manda importes, conceptos, nombres, saldos ni cuentas.
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui; $Utf8 = New-Object Text.UTF8Encoding $false
function Anota($t) { try { [IO.File]::AppendAllText((Join-Path $Base 'registro.txt'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " banca: $t`r`n", $Utf8) } catch {} }
$TITULO = 'banco ?azteca|banca (?:empresarial|en l[i\u00ed]nea|digital)'
$BANCO = '(^|\.)bancoazteca\.com\.mx$'
function EsBanco($u) { try { $z = [Uri]$u; if ($z.Scheme -ne 'https' -and -not $env:NM_BANCA_PRUEBA) { return $false }; return $z.Host.ToLower() -match $BANCO } catch { return $false } }
function Llano($s) { return ([regex]::Replace(([string]$s).Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '')).ToLower() }
$SABIDAS = @('fecha hora concepto descripcion movimiento movimientos cargo cargos abono abonos retiro retiros deposito depositos importe monto saldo saldos referencia folio operacion operaciones tipo cuenta cuentas estado de del la el al y a por en periodo desde hasta consulta consultar buscar filtrar filtro exportar descargar excel pdf csv txt imprimir detalle ver mas anterior siguiente pagina total todos hoy ultimos dias mes mxn pesos inicial final ene feb mar abr may jun jul ago sep oct nov dic enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre' -split ' ')
$RxFecha = '^\s*(?:\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}|\d{4}-\d{1,2}-\d{1,2}|\d{1,2}[ /-](?:de )?[a-z\u00e9]{3,10}\.?(?:[ /-](?:de |del )?\d{2,4})?)(?:[ T,]+\d{1,2}:\d{2}.*)?\s*$'
$RxImporte = '^\s*[+(-]?\s*\$?\s*-?\d{1,3}(?:,?\d{3})*\.\d{2}\)?\s*(?:mxn|m\.n\.)?\s*$'
function Tapa($t) {   # lo que no esta en la lista queda en x; los importes quedan todos iguales y de los numeros largos no se sabe ni el largo
  if ($t -match "(?i)$RxImporte") { return $(if ($t -match '[(-]') { '-' } elseif ($t -match '\+') { '+' } else { '' }) + $(if ($t.Contains('$')) { '$' } else { '' }) + '9,999.99' }
  if ($t -match "(?i)$RxFecha") { return [regex]::Replace([regex]::Replace($t, '\d', '9'), '\p{L}+', { param($m) if ($SABIDAS -contains (Llano $m.Value)) { $m.Value } else { 'xxx' } }) }
  $r = [regex]::Replace($t, '[\p{L}\p{N}]+', { param($m) if ($SABIDAS -contains (Llano $m.Value)) { $m.Value } elseif ($m.Value -match '^\d+$') { '999' } else { 'xxx' } }); if ($r.Length -gt 90) { $r = $r.Substring(0, 90) }; return $r
}
function Renglones($l) { $n = 0; $f = -99; for ($i = 0; $i -lt $l.Count; $i++) { if ($l[$i] -match "(?i)$RxFecha") { $f = $i } elseif ($i - $f -le 8 -and $l[$i] -match "(?i)$RxImporte") { $n++; $f = -99 } }; return $n }   # cuantos renglones traen fecha y luego un importe
function EsLista($l) { return [bool](@($l | Where-Object { (Llano $_) -match '\b(movimientos|estado de cuenta|ultimas operaciones)\b' }).Count) }
if ($SoloFunciones) { return }

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, PresentationFramework, PresentationCore, WindowsBase
Add-Type -TypeDefinition 'using System;using System.Text;using System.Runtime.InteropServices;public static class NmB{[DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetClassName(IntPtr h,StringBuilder s,int n);public static string T(IntPtr h){var s=new StringBuilder(500);GetWindowText(h,s,500);return s.ToString();}public static string C(IntPtr h){var s=new StringBuilder(100);GetClassName(h,s,100);return s.ToString();}}'
$AE = [Windows.Automation.AutomationElement]; $CT = [Windows.Automation.ControlType]; $VP = [Windows.Automation.ValuePattern]; $Ab = [Windows.Automation.TreeScope]::Descendants
function Con($p, $v) { return (New-Object Windows.Automation.PropertyCondition ($p, $v)) }
function Pagina {   # la pagina del banco que esta al frente, o nada
  $h = [NmB]::GetForegroundWindow(); if ([NmB]::C($h) -ne 'Chrome_WidgetWin_1' -or [NmB]::T($h) -notmatch $TITULO) { return $null }
  $d = $AE::FromHandle($h).FindFirst($Ab, (Con $AE::ControlTypeProperty $CT::Document)); if (-not $d) { return $null }
  $u = ''; try { $u = [string]$d.GetCurrentPattern($VP::Pattern).Current.Value } catch {}; if (-not (EsBanco $u)) { return $null }
  return @{ d = $d; url = $u }
}
function Clave($d) { return [bool]$d.FindFirst($Ab, (Con $AE::IsPasswordProperty $true)) }
function Textos($d) {   # en vista completa: en una tabla Chrome da las celdas como datos y su letra solo sale asi
  $cr = New-Object Windows.Automation.CacheRequest; $cr.Add($AE::NameProperty); $cr.TreeFilter = [Windows.Automation.Automation]::RawViewCondition; $a = $cr.Activate(); try { $r = $d.FindAll($Ab, (Con $AE::ControlTypeProperty $CT::Text)) } finally { $a.Dispose() }
  $o = New-Object Collections.Generic.List[string]; foreach ($e in $r) { $n = ([string]$e.Cached.Name).Trim(); if ($n) { $o.Add($n) }; if ($o.Count -ge 4000) { break } }; return , $o
}
$mx = New-Object Threading.Mutex($false, ('Local\Banca-' + (Split-Path -Leaf $Base))); try { if (-not $mx.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] {}
$si = Join-Path $Aqui 'banca-si.txt'; $no = Join-Path $Aqui 'banca-no.txt'; $es = Join-Path $Aqui 'banca-espera.txt'; $ya = Join-Path $Aqui 'banca-muestra.txt'
if (Test-Path $no) { exit 0 }; $k = Join-Path $Base 'oficina.txt'; if (-not (Test-Path $k)) { exit 0 }; $tk = [IO.File]::ReadAllText($k).Trim(); if (-not $tk) { exit 0 }
if ((Test-Path $es) -and (Get-Date) -lt [datetime]([IO.File]::ReadAllText($es))) { exit 0 }
$hay = $null; for ($i = 0; $i -lt 8 -and -not $hay; $i++) { if ($i) { Start-Sleep -Milliseconds 1200 }; try { $hay = Pagina } catch {} }; if (-not $hay) { exit 0 }   # Chrome tarda unos segundos en dar la pagina la primera vez
$U = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'; try { $c = [IO.File]::ReadAllText((Join-Path $Base 'cfg.json'), $Utf8) | ConvertFrom-Json; if ($c.url) { $U = [string]$c.url } } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
function Pide($o) {
  $o.op = 'pnd_gastos'; $o.impr = $tk; $o.pc = $env:COMPUTERNAME; $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 4))
  $q = [Net.WebRequest]::Create($U); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 30000; $q.ContentLength = $b.Length; $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close()
  $p = $q.GetResponse(); $l = $p.Headers['Location']; if ([int]$p.StatusCode -ge 300 -and $l) { $p.Close(); $q = [Net.WebRequest]::Create($l); $q.Timeout = 30000; $p = $q.GetResponse() }
  $r = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $r.ReadToEnd(); $r.Close(); $p.Close(); return ($t | ConvertFrom-Json)
}
function Espera($h) { [IO.File]::WriteAllText($es, (Get-Date).AddHours($h).ToString('s')) }
function Ventana($xaml) { return [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader ([xml]$xaml))) }
$Cab = 'xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True" Background="Transparent" Topmost="True" ShowActivated="False" FontFamily="Segoe UI"'
$ia = [char]0xED; $oa = [char]0xF3; $aa = [char]0xE1; $abre = [char]0xBF; $nt = [char]0xF1
$TextoAut = @"
Deseo que el programa de Novamotos lea los movimientos de esta banca para registrar los gastos de la empresa, y lo autorizo.

- Tengo permiso para consultar esta cuenta.
- Lee fecha, concepto e importe, y solo cuando yo ya entr$([char]0xE9) y abro Movimientos.
- Al Ejecutivo llegan los totales por rubro. Al principio solo manda c$($oa)mo viene la tabla, con letras y n$([char]0xFA)meros tapados.
- No lee mi contrase$($nt)a ni mi token, no pica nada y no mueve dinero.
- Puedo quitar este permiso cuando quiera, con el bot$($oa)n Desconectar.
"@ -replace "`r", ''
function Permiso {   # una sola vez (Fer 27-dic: «que pueda autorizar una vez... que el declare que el desea y autoriza»). 'si', 'no' o '' si nadie contesto en 20 min
  $v = Ventana "<Window $Cab Title=`"Autorizar lectura de la banca`" Width=`"480`" ShowInTaskbar=`"True`"><Border Background=`"White`" CornerRadius=`"16`" BorderBrush=`"#D9DEE3`" BorderThickness=`"1`" Margin=`"8`" Padding=`"22,20`"><StackPanel><TextBlock Text=`"Autorizar lectura de la banca`" FontSize=`"19`" FontWeight=`"SemiBold`" Foreground=`"#1F2A33`"/><TextBlock x:Name=`"in`" TextWrapping=`"Wrap`" FontSize=`"14`" Foreground=`"#3E4C59`" Margin=`"0,8,0,12`"/><Border Background=`"#F5F7F9`" CornerRadius=`"10`" Padding=`"14,12`"><TextBlock x:Name=`"tx`" TextWrapping=`"Wrap`" FontSize=`"14`" Foreground=`"#1F2A33`" LineHeight=`"21`"/></Border><CheckBox x:Name=`"ck`" FontSize=`"14`" Foreground=`"#1F2A33`" Margin=`"2,14,0,14`" VerticalContentAlignment=`"Center`"/><Grid><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"10`"/><ColumnDefinition/></Grid.ColumnDefinitions><Button x:Name=`"n`" Height=`"42`" FontSize=`"15`" Background=`"#EEF2F5`" BorderThickness=`"0`" Foreground=`"#1F2A33`" Content=`"Ahora no`"/><Button x:Name=`"s`" Grid.Column=`"2`" Height=`"42`" FontSize=`"15`" FontWeight=`"SemiBold`" Background=`"#1B9DDA`" BorderThickness=`"0`" Foreground=`"White`" Content=`"Autorizo`" IsEnabled=`"False`"/></Grid></StackPanel></Border></Window>"
  $v.FindName('in').Text = "Soy Ana, la IA de Novamotos. Solo se lo pregunto esta vez; despu$([char]0xE9)s se conecta solo cuando abra su banca."; $v.FindName('tx').Text = $TextoAut; $v.FindName('ck').Content = "Lo le$ia y estoy de acuerdo"
  $v.FindName('ck').Add_Click({ $v.FindName('s').IsEnabled = [bool]$v.FindName('ck').IsChecked })
  $script:R = ''; $v.FindName('s').Add_Click({ $script:R = 'si'; $v.Close() }); $v.FindName('n').Add_Click({ $script:R = 'no'; $v.Close() })
  $v.Add_Loaded({ $a = [Windows.SystemParameters]::WorkArea; $v.Left = $a.Left + ($a.Width - $v.ActualWidth) / 2; $v.Top = $a.Top + [math]::Max(0, ($a.Height - $v.ActualHeight) / 3) })
  $tm = New-Object Windows.Threading.DispatcherTimer; $tm.Interval = [TimeSpan]::FromMinutes(20); $tm.Add_Tick({ $tm.Stop(); $v.Close() }); $tm.Start(); [void]$v.ShowDialog(); $tm.Stop(); return $script:R
}
try {
  if ((Test-Path $si) -and -not [IO.File]::ReadAllText($si, $Utf8).StartsWith('autorizacion 2')) { Remove-Item $si -Force }   # el permiso de la 1.14.7 decia menos cosas: se pide otra vez, ya con la declaracion completa
  if (-not (Test-Path $si)) {
    $r = Pide @{ hola = 1 }; if (-not $r.ok) { Espera $(if ($r.err -eq 'perm') { 24 } else { 1 }); exit 0 }
    $z = Permiso; if ($z -ne 'si') { Espera $(if ($z -eq 'no') { 24 } else { 1 }); Anota $(if ($z -eq 'no') { 'dijo que ahora no' } else { 'nadie contesto el permiso' }); exit 0 }
    [IO.File]::WriteAllText($si, "autorizacion 2`r`n$((Get-Date).ToString('s')) $env:COMPUTERNAME\$env:USERNAME`r`n`r`n$TextoAut", $Utf8); Anota 'autorizaron la lectura en pantalla (autorizacion 2)'
  }
  $script:V = Ventana "<Window $Cab Title=`"Conectado a banca en linea`" Width=`"300`" ShowInTaskbar=`"False`"><Border Background=`"White`" CornerRadius=`"14`" BorderBrush=`"#D9DEE3`" BorderThickness=`"1`" Margin=`"6`" Padding=`"16,13`"><StackPanel><StackPanel Orientation=`"Horizontal`"><Ellipse x:Name=`"p`" Width=`"10`" Height=`"10`" Fill=`"#2E9E5B`" Margin=`"0,2,8,0`"/><TextBlock Text=`"Conectado a banca en l$($ia)nea`" FontSize=`"15`" FontWeight=`"SemiBold`" Foreground=`"#1F2A33`"/></StackPanel><TextBlock x:Name=`"e`" TextWrapping=`"Wrap`" FontSize=`"13`" Foreground=`"#3E4C59`" Margin=`"18,4,0,10`"/><Button x:Name=`"q`" Height=`"32`" FontSize=`"13`" Background=`"#EEF2F5`" BorderThickness=`"0`" Foreground=`"#1F2A33`" Content=`"Desconectar`"/></StackPanel></Border></Window>"
  $script:Est = $V.FindName('e'); $script:Est.Text = 'Solo lectura. Abra Movimientos para leerlos.'
  $V.FindName('q').Add_Click({ [IO.File]::WriteAllText($no, (Get-Date).ToString('s')); Remove-Item $si -Force -ErrorAction SilentlyContinue; Anota 'lo desconectaron en pantalla'; $script:V.Close() })
  $V.Add_Loaded({ $a = [Windows.SystemParameters]::WorkArea; $script:V.Left = $a.Right - $script:V.ActualWidth - 8; $script:V.Top = $a.Top + 90 })
  $script:Vi = Get-Date; $script:Hu = ''; $script:Man = [datetime]::MinValue; $script:Er = ''
  function Vuelta {
    $p = Pagina
    if (-not $p) { if ([NmB]::T([NmB]::GetForegroundWindow()) -ne $script:V.Title) { $script:V.Hide() }; if (((Get-Date) - $script:Vi).TotalMinutes -gt 3) { $script:V.Close() }; return }
    $script:Vi = Get-Date; if (-not $script:V.IsVisible) { $script:V.Show(); return }   # primero se ve el cuadro; se lee hasta la siguiente vuelta
    if (Clave $p.d) { $script:Est.Text = "En pausa: hay una contrase$($nt)a o token en pantalla."; return }
    $l = Textos $p.d; if (-not (EsLista $l)) { $script:Est.Text = 'Solo lectura. Abra Movimientos para leerlos.'; return }
    $n = Renglones $l; $script:Est.Text = "Solo lectura. Veo $n movimientos en esta p$($aa)gina."
    $ta = (@($l | ForEach-Object { Tapa $_ }) -join "`n"); if ($ta.Length -gt 12000) { $ta = $ta.Substring(0, 12000) }
    $h = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($Utf8.GetBytes((@($ta -split "`n" | Select-Object -Unique) -join "`n")))); if ($h -eq $script:Hu -or (Get-Date) -lt $script:Man) { return }
    $dia = (Get-Date).ToString('yyyy-MM-dd'); $q = @(); if (Test-Path $ya) { $q = @([IO.File]::ReadAllLines($ya) | Where-Object { $_.StartsWith($dia) }) }; if ($q.Count -ge 5 -or $q -contains "$dia $h") { $script:Hu = $h; return }   # cinco formas distintas al dia, cuando mucho
    $script:Man = (Get-Date).AddMinutes(10)
    $r = Pide @{ banca = 1; mu = (@{ v = 1; sitio = ([Uri]$p.url).Host; n = $n; textos = $l.Count; t = $ta } | ConvertTo-Json -Compress) }
    if ($r.ok) { $script:Hu = $h; $script:Man = [datetime]::MinValue; [IO.File]::WriteAllLines($ya, [string[]](@($q) + "$dia $h")); Anota "muestra tapada enviada ($n renglones)" } else { Anota "el CRM no recibio la muestra: $($r.err)" }
  }
  $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromSeconds(3)
  $t.Add_Tick({ $t.Stop(); $sw = [Diagnostics.Stopwatch]::StartNew(); try { Vuelta } catch { $m = $_.Exception.Message; if ($m -ne $script:Er) { $script:Er = $m; Anota "aviso: $m" } }; $t.Interval = [TimeSpan]::FromMilliseconds([math]::Min(20000, [math]::Max(3000, $sw.ElapsedMilliseconds * 8))); if (-not $script:Fin) { $t.Start() } })
  $script:Fin = $false; $ap = New-Object Windows.Application; $ap.ShutdownMode = 'OnExplicitShutdown'; $V.Add_Closed({ $script:Fin = $true; $t.Stop(); $ap.Shutdown() }); $V.Show(); $t.Start(); [void]$ap.Run()
} catch { Anota "ERROR $($_.Exception.Message)"; try { Espera 1 } catch {} }
exit 0
