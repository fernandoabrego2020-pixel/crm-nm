# ventanas.ps1 - Novamotos: cuadros de «Tramitar venta» en la compu de la agencia
# Se factura -> hoja verde -> precio y enganche (30 s) -> de quien es -> de donde llego -> reporte de ventas.
# Lo prende y lo cuida agente.ps1. Se actualiza solo desde la pagina del CRM (carpeta programa).
# Una venta de prueba se abre dejando el archivo probar.txt en esta carpeta (acceso directo «Probar venta»).
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing, System.IO.Compression
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
$Base = Split-Path -Parent $Aqui
$DirV = Join-Path $Aqui 'ventas'
$Utf8 = New-Object Text.UTF8Encoding $false
$CulMx = [Globalization.CultureInfo]::GetCultureInfo('es-MX')
$Inv = [Globalization.CultureInfo]::InvariantCulture
New-Item -ItemType Directory -Force -Path $DirV | Out-Null

function Log($t) {
  try {
    $f = Join-Path $Aqui 'ventanas.log'
    if ((Test-Path $f) -and (Get-Item $f).Length -gt 1MB) { Move-Item $f "$f.1" -Force }
    [IO.File]::AppendAllText($f, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $t + "`r`n", $Utf8)
  } catch {}
}
function LeeJson($f) { if (Test-Path $f) { try { return ([IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json) } catch {} }; return $null }
$Cfg = LeeJson (Join-Path $Base 'cfg.json'); if (-not $Cfg) { $Cfg = New-Object psobject }
$Datos = LeeJson (Join-Path $Aqui 'datos.json')
$Suc = [string]$Cfg.suc; if (-not $Suc) { $Suc = 'lerma' }
$Seg = 30; if ($Datos -and $Datos.segundos) { $Seg = [int]$Datos.segundos }
function ListaDe($que) { if ($Datos -and $Datos.$que -and $Datos.$que.$Suc) { return @($Datos.$que.$Suc) }; return @() }

# ---------- dinero ----------
function Num($t) { $s = ([string]$t) -replace '[^\d.]', ''; $n = 0.0; if ($s -and [double]::TryParse($s, [Globalization.NumberStyles]::AllowDecimalPoint, $Inv, [ref]$n)) { return [math]::Round($n, 2) }; return 0.0 }
function Pesos($n) { $n = [double]$n; if ($n -eq [math]::Floor($n)) { return '$' + $n.ToString('N0', $CulMx) }; return '$' + $n.ToString('N2', $CulMx) }

# ---------- ventas: cada una se guarda en disco para seguir donde iba si se apaga la compu ----------
$script:Ventas = New-Object Collections.ArrayList
function Guarda($v) {
  $o = [ordered]@{}; foreach ($k in $v.Keys) { if ($k -notlike '_*') { $o[$k] = $v[$k] } }
  $f = Join-Path $DirV ($v.fol + '.json')
  [IO.File]::WriteAllText("$f.tmp", ($o | ConvertTo-Json -Depth 4), $Utf8)
  Move-Item "$f.tmp" $f -Force
}
function NuevaVenta($d) {
  $v = [ordered]@{ fol = ''; serie = ''; articulo = ''; cliente = ''; ticket = 0; precio = 0.0; enganche = 0.0; prueba = $false; pdf = ''
    paso = 'verde'; vend = ''; orig = ''; verde = 'no'; paquete = 'no'; reporte = 'no'; archivo = ''; creada = (Get-Date).ToString('s'); quienAt = '' }
  foreach ($k in $d.Keys) { $v[$k] = $d[$k] }
  $v._limite = $null; $v._edita = $false; $v._sig = [datetime]::MinValue; $v._re = [datetime]::MinValue
  [void]$script:Ventas.Add($v); Guarda $v; Log ("venta $($v.fol): entra")
  return $v
}
function Retoma {
  foreach ($f in (Get-ChildItem $DirV -Filter '*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)) {
    $j = LeeJson $f.FullName; if (-not $j) { continue }
    if (((Get-Date) - $f.LastWriteTime).TotalDays -gt 7) { Remove-Item $f.FullName -Force; continue }
    if (($j.paso -eq 'fin' -and $j.paquete -eq 'si' -and $j.verde -ne 'pedida') -or ((Get-Date) - $f.LastWriteTime).TotalHours -gt 12) { continue }
    $v = [ordered]@{}; foreach ($p in $j.PSObject.Properties) { $v[$p.Name] = $p.Value }
    $v._limite = $null; $v._edita = $false; $v._sig = [datetime]::MinValue; $v._re = [datetime]::MinValue
    if ($v.paquete -eq 'mandando') { $v.paquete = 'fallo' }
    [void]$script:Ventas.Add($v); Log ("venta $($v.fol): sigue en $($v.paso)")
  }
}

# ---------- impresora ----------
function ImpHojas {
  $malas = 'PDF|XPS|OneNote|Fax|SICAR|tick|POS|TM-|GTP'
  $ps = @(Get-CimInstance Win32_Printer -ErrorAction SilentlyContinue)
  $fi = Join-Path $Base 'impresora.txt'
  if (Test-Path $fi) { $x = ([IO.File]::ReadAllText($fi)).Trim(); if ($x -and (@($ps | ForEach-Object { $_.Name }) -contains $x)) { return $x } }
  $d = [string](($ps | Where-Object { $_.Default } | Select-Object -First 1).Name)
  if ($d -and $d -notmatch $malas) { return $d }
  return [string](($ps | Where-Object { $_.Name -match 'Brother|LaserJet|EPSON|EcoTank|DCP-|MFC-|HP|Canon' -and $_.Name -notmatch $malas } | Select-Object -First 1).Name)
}
function ImprimePdf($ruta, $que) {
  $imp = ImpHojas; if (-not $imp) { Log "${que}: no hay impresora de hojas"; return $false }
  $sum = Join-Path $Base 'SumatraPDF.exe'; if (-not (Test-Path $sum)) { Log "${que}: falta SumatraPDF"; return $false }
  Start-Process -FilePath $sum -ArgumentList @('-print-to', ('"' + $imp + '"'), '-silent', ('"' + $ruta + '"')) -WindowStyle Hidden | Out-Null
  Log "${que}: a la impresora $imp"; return $true
}
function ImprimePrueba($titulo, $lineas) {
  $imp = ImpHojas; if (-not $imp) { Log "prueba ($titulo): esta compu no tiene impresora de hojas"; return $false }
  $doc = New-Object Drawing.Printing.PrintDocument
  $doc.PrinterSettings.PrinterName = $imp; $doc.DocumentName = "Novamotos PRUEBA - $titulo"
  $doc.PrintController = New-Object Drawing.Printing.StandardPrintController
  $doc.add_PrintPage({ param($s, $e)
      $g = $e.Graphics; $n = [Drawing.Brushes]::Black
      $f1 = New-Object Drawing.Font 'Segoe UI', 30, ([Drawing.FontStyle]::Bold); $f2 = New-Object Drawing.Font 'Segoe UI', 15
      $g.DrawString('PRUEBA', $f1, $n, 80, 80); $g.DrawString($titulo, $f1, $n, 80, 140); $y = 220
      foreach ($l in $lineas) { $g.DrawString($l, $f2, $n, 84, $y); $y += 34 }
      $g.DrawString('Hoja de prueba. No es un documento de venta.', $f2, $n, 84, $y + 30); $e.HasMorePages = $false
    }.GetNewClosure())
  $doc.Print(); $doc.Dispose(); Log "prueba ($titulo): a la impresora $imp"; return $true
}

# ---------- servidor del CRM (en segundo plano, para que los cuadros nunca se traben) ----------
$script:Fondo = New-Object Collections.ArrayList
function Fondo([scriptblock]$que, $arg, [scriptblock]$al) {
  $ps = [PowerShell]::Create(); [void]$ps.AddScript($que).AddArgument($arg)
  [void]$script:Fondo.Add(@{ ps = $ps; h = $ps.BeginInvoke(); al = $al })
}
function RevisaFondo {
  foreach ($x in @($script:Fondo)) {
    if (-not $x.h.IsCompleted) { continue }
    $script:Fondo.Remove($x); $r = $null; $err = ''
    try { $r = $x.ps.EndInvoke($x.h) | Select-Object -Last 1 } catch { $err = $_.Exception.Message }
    $x.ps.Dispose()
    try { & $x.al $r $err } catch { Log ('fondo: ' + $_.Exception.Message) }
  }
}
$Pide = {
  param($a)
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $a.req } | ConvertTo-Json -Compress -Depth 5))
  $q = [Net.WebRequest]::Create($a.url); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 120000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close()
  $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = 120000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close()
  Add-Type -AssemblyName System.Web.Extensions; $js = New-Object Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue
  return , $js.DeserializeObject($t)
}
$Url = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'
if ($Cfg.url) { $Url = [string]$Cfg.url }
function Crm($req, [scriptblock]$al) { $req.impr = [string]$Cfg.tok; Fondo $Pide @{ url = $Url; req = $req } $al }

# ---------- trabajo de cada venta (no bloquea ni pone pantallas de espera) ----------
function Trabaja($v) {
  # 1) factura en hoja verde: en cuanto pican Listo y ya existe el PDF
  if ($v.verde -eq 'pedida') {
    if ($v.prueba) { $v.verde = 'si'; Guarda $v; [void](ImprimePrueba 'Factura en hoja verde' @("Folio $($v.fol)", $v.articulo)) }
    elseif ($v.pdf -and (Test-Path $v.pdf)) { $v.verde = 'si'; Guarda $v; if (-not (ImprimePdf $v.pdf "factura verde $($v.fol)")) { $v.verde = 'fallo'; Guarda $v } }
  }
  if ($v.verde -eq 'pedida' -and ((Get-Date) - [datetime]$v.creada).TotalHours -gt 2) { $v.verde = 'fallo'; Guarda $v; Log "venta $($v.fol): nunca llego el PDF de la factura" }
  # si se apago la compu a media espera, los 30 s vuelven a contar
  if ($v.paquete -eq 'no' -and -not $v._limite -and -not $v._edita -and @('quien', 'donde', 'espera', 'reporte', 'fin') -contains $v.paso) { $v._limite = (Get-Date).AddSeconds($Seg) }
  if ($v.paquete -eq 'fallo' -and (Get-Date) -ge $v._re) { MandaDatos $v }   # sin internet: se vuelve a intentar solo
  # 2) el paquete sale hasta que se acaban los 30 segundos, aunque ya hayan picado «Si, datos correctos»
  if ($v.paquete -eq 'no' -and $v._limite -and -not $v._edita -and (Get-Date) -ge $v._limite -and $v.precio -gt 0 -and $v.enganche -gt 0) {
    $v.paquete = 'si'; $v._limite = $null
    if ($v.paso -eq 'datos') { $v.paso = 'quien' }
    Guarda $v; Log "venta $($v.fol): datos confirmados, precio $($v.precio), enganche $($v.enganche)"
    if ($v.prueba) { [void](ImprimePrueba 'Paquete de venta' @("Precio de venta real: $(Pesos $v.precio)", "Enganche real: $(Pesos $v.enganche)")) }
    else { MandaDatos $v }
    if ($script:Activa -eq $v) { Pinta }
  }
  # 3) reporte
  if ($v.paso -eq 'espera' -and (Get-Date) -ge $v._sig) {
    if ($v.prueba) { $v.archivo = ReportePrueba $v; $v.reporte = 'si'; $v.paso = 'reporte'; Guarda $v }
    else { $v._sig = (Get-Date).AddSeconds(30); PideReporte $v }
  }
}
function MandaDatos($v) {
  $v.paquete = 'mandando'; $v._re = (Get-Date).AddSeconds(30); Guarda $v
  $vv = $v; Crm @{ op = 'vta_datos'; folio = $v.fol; precio = $v.precio; enganche = $v.enganche } { param($r, $e)
    if ($r -and $r.ok) { $vv.paquete = 'si'; Guarda $vv; Log "venta $($vv.fol): el CRM ya arma el paquete" } else { $vv.paquete = 'fallo'; Guarda $vv; Log "venta $($vv.fol): el CRM no recibio los datos: $e $($r.err)" } }.GetNewClosure()
}
function MandaQuien($v) {
  $vv = $v; Crm @{ op = 'vta_quien'; folio = $v.fol; serie = $v.serie; vendedor = $v.vend; origen = $v.orig } { param($r, $e) if (-not ($r -and $r.ok)) { Log "venta $($vv.fol): vendedor/origen no se guardo: $e $($r.err)" } }.GetNewClosure()
  $sp = Join-Path $Base 'sicar-subir.ps1'
  if (Test-Path $sp) { Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $sp + '"'), '-Corte') -WindowStyle Hidden }
}
function PideReporte($v) {
  # «Ya lo tiene Sergio» solo sale cuando el CRM confirma que su panel ya trae esta venta
  $vv = $v; Crm @{ op = 'vta_rep'; folio = $v.fol; desde = $v.quienAt } { param($r, $e)
    if ($r -and $r.ok -and $r.listo -and $r.b64 -and $vv.paso -eq 'espera') {
      $f = LibreEn (Descargas) ([string]$r.nombre); [IO.File]::WriteAllBytes($f, [Convert]::FromBase64String([string]$r.b64))
      $vv.archivo = $f; $vv.reporte = 'si'; $vv.paso = 'reporte'; Guarda $vv
    } }.GetNewClosure()
}

# ---------- reporte de prueba (Excel) ----------
function Descargas { $d = Join-Path $env:USERPROFILE 'Downloads'; if (Test-Path $d) { return $d }; return [Environment]::GetFolderPath('MyDocuments') }
function LibreEn($dir, $nom) {
  $f = Join-Path $dir $nom; if (-not (Test-Path $f)) { return $f }
  try { $h = [IO.File]::Open($f, 'Open', 'ReadWrite', 'None'); $h.Close(); return $f } catch { return (Join-Path $dir ([IO.Path]::GetFileNameWithoutExtension($nom) + ' ' + (Get-Date).ToString('HHmmss') + '.xlsx')) }
}
function ReportePrueba($v) {
  $e = { param($t) [Security.SecurityElement]::Escape([string]$t) }
  $cel = { param($c, $f, $t, $s) if ($t -is [double]) { "<c r=`"$c$f`" s=`"$s`"><v>" + $t.ToString('R', $Inv) + '</v></c>' } else { "<c r=`"$c$f`" s=`"$s`" t=`"inlineStr`"><is><t>" + (& $e $t) + '</t></is></c>' } }
  $L = 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'
  $H = 'Responsable', 'Fecha', 'Folio', 'Articulo', 'Cliente', 'Con iva', 'Enganche', 'Origen'
  $D = @($v.vend.ToUpper(), (Get-Date).ToString('dd/MM/yyyy'), $v.fol, $v.articulo, $v.cliente, [double]$v.precio, [double]$v.enganche, $v.orig.ToUpper())
  $x = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cols><col min="1" max="8" width="19" customWidth="1"/></cols><sheetData>'
  $x += '<row r="1">' + (& $cel 'A' 1 'REPORTE DE PRUEBA - no es una venta real' 1) + '</row><row r="3">'
  for ($i = 0; $i -lt 8; $i++) { $x += (& $cel $L[$i] 3 $H[$i] 1) }; $x += '</row><row r="4">'
  for ($i = 0; $i -lt 8; $i++) { $x += (& $cel $L[$i] 4 $D[$i] 2) }; $x += '</row></sheetData></worksheet>'
  $r = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'; $k = 'http://schemas.openxmlformats.org/package/2006'
  $P = [ordered]@{
    '[Content_Types].xml' = "<?xml version=`"1.0`" encoding=`"UTF-8`" standalone=`"yes`"?><Types xmlns=`"$k/content-types`"><Default Extension=`"rels`" ContentType=`"application/vnd.openxmlformats-package.relationships+xml`"/><Default Extension=`"xml`" ContentType=`"application/xml`"/><Override PartName=`"/xl/workbook.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml`"/><Override PartName=`"/xl/worksheets/sheet1.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml`"/><Override PartName=`"/xl/styles.xml`" ContentType=`"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml`"/></Types>"
    '_rels/.rels' = "<?xml version=`"1.0`" encoding=`"UTF-8`" standalone=`"yes`"?><Relationships xmlns=`"$k/relationships`"><Relationship Id=`"rId1`" Type=`"$r/officeDocument`" Target=`"xl/workbook.xml`"/></Relationships>"
    'xl/workbook.xml' = "<?xml version=`"1.0`" encoding=`"UTF-8`" standalone=`"yes`"?><workbook xmlns=`"http://schemas.openxmlformats.org/spreadsheetml/2006/main`" xmlns:r=`"$r`"><bookViews><workbookView xWindow=`"0`" yWindow=`"0`" windowWidth=`"28800`" windowHeight=`"15600`"/></bookViews><sheets><sheet name=`"PRUEBA`" sheetId=`"1`" r:id=`"rId1`"/></sheets></workbook>"
    'xl/_rels/workbook.xml.rels' = "<?xml version=`"1.0`" encoding=`"UTF-8`" standalone=`"yes`"?><Relationships xmlns=`"$k/relationships`"><Relationship Id=`"rId1`" Type=`"$r/worksheet`" Target=`"worksheets/sheet1.xml`"/><Relationship Id=`"rId2`" Type=`"$r/styles`" Target=`"styles.xml`"/></Relationships>"
    'xl/styles.xml' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="1"><numFmt numFmtId="164" formatCode="&quot;$&quot;#,##0.00"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFFFF4C2"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="164" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyNumberFormat="1"/></cellXfs></styleSheet>'
    'xl/worksheets/sheet1.xml' = $x
  }
  $f = LibreEn (Descargas) ('REPVENTAS PRUEBA ' + (Get-Date).ToString('dd MMM yyyy', $CulMx).Replace('.', '').ToUpper() + '.xlsx')
  $fs = [IO.File]::Open($f, [IO.FileMode]::Create)
  try {
    $z = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
    foreach ($n in $P.Keys) { $en = $z.CreateEntry($n).Open(); $by = $Utf8.GetBytes($P[$n]); $en.Write($by, 0, $by.Length); $en.Close() }
    $z.Dispose()
  } finally { $fs.Close() }
  Log "reporte de prueba: $f"; return $f
}

# ---------- abrir el reporte en pantalla completa ----------
$Grande = {
  param($a)
  Add-Type -TypeDefinition @'
using System; using System.Text; using System.Runtime.InteropServices;
public static class NmV {
  delegate bool P(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(P p, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int c);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  public static IntPtr Busca(string t) { IntPtr r = IntPtr.Zero; EnumWindows((h, l) => { if (!IsWindowVisible(h)) return true; var s = new StringBuilder(400); GetWindowText(h, s, 400); if (s.ToString().IndexOf(t, StringComparison.OrdinalIgnoreCase) < 0) return true; r = h; return false; }, IntPtr.Zero); return r; }
  public static void Crece(IntPtr h) { ShowWindowAsync(h, 3); SetForegroundWindow(h); }
}
'@
  $t = [IO.Path]::GetFileNameWithoutExtension($a); $fin = (Get-Date).AddSeconds(60); $bien = 0
  while ((Get-Date) -lt $fin) {
    Start-Sleep -Milliseconds 300
    $h = [NmV]::Busca($t); if ($h -eq [IntPtr]::Zero) { continue }
    if ([NmV]::IsZoomed($h)) { $bien++ } else { $bien = 0; [NmV]::Crece($h) }
    if ($bien -lt 5) { continue }   # Excel a veces se vuelve a achicar al terminar de abrir
    # Excel viejo: el libro es otro cuadro dentro de Excel
    try { $x = [Runtime.InteropServices.Marshal]::GetActiveObject('Excel.Application'); foreach ($w in @($x.Windows)) { if (([string]$w.Caption).StartsWith($t) -and $w.WindowState -ne -4137) { $w.WindowState = -4137 } } } catch {}
    return 'si'
  }
  return 'no'
}
function AbreGrande($f) {
  try { Start-Process -FilePath $f -WindowStyle Maximized } catch { Log "no abrio el reporte: $($_.Exception.Message)"; return }
  Fondo $Grande $f { param($r, $e) Log "reporte en pantalla completa: $r $e" }
}

# ---------- de donde salen las ventas ----------
$script:HuellaV = ''
$Vistas = Join-Path $Aqui 'vistas.txt'
function BuscaVentas {
  $p = Join-Path $Aqui 'probar.txt'
  if (Test-Path $p) {
    Remove-Item $p -Force
    [void](NuevaVenta @{ fol = 'PRUEBA-' + (Get-Date).ToString('HHmmss'); articulo = 'MOTO 125 DE PRUEBA'; cliente = 'CLIENTE DE PRUEBA'; precio = 32900.0; enganche = 3000.0; prueba = $true })
  }
  # ventas reales: sicar-subir.ps1 deja aqui lo ultimo que leyo de SICAR; solo en las agencias prendidas en datos.json
  if ($Cfg.prueba -or -not ($Datos -and (@($Datos.activas) -contains $Suc))) { return }
  $f = Join-Path $Base 'sicar-trabajo\ventas-locales.json'; if (-not (Test-Path $f)) { return }
  $i = Get-Item $f; $h = "$($i.LastWriteTimeUtc.Ticks)|$($i.Length)"; if ($h -eq $script:HuellaV) { return }
  $j = LeeJson $f; if (-not $j) { return }
  $script:HuellaV = $h
  $primera = -not (Test-Path $Vistas); $ya = @{}; if (-not $primera) { foreach ($l in [IO.File]::ReadAllLines($Vistas)) { $ya[$l.Trim()] = 1 } }
  foreach ($x in @($j.ventas)) {
    if (-not $x.es_moto -or -not $x.factura -or -not $x.factura.serie_folio) { continue }
    $fo = [string]$x.factura.serie_folio; if ($ya.ContainsKey($fo)) { continue }
    [IO.File]::AppendAllText($Vistas, "$fo`r`n", $Utf8); $ya[$fo] = 1
    $t = [datetime]::MinValue; [void][datetime]::TryParse(([string]$x.factura.fecha).Replace('T', ' '), $Inv, [Globalization.DateTimeStyles]::None, [ref]$t)
    if ($primera -or ((Get-Date) - $t).TotalMinutes -gt 30) { continue }   # solo lo recien facturado
    $tot = Num $x.factura.total; $eng = Num $x.sugerido.enganche; if (-not $eng -and -not (Num $x.sugerido.financiera)) { $eng = $tot }
    [void](NuevaVenta @{ fol = $fo; serie = [string]$x.serie_vin; articulo = [string]@($x.articulos)[0].descripcion; cliente = [string]$x.cliente.nombre; ticket = [int]$x.ticket; precio = $tot; enganche = $eng
        pdf = (Join-Path $Base "sicar-trabajo\pdf\$fo factura.pdf") })
  }
  if ($primera -and -not (Test-Path $Vistas)) { [IO.File]::WriteAllText($Vistas, '', $Utf8) }
}

# ---------- cuadro (mismos colores y medidas que Tramitar en el CRM) ----------
$NS = 'xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"'
function Xaml($t) { return [Windows.Markup.XamlReader]::Parse($t) }
$Marco = @"
<Window $NS Title="Novamotos" SizeToContent="WidthAndHeight" WindowStyle="None" AllowsTransparency="True" Background="Transparent" Topmost="True" ResizeMode="NoResize" WindowStartupLocation="CenterScreen" FontFamily="Inter, Segoe UI" UseLayoutRounding="True" TextOptions.TextFormattingMode="Ideal">
 <Window.Resources>
  <Style x:Key="Azul" TargetType="Button"><Setter Property="Foreground" Value="#FFFFFF"/><Setter Property="FontSize" Value="17"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="MinHeight" Value="54"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="#1B9DDA" CornerRadius="12" Padding="22,0"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#178BC2"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#0F6D9C"/><Setter TargetName="b" Property="BorderThickness" Value="2"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.5"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Opcion" TargetType="Button"><Setter Property="Foreground" Value="#1F2A33"/><Setter Property="FontSize" Value="16"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="Height" Value="52"/><Setter Property="Margin" Value="4.5"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="#FFFFFF" BorderBrush="#E0E5E3" BorderThickness="1.5" CornerRadius="12"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#1B9DDA"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#1B9DDA"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Atras" TargetType="Button"><Setter Property="Cursor" Value="Hand"/><Setter Property="Width" Value="34"/><Setter Property="Height" Value="34"/><Setter Property="ToolTip" Value="Regresar"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border Background="Transparent"><Path Data="M12,5 L5,12 L12,19" Stroke="#1F2A33" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Caja" TargetType="TextBox"><Setter Property="Height" Value="46"/><Setter Property="FontSize" Value="18"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="#1F2A33"/><Setter Property="VerticalContentAlignment" Value="Center"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox"><Border x:Name="b" Background="#EFF3F4" BorderBrush="#E0E5E3" BorderThickness="1.5" CornerRadius="12" Padding="10,0"><ScrollViewer x:Name="PART_ContentHost" RenderOptions.ClearTypeHint="Enabled" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#1B9DDA"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
 </Window.Resources>
 <Grid x:Name="Todo" Width="520">
 <Border Margin="41" Background="#F2F4F3" CornerRadius="18"><Border.Effect><DropShadowEffect BlurRadius="38" ShadowDepth="10" Direction="270" Opacity="0.35" Color="#0F1C26"/></Border.Effect></Border>
 <Border Margin="40" Background="#F2F4F3" CornerRadius="18" BorderBrush="#D5DBDE" BorderThickness="1" RenderOptions.ClearTypeHint="Enabled">
  <StackPanel Margin="24,14,24,24">
   <Grid x:Name="Cabeza" Background="Transparent" Height="34" Margin="0,0,0,8" Cursor="SizeAll">
    <StackPanel Orientation="Horizontal" VerticalAlignment="Center"><Button x:Name="Atras" AutomationProperties.Name="Regresar" Style="{StaticResource Atras}" Margin="-10,0,2,0"/><Border Width="20" Height="20" CornerRadius="5"><Border.Background><ImageBrush x:Name="Icono" RenderOptions.BitmapScalingMode="HighQuality"/></Border.Background></Border><TextBlock x:Name="Marca" Text="Novamotos" Margin="8,0,0,0" FontSize="13" FontWeight="SemiBold" Foreground="#65737E" VerticalAlignment="Center"/></StackPanel>
   </Grid>
   <ContentControl x:Name="Cuerpo" Focusable="False"/>
  </StackPanel>
 </Border>
 </Grid>
</Window>
"@
$Impresora = '<Canvas Width="210" Height="112" HorizontalAlignment="Center" Margin="0,0,0,14"><Rectangle Canvas.Left="60" Canvas.Top="0" Width="90" Height="60" RadiusX="3" RadiusY="3" Fill="#8FD3AD" Stroke="#1F2A33" StrokeThickness="2.5"/><Rectangle Canvas.Left="18" Canvas.Top="42" Width="174" Height="64" RadiusX="11" RadiusY="11" Fill="#1F2A33"/><Rectangle Canvas.Left="42" Canvas.Top="86" Width="126" Height="6" RadiusX="3" RadiusY="3" Fill="#65737E"/><Ellipse Canvas.Left="168" Canvas.Top="58" Width="10" Height="10" Fill="#1B9DDA"/></Canvas>'
$Vistas_ = @{
  verde   = "<StackPanel $NS>$Impresora<Border Background=`"#1A37825F`" BorderBrush=`"#37825F`" BorderThickness=`"2`" CornerRadius=`"14`" Padding=`"12`"><StackPanel Orientation=`"Horizontal`"><Border Width=`"28`" Height=`"28`" CornerRadius=`"14`" Background=`"#37825F`"><TextBlock Text=`"1`" Foreground=`"#FFFFFF`" FontWeight=`"ExtraBold`" FontSize=`"14`" HorizontalAlignment=`"Center`" VerticalAlignment=`"Center`"/></Border><TextBlock Text=`"Pon 1 hoja VERDE`" Margin=`"12,0,0,0`" FontSize=`"16`" FontWeight=`"ExtraBold`" Foreground=`"#1F2A33`" VerticalAlignment=`"Center`"/></StackPanel></Border><Button x:Name=`"Si`" Content=`"Listo`" IsDefault=`"True`" MinWidth=`"180`" HorizontalAlignment=`"Center`" Margin=`"0,16,0,0`"/></StackPanel>"
  datos   = "<StackPanel $NS><Grid><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"10`"/><ColumnDefinition/></Grid.ColumnDefinitions><StackPanel><TextBlock Text=`"Precio de venta real`" FontSize=`"13`" Foreground=`"#65737E`" Margin=`"0,0,0,4`"/><TextBox x:Name=`"Precio`"/></StackPanel><StackPanel Grid.Column=`"2`"><TextBlock Text=`"Enganche real`" FontSize=`"13`" Foreground=`"#65737E`" Margin=`"0,0,0,4`"/><TextBox x:Name=`"Enganche`"/></StackPanel></Grid><Grid Margin=`"0,18,0,0`"><Grid.ColumnDefinitions><ColumnDefinition Width=`"Auto`"/><ColumnDefinition/></Grid.ColumnDefinitions><Grid x:Name=`"Reloj`" Width=`"58`" Height=`"58`" Margin=`"0,0,12,0`"><Ellipse Stroke=`"#DBE2E5`" StrokeThickness=`"7`"/><Ellipse x:Name=`"Aro`" Stroke=`"#1B9DDA`" StrokeThickness=`"7`" RenderTransformOrigin=`"0.5,0.5`"><Ellipse.RenderTransform><RotateTransform Angle=`"-90`"/></Ellipse.RenderTransform></Ellipse><TextBlock x:Name=`"Segundos`" FontSize=`"18`" FontWeight=`"ExtraBold`" Foreground=`"#1F2A33`" HorizontalAlignment=`"Center`" VerticalAlignment=`"Center`"/></Grid><Button x:Name=`"Si`" Grid.Column=`"1`" Content=`"Sí, datos correctos`" IsDefault=`"True`"/></Grid></StackPanel>"
  lista   = "<StackPanel $NS><TextBlock x:Name=`"Titulo`" FontSize=`"22`" FontWeight=`"Bold`" Foreground=`"#1F2A33`" Margin=`"0,0,0,10`"/><UniformGrid x:Name=`"Opciones`" Columns=`"2`" Margin=`"-4.5,0`"/><Grid x:Name=`"Solo`" Margin=`"-4.5,0`"/><Grid x:Name=`"Otro`" Visibility=`"Collapsed`" Margin=`"0,10,0,0`"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"Auto`"/></Grid.ColumnDefinitions><TextBox x:Name=`"Texto`" Height=`"54`" MaxLength=`"30`"/><Button x:Name=`"Si`" Grid.Column=`"1`" Content=`"Listo`" IsDefault=`"True`" IsEnabled=`"False`" Margin=`"10,0,0,0`"/></Grid></StackPanel>"
  reporte = "<StackPanel $NS><TextBlock Text=`"Reporte de ventas`" FontSize=`"22`" FontWeight=`"Bold`" Foreground=`"#1F2A33`" Margin=`"0,0,0,12`"/><Border Background=`"#1A37825F`" BorderBrush=`"#37825F`" BorderThickness=`"1.5`" CornerRadius=`"12`" Height=`"56`" Padding=`"14,0`"><Grid><TextBlock Text=`"Ya lo tiene Sergio`" FontSize=`"16`" FontWeight=`"SemiBold`" Foreground=`"#1F2A33`" VerticalAlignment=`"Center`"/><Border HorizontalAlignment=`"Right`" Width=`"22`" Height=`"22`" CornerRadius=`"11`" Background=`"#37825F`"><Path Data=`"M6,11 L9.5,14.5 L16,7.5`" Stroke=`"#FFFFFF`" StrokeThickness=`"2`"/></Border></Grid></Border><Button x:Name=`"Si`" Content=`"OK`" IsDefault=`"True`" MinWidth=`"180`" HorizontalAlignment=`"Center`" Margin=`"0,14,0,0`"/></StackPanel>"
}
$script:W = $null; $script:Activa = $null; $script:PasoV = ''; $script:C = @{}
function Ventana {
  $w = Xaml $Marco; $script:W = $w
  # en monitores normales (100%) va mas grande: mas puntos por letra, se ve mas nitido
  $esc = [math]::Max(1.0, [math]::Min(1.35, [Windows.SystemParameters]::WorkArea.Height / 720)); $w.FindName('Todo').LayoutTransform = New-Object Windows.Media.ScaleTransform $esc, $esc
  $ic = Join-Path $Aqui 'icono.png'
  if (Test-Path $ic) { $b = New-Object Windows.Media.Imaging.BitmapImage; $b.BeginInit(); $b.CacheOption = 'OnLoad'; $b.UriSource = New-Object Uri $ic; $b.DecodePixelWidth = 64; $b.EndInit(); $w.FindName('Icono').ImageSource = $b; $w.Icon = $b }
  $w.FindName('Cabeza').add_MouseLeftButtonDown({ try { $script:W.DragMove() } catch {} })
  $w.FindName('Atras').add_Click({ Regresa })
  $w.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true } })   # no se cierra a media venta
}
function N($n) { return $script:C.raiz.FindName($n) }
function Pinta {
  $v = $script:Activa; $script:PasoV = $v.paso
  $nom = $(if ($v.paso -eq 'quien' -or $v.paso -eq 'donde') { 'lista' } else { $v.paso })
  $x = Xaml $Vistas_[$nom]; $script:C = @{ raiz = $x }
  $script:W.FindName('Cuerpo').Content = $x
  $script:W.FindName('Marca').Text = $(if ($v.prueba) { 'Novamotos · PRUEBA' } else { 'Novamotos' })
  # se puede regresar a corregir los datos solo mientras no se haya impreso
  $ver = ($v.paso -eq 'donde') -or ($v.paso -eq 'quien' -and $v.paquete -eq 'no')
  $script:W.FindName('Atras').Visibility = $(if ($ver) { 'Visible' } else { 'Collapsed' })
  $si = N 'Si'; if ($si) { $si.Style = $script:W.FindResource('Azul') }
  switch ($v.paso) {
    'verde' { $si.add_Click({ $v = $script:Activa; $v.verde = 'pedida'; Pasa 'datos' }) }
    'datos' {
      foreach ($k in 'Precio', 'Enganche') {
        $t = N $k; $t.Style = $script:W.FindResource('Caja'); $t.Tag = $k.ToLower(); $n = [double]$v[$t.Tag]; $t.Text = $(if ($n -gt 0) { Pesos $n } else { '' })
        $t.add_GotKeyboardFocus({ param($s, $e) $v = $script:Activa; $v._edita = $true; $n = [double]$v[$s.Tag]; $s.Text = $(if ($n -gt 0) { $n.ToString('0.##', $Inv) } else { '' }); $s.SelectAll(); Reloj })
        $t.add_PreviewMouseLeftButtonDown({ param($s, $e) if (-not $s.IsKeyboardFocused) { $e.Handled = $true; [void]$s.Focus() } })
        $t.add_TextChanged({ param($s, $e) if ($s.IsKeyboardFocused) { $script:Activa[$s.Tag] = Num $s.Text; Reloj } })
        $t.add_LostKeyboardFocus({ param($s, $e) $v = $script:Activa; $n = [double]$v[$s.Tag]; $s.Text = $(if ($n -gt 0) { Pesos $n } else { '' }); Guarda $v; $v._edita = $false; $v._limite = $(if ($v.precio -gt 0 -and $v.enganche -gt 0) { (Get-Date).AddSeconds($Seg) } else { $null }); Reloj })
      }
      if (-not $v._limite -and $v.precio -gt 0 -and $v.enganche -gt 0) { $v._limite = (Get-Date).AddSeconds($Seg) }
      $si.add_Click({ $v = $script:Activa
          if ($v._edita) { $v._edita = $false; $v._limite = (Get-Date).AddSeconds($Seg) }   # acaban de corregir: los 30 s cuentan desde aqui
          Pasa 'quien' })
      Reloj
    }
    { $_ -eq 'quien' -or $_ -eq 'donde' } {
      $q = ($v.paso -eq 'quien')
      (N 'Titulo').Text = $(if ($q) { '¿De quién es la venta?' } else { '¿De dónde llegó?' })
      $L = @(ListaDe $(if ($q) { 'vendedores' } else { 'origenes' })) + 'Otro'
      $g = N 'Opciones'
      foreach ($o in $L) {
        $b = New-Object Windows.Controls.Button; $b.Content = $o; $b.Style = $script:W.FindResource('Opcion'); if ($o -eq 'Otro' -and $L.Count % 2) { [void](N 'Solo').Children.Add($b) } else { [void]$g.Children.Add($b) }   # si queda solo, ocupa todo el renglon
        if ($o -eq 'Otro') { $b.add_Click({ (N 'Otro').Visibility = 'Visible'; [void](N 'Texto').Focus() }) } else { $b.add_Click({ param($s, $e) Elige ([string]$s.Content) }) }
      }
      (N 'Texto').Style = $script:W.FindResource('Caja')
      (N 'Texto').add_TextChanged({ param($s, $e) (N 'Si').IsEnabled = [bool]$s.Text.Trim() })
      $si.add_Click({ Elige ((N 'Texto').Text.Trim()) })
    }
    'reporte' { $si.add_Click({ $v = $script:Activa; $v.paso = 'fin'; Guarda $v; Log "venta $($v.fol): terminada"; if ($v.archivo -and (Test-Path $v.archivo) -and -not $script:NoAbrir) { AbreGrande $v.archivo }; Turno }) }
  }
}
function Reloj {
  $v = $script:Activa; if (-not $v -or $v.paso -ne 'datos') { return }
  $ok = ($v.precio -gt 0 -and $v.enganche -gt 0); $r = [double]$Seg
  if ($v._limite -and -not $v._edita) { $r = [math]::Max(0.0, ($v._limite - (Get-Date)).TotalSeconds) }
  (N 'Segundos').Text = [string][int][math]::Ceiling($r)
  $largo = [math]::PI * 51 / 7; $d = New-Object Windows.Media.DoubleCollection; $d.Add($largo * $r / $Seg); $d.Add(200); (N 'Aro').StrokeDashArray = $d
  (N 'Reloj').Opacity = $(if ($v._edita -or -not $ok) { 0.35 } else { 1 })
  (N 'Si').IsEnabled = $ok
}
function Pasa($p) { $v = $script:Activa; $v.paso = $p; Guarda $v; Turno }
function Elige($t) {
  if (-not $t) { return }
  $v = $script:Activa
  if ($v.paso -eq 'quien') { $v.vend = $t; Pasa 'donde'; return }
  $v.orig = $t; $v.quienAt = (Get-Date).ToString('s'); $v._sig = (Get-Date).AddSeconds(1); Log "venta $($v.fol): de $($v.vend), llego por $($v.orig)"
  if (-not $v.prueba) { MandaQuien $v }
  Pasa 'espera'
}
function Regresa { $v = $script:Activa; if ($v.paso -eq 'donde') { Pasa 'quien' } elseif ($v.paso -eq 'quien' -and $v.paquete -eq 'no') { Pasa 'datos' } }
# una venta a la vez: la mas vieja que tenga algo que preguntar
function Turno {
  $a = $null; foreach ($v in $script:Ventas) { if (@('verde', 'datos', 'quien', 'donde', 'reporte') -contains $v.paso) { $a = $v; break } }
  foreach ($v in @($script:Ventas)) { if ($v.paso -eq 'fin' -and $v.paquete -eq 'si' -and $v.verde -ne 'pedida') { $script:Ventas.Remove($v) } }
  if (-not $a) { $script:Activa = $null; $script:PasoV = ''; if ($script:W.IsVisible) { $script:W.Hide() }; return }
  if ($script:Activa -ne $a -or $script:PasoV -ne $a.paso) { $script:Activa = $a; Pinta }
  if (-not $script:W.IsVisible) { $script:W.Show(); [void]$script:W.Activate(); Log "cuadro abierto ($($a.paso))" }
}
function Vuelta {
  try {
    BuscaVentas; RevisaFondo
    foreach ($v in @($script:Ventas)) { Trabaja $v }
    Turno; Reloj
    # el agente no actualiza mientras hay una venta en curso
    $oc = Join-Path $Aqui 'ocupado.txt'
    if ($script:Ventas.Count) { [IO.File]::WriteAllText($oc, (Get-Date).ToString('s')) } elseif (Test-Path $oc) { Remove-Item $oc -Force }
  } catch { Log ("ERROR: $($_.Exception.Message) (linea $($_.InvocationInfo.ScriptLineNumber))") }
}

if (-not $SoloFunciones) {
  $mx = New-Object Threading.Mutex($false, ('Local\Ventanas-' + (Split-Path -Leaf $Base)))
  try { if (-not $mx.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }
  Log "arranca (sucursal $Suc$(if ($Cfg.prueba) { ', prueba' }))"
  $app = New-Object Windows.Application; $app.ShutdownMode = 'OnExplicitShutdown'
  try { Ventana } catch { Log "NO PUDO ABRIR LA VENTANA: $($_.Exception.Message)"; exit 4 }
  Retoma; Log 'listo para ventas'
  $tm = New-Object Windows.Threading.DispatcherTimer; $tm.Interval = [TimeSpan]::FromMilliseconds(500)
  $tm.add_Tick({ Vuelta }); $tm.Start()
  [void]$app.Run()
}
