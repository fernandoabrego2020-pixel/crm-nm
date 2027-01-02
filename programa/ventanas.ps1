# ventanas.ps1 - Novamotos: cuadros de «Tramitar venta» en la compu de la agencia
# Se factura -> hoja verde -> precio y enganche (30 s) -> de quien es -> de donde llego -> se abre el reporte de ventas.
# Lo prende y lo cuida agente.ps1. Se actualiza solo desde la pagina del CRM (carpeta programa).
# Una venta de prueba se abre dejando el archivo probar.txt en esta carpeta (acceso directo «Probar venta»).
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Net.ServicePointManager]::DefaultConnectionLimit = 24   # una respuesta con error deja la conexion tomada un rato; con el limite normal (2) lo demas se quedaba esperando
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
    if (-not $Vend -and $script:VtN -lt 90 -and $t -match $VtRe) { $script:VtN++; [IO.File]::AppendAllText((Join-Path $Aqui ('detalle-' + (Get-Date).ToString('yyyy-MM-dd') + '.txt')), (Get-Date).ToString('HH:mm:ss') + "|vta|$t`r`n", $Utf8) }
  } catch {}
}
# (Fer 31-dic: «se traba despues de poner la hoja verde») los pasos de cada venta y las trabas tambien van a detalle-<fecha>.txt, que si sube solo: asi se ve a distancia. Sin datos del cliente
$VtRe = '^(venta |cuadro abierto \((verde|datos|quien|donde)|se trabo |cambio lento|vuelta lenta|clic de mas|guia )'; $script:VtN = 0
function VtaAntes {   # una sola vez: lo de hoy y ayer que se quedo en ventanas.log
  $m = Join-Path $Aqui 'vta-antes2.txt'; if ($Vend -or [IO.File]::Exists($m)) { return }; [IO.File]::WriteAllText($m, ''); $f = Join-Path $Aqui 'ventanas.log'; if (-not [IO.File]::Exists($f)) { return }
  $d = @((Get-Date).ToString('yyyy-MM-dd'), (Get-Date).AddDays(-1).ToString('yyyy-MM-dd')); $l = @([IO.File]::ReadAllLines($f, $Utf8) | Where-Object { $_.Length -gt 20 -and $d -contains $_.Substring(0, 10) -and $_.Substring(20) -match '^guia ' } | Select-Object -Last 40 | ForEach-Object { $_.Substring(11, 8) + '|vta|(' + $_.Substring(8, 2) + ') ' + $_.Substring(20) })
  if ($l.Count) { [IO.File]::AppendAllText((Join-Path $Aqui ('detalle-' + $d[0] + '.txt')), ($l -join "`r`n") + "`r`n", $Utf8) }
}
function LeeJson($f) { if (Test-Path $f) { try { return ([IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json) } catch {} }; return $null }
$Cfg = LeeJson (Join-Path $Base 'cfg.json'); if (-not $Cfg) { $Cfg = New-Object psobject }
$Datos = LeeJson (Join-Path $Aqui 'datos.json')
$Suc = [string]$Cfg.suc; if (-not $Suc) { $Suc = 'lerma' }
$Vend = ([string]$Cfg.rol -eq 'vendedor')   # compu de vendedor: solo el CRM y el cuadro Pendientes
$Seg = 30; if ($Datos -and $Datos.segundos) { $Seg = [int]$Datos.segundos }
function ListaDe($que) { if ($Datos -and $Datos.$que -and $Datos.$que.$Suc) { return @($Datos.$que.$Suc) }; return @() }

# ---------- dinero ----------
function Num($t) { $s = ([string]$t) -replace '[^\d.]', ''; $n = 0.0; if ($s -and [double]::TryParse($s, [Globalization.NumberStyles]::AllowDecimalPoint, $Inv, [ref]$n)) { return [math]::Round($n, 2) }; return 0.0 }
function Pesos($n) { $n = [double]$n; if ($n -eq [math]::Floor($n)) { return '$' + $n.ToString('N0', $CulMx) }; return '$' + $n.ToString('N2', $CulMx) }

# ---------- ventas: cada una se guarda en disco para seguir donde iba si se apaga la compu ----------
$script:Ventas = New-Object Collections.ArrayList
function Guarda($v) {
  if ($v.avA) { return }   # un aviso no es una venta
  $o = [ordered]@{}; foreach ($k in $v.Keys) { if ($k -notlike '_*') { $o[$k] = $v[$k] } }
  $f = Join-Path $DirV ($v.fol + '.json')
  [IO.File]::WriteAllText("$f.tmp", ($o | ConvertTo-Json -Depth 4), $Utf8)
  Move-Item "$f.tmp" $f -Force
}
function Tel10($x) { $t = ([string]$x -replace '\D', '') -replace '^(?:521|52|044|045|01)(?=\d{10}$)', ''; if ($t -match '^[2-9]\d{9}$' -and @($t.ToCharArray() | Select-Object -Unique).Count -gt 2) { return $t }; return '' }   # igual que tel10 del generador
function EngOk($v) { return ($v.precio -gt 0 -and ($v.enganche -gt 0 -or $v.cero) -and $v.enganche -le $v.precio) }   # (Fer 26-dic: «a veces hay ventas a credito con enganche 0») cero = escribieron 0 o SICAR lo trae todo en cheque
function Conf($v) { return "$($v.precio)|$($v.enganche)$(if ($v.tel) { "|$($v.tel)" })" }
function Limpia($v) { foreach ($c in 'tel', 'telm') { if (-not $v.Contains($c)) { $v[$c] = '' } }; $v._tel = [string]$v.tel; if (-not $v.Contains('cero')) { $v.cero = $false }; if (-not $v.Contains('conf')) { $v.conf = '' }; $v._limite = $null; $v._edita = $false; $v._sig = [datetime]::MinValue; $v._re = [datetime]::MinValue; $v._rq = [datetime]::MinValue; $v._pide = $false; $v._parte = 0; $v._b64 = ''; $v._nom = ''; if (-not $v.Contains('quien')) { $v.quien = 'no' } }
function NuevaVenta($d) {
  $v = [ordered]@{ fol = ''; serie = ''; articulo = ''; cliente = ''; ticket = 0; precio = 0.0; enganche = 0.0; prueba = $false; pdf = ''
    paso = 'verde'; vend = ''; orig = ''; verde = 'no'; paquete = 'no'; conf = ''; reporte = 'no'; archivo = ''; creada = (Get-Date).ToString('s'); quienAt = ''; quien = 'no' }
  foreach ($k in $d.Keys) { $v[$k] = $d[$k] }
  Limpia $v
  [void]$script:Ventas.Add($v); Guarda $v; Log ("venta $($v.fol): entra")
  return $v
}
function Retoma {
  foreach ($f in (Get-ChildItem $DirV -Filter '*.json' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)) {
    $j = LeeJson $f.FullName; if (-not $j) { continue }
    if (((Get-Date) - $f.LastWriteTime).TotalDays -gt 7) { Remove-Item $f.FullName -Force; continue }
    if (($j.paso -eq 'fin' -and $j.paquete -eq 'si' -and $j.verde -ne 'pedida') -or ((Get-Date) - $f.LastWriteTime).TotalHours -gt 12) { continue }
    $v = [ordered]@{}; foreach ($p in $j.PSObject.Properties) { $v[$p.Name] = $p.Value }
    Limpia $v; if ($v.quien -eq 'mandando') { $v.quien = 'fallo' }
    if ($v.paquete -eq 'mandando') { $v.paquete = 'fallo' }
    if ($v.paso -eq 'espera' -and $v.quien -eq 'no') { $v.quien = 'fallo' }
    if ($v.paso -eq 'reporte') { $v.paso = 'fin' }   # cuadro que ya no existe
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
$script:Carriles = [RunspaceFactory]::CreateRunspacePool(1, 4); $script:Carriles.Open()   # abiertos desde el arranque
function Fondo([scriptblock]$que, $arg, [scriptblock]$al) {
  $ps = [PowerShell]::Create(); $ps.RunspacePool = $script:Carriles; [void]$ps.AddScript($que).AddArgument($arg)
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
  try { $p = $q.GetResponse() } catch { $x = $_.Exception; while ($x -and -not ($x -is [Net.WebException])) { $x = $x.InnerException }; if ($x -and $x.Response) { $x.Response.Close() }; throw }   # si no se suelta, las que siguen se atoran
  $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = 120000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close()
  Add-Type -AssemblyName System.Web.Extensions; $js = New-Object Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue
  return , $js.DeserializeObject($t)
}
$Url = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'
if ($Cfg.url) { $Url = [string]$Cfg.url }
$PendTok = $(if ($Vend) { [string]$Cfg.tokp } else { [string]$Cfg.tok })
function Crm($req, [scriptblock]$al) { if ([string]$req.op -like 'pnd_*') { $req.impr = $PendTok } else { $req.impr = [string]$Cfg.tok }; Fondo $Pide @{ url = $Url; req = $req } $al }

# buscar la impresora y mandar la hoja tarda segundos: va en segundo plano para que el cuadro nunca se congele
$Imprime = @"
param(`$a)
`$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.Drawing
`$Base = `$a.base; `$script:notas = @()
function Log(`$t) { `$script:notas += `$t }
function ImpHojas {${function:ImpHojas}}
function ImprimePdf {${function:ImprimePdf}}
function ImprimePrueba {${function:ImprimePrueba}}
if (`$a.calienta) { [void](ImpHojas); return @{ ok = `$true; notas = @() } }
`$ok = `$false; try { if (`$a.pdf) { `$ok = ImprimePdf `$a.pdf `$a.que } else { `$ok = ImprimePrueba `$a.que `$a.lineas } } catch { Log "`$(`$a.que): `$(`$_.Exception.Message)" }
return @{ ok = [bool]`$ok; notas = `$script:notas }
"@
$Imprime = [scriptblock]::Create($Imprime)
function MandaImprimir($d, $v) {
  $d.base = $Base; $vv = $v
  Fondo $Imprime $d { param($r, $e) foreach ($n in @($r.notas)) { if ($n) { Log $n } }; if ($e) { Log "imprimir: $e" }; if ($d.pdf -and -not $r.ok) { $vv.verde = 'fallo'; Guarda $vv } }.GetNewClosure()
}

# ---------- trabajo de cada venta (no bloquea ni pone pantallas de espera) ----------
function Trabaja($v) {
  # 1) factura en hoja verde: en cuanto pican Listo y ya existe el PDF
  if ($v.verde -eq 'pedida') {
    if ($v.prueba) { $v.verde = 'si'; Guarda $v; MandaImprimir @{ que = 'Factura en hoja verde'; lineas = @("Folio $($v.fol)", $v.articulo) } $v }
    elseif ($v.pdf -and (Test-Path $v.pdf)) { $v.verde = 'si'; Guarda $v; MandaImprimir @{ que = "factura verde $($v.fol)"; pdf = $v.pdf } $v }
  }
  if ($v.verde -eq 'pedida' -and ((Get-Date) - [datetime]$v.creada).TotalHours -gt 2) { $v.verde = 'fallo'; Guarda $v; Log "venta $($v.fol): nunca llego el PDF de la factura" }
  # si se apago la compu a media espera, los 30 s vuelven a contar
  if ($v.paquete -eq 'no' -and -not $v._limite -and -not $v._edita -and @('donde', 'quien', 'espera', 'fin') -contains $v.paso) { $v._limite = (Get-Date).AddSeconds($Seg) }
  if ($v.paquete -eq 'fallo' -and (Get-Date) -ge $v._re) { MandaDatos $v }   # sin internet: se vuelve a intentar solo
  # si regresaron a revisar y no cambiaron nada, a los 30 s sigue adelante
  if ($v.paso -eq 'datos' -and $v.conf -and $v._limite -and -not $v._edita -and (Get-Date) -ge $v._limite -and (EngOk $v)) { Confirma $v; if ($v.paquete -ne 'no') { $v.paso = 'quien'; $script:LibreMs = 1000; if ($script:Activa -eq $v) { Pinta }; return } }
  # 2) se confirma al picar «Si, datos correctos» o solo a los 30 segundos
  if ($v.paquete -eq 'no' -and $v._limite -and -not $v._edita -and (Get-Date) -ge $v._limite -and (EngOk $v)) {
    $v.paquete = 'si'; $v._limite = $null; $v.conf = Conf $v
    if ($v.paso -eq 'datos') { $v.paso = 'quien'; $script:LibreMs = 1000 }   # avanzo solo: quien iba a picar «Si» no le atina a un nombre
    Guarda $v; Log "venta $($v.fol): datos confirmados, precio $($v.precio), enganche $($v.enganche)$(if ($v.telm) { if ($v.tel) { ', telefono completado' } else { ', sin telefono: sale raya' } })$(if ($v._pico) { ' (picaron Si)' } else { ' (solos, a los 30 s)' })"; $v._pico = $false
    if ($v.prueba) { MandaImprimir @{ que = 'Paquete de venta'; lineas = @("Precio de venta real: $(Pesos $v.precio)", "Enganche real: $(Pesos $v.enganche)") } $v }
    else { MandaDatos $v }
    if ($script:Activa -eq $v) { Pinta }
  }
  # si una respuesta se perdio en el camino, no se queda esperando para siempre
  if ($v.quien -eq 'mandando' -and (Get-Date) -ge $v._rq.AddSeconds(50)) { $v.quien = 'fallo'; Log "venta $($v.fol): vendedor/origen sin respuesta, va otra vez" }
  if ($v.paquete -eq 'mandando' -and -not $v.prueba -and (Get-Date) -ge $v._re.AddSeconds(60)) { $v.paquete = 'fallo'; Log "venta $($v.fol): datos sin respuesta, van otra vez" }
  if ($v.quien -eq 'fallo' -and (Get-Date) -ge $v._rq) { MandaQuien $v }
  # 3) reporte
  if ($v.paso -eq 'espera' -and (Get-Date) -ge $v._sig) {
    if ($v.prueba) { $v.archivo = ReportePrueba $v; Termina $v }
    elseif (-not $v._pide) {
      if ($v.quienAt -and ((Get-Date) - [datetime]$v.quienAt).TotalMinutes -gt 12) { Log "venta $($v.fol): el reporte no llego en 12 min"; $v.paso = 'aviso'; Guarda $v; return }
      $v._sig = (Get-Date).AddSeconds(60); PideReporte $v }
  }
}
function MandaDatos($v) {
  $v.paquete = 'mandando'; $v._re = (Get-Date).AddSeconds(30); Guarda $v
  $vv = $v; Crm @{ op = 'vta_datos'; folio = $v.fol; precio = $v.precio; enganche = $v.enganche; tel = [string]$v.tel; art = [string]$v.articulo } { param($r, $e)   # art: el CRM compara el precio confirmado con el que da Ana (Fer 31-dic)
    if ($vv.paquete -eq 'no') { return }   # corrigieron mientras se mandaba: ya van en camino los nuevos
    if ($r -and $r.ok) { $vv.paquete = 'si'; [IO.File]::WriteAllText((Join-Path $Aqui 'hojas-ya.txt'), ''); Log "venta $($vv.fol): el CRM recibio los datos$(if ($r.tarde) { ' (ya habia salido con otros: sale corregida)' })"
      if ($r.tarde) { [void](New-Item -ItemType Directory -Force $DirA); [IO.File]::WriteAllText((Join-Path $DirA 'corregida.json'), '{"t":"Salen hojas corregidas","x":"Tira las hojas blancas anteriores"}', $Utf8) } }
    elseif ($r -and $r.err -and $r.err -ne 'auth') { $vv.paquete = 'si'; Log "venta $($vv.fol): el CRM rechazo los datos: $($r.err)" }
    else { $vv.paquete = 'fallo'; Log "venta $($vv.fol): el CRM no recibio los datos, se reintenta: $e $($r.err)" }
    Guarda $vv }.GetNewClosure()
}
# el reporte de ventas necesita un corte de SICAR que ya traiga esta venta: se pide desde la hoja verde para que este listo al terminar las preguntas
$CorteF = Join-Path $Base 'sicar-trabajo\corte-pedido.txt'; $script:CorteAt = [datetime]::MinValue; $script:CorteFin = [datetime]::MinValue
function PideCorte { if (Test-Path (Split-Path $CorteF)) { [IO.File]::WriteAllText($CorteF, 'cuadros'); $script:CorteFin = (Get-Date).AddMinutes(10); $script:CorteAt = (Get-Date).AddSeconds(3) } }
function CorteVuelta {   # si sicar-subir esta ocupado con otra corrida, se vuelve a intentar hasta que lo tome
  $n = Get-Date; if ($n -gt $script:CorteFin -or $n -lt $script:CorteAt) { return }
  if (-not (Test-Path $CorteF)) { $script:CorteFin = [datetime]::MinValue; return }
  $script:CorteAt = $n.AddSeconds(12); $sp = Join-Path $Base 'sicar-subir.ps1'
  if (Test-Path $sp) { Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $sp + '"')) -WindowStyle Hidden -PassThru | ForEach-Object { try { $_.PriorityClass = 'BelowNormal' } catch {} } }   # arranca justo cuando escriben precio y enganche: que no los trabe
}
function MandaQuien($v) {
  $v.quien = 'mandando'; $v._rq = (Get-Date).AddSeconds(20); $vv = $v
  Crm @{ op = 'vta_quien'; folio = $v.fol; serie = $v.serie; ticket = $v.ticket; vendedor = $v.vend; origen = $v.orig } { param($r, $e)
    if ($r -and $r.ok) { $vv.quien = 'si' } elseif ($r -and $r.err -and $r.err -ne 'auth') { $vv.quien = 'si'; Log "venta $($vv.fol): el CRM rechazo vendedor/origen: $($r.err)" } else { $vv.quien = 'fallo'; Log "venta $($vv.fol): vendedor/origen no llego, se reintenta: $e $($r.err)" }
    Guarda $vv }.GetNewClosure()
}
function PideReporte($v) {
  # se abre solo cuando el CRM confirma que el reporte YA trae esta venta. Llega por partes si es grande
  $v._pide = $true; $vv = $v; Crm @{ op = 'vta_rep'; folio = $v.fol; i = $v._parte } { param($r, $e)
    $vv._pide = $false; $vv._sig = (Get-Date).AddSeconds(8)
    if (-not ($r -and $r.ok -and $r.listo -and $r.b64) -or $vv.paso -ne 'espera') { return }
    $n = [math]::Max(1, [int]$r.n); if ($vv._parte -eq 0) { $vv._b64 = ''; $vv._nom = [string]$r.nombre } elseif ($vv._nom -ne [string]$r.nombre) { $vv._parte = 0; return }
    $vv._b64 += [string]$r.b64; $vv._parte++; if ($vv._parte -lt $n) { $vv._sig = Get-Date; return }
    $f = LibreEn (Descargas) $vv._nom; [IO.File]::WriteAllBytes($f, [Convert]::FromBase64String($vv._b64)); $vv._b64 = ''
    $vv.archivo = $f; Termina $vv }.GetNewClosure()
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
  if (-not ('NmV' -as [type])) { Add-Type -TypeDefinition @'
using System; using System.Text; using System.Runtime.InteropServices;
public static class NmV {
  delegate bool P(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(P p, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int c);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern void SwitchToThisWindow(IntPtr h, bool alt);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  public static IntPtr Busca(string t) { IntPtr r = IntPtr.Zero; EnumWindows((h, l) => { if (!IsWindowVisible(h)) return true; var s = new StringBuilder(400); GetWindowText(h, s, 400); if (s.ToString().IndexOf(t, StringComparison.OrdinalIgnoreCase) < 0) return true; r = h; return false; }, IntPtr.Zero); return r; }
  public static void Crece(IntPtr h) { ShowWindowAsync(h, 3); if (GetForegroundWindow() != h && !SetForegroundWindow(h)) SwitchToThisWindow(h, true); }
}
'@ }
  $frente = $false; if (-not $a) { return 'listo' }
  $t = [IO.Path]::GetFileNameWithoutExtension($a); $fin = (Get-Date).AddSeconds(60); $bien = 0
  while ((Get-Date) -lt $fin) {
    Start-Sleep -Milliseconds 300
    $h = [NmV]::Busca($t); if ($h -eq [IntPtr]::Zero) { continue }
    if ([NmV]::IsZoomed($h) -and -not $frente) { $frente = $true; [NmV]::Crece($h) }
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

# (Fer 24-dic: «que yo me entere cuando usen cada uno de los sistemas»): solo cual sistema y a que hora; nada del cliente. El agente lo manda al CRM
function Uso($k) { $f = Join-Path $Aqui ('uso-' + (Get-Date).ToString('yyyy-MM-dd') + '.txt'); for ($i = 0; $i -lt 4; $i++) { try { [IO.File]::AppendAllText($f, (Get-Date).ToString('HH:mm') + "|$k`r`n"); return } catch { Start-Sleep -Milliseconds 40 } } }
function Termina($v) {   # ya esta el reporte: se abre solo, sin preguntar
  $v.reporte = 'si'; $v.paso = 'fin'; Guarda $v; Log "venta $($v.fol): terminada"; if (-not $v.prueba) { Uso 'vta' }
  if ($v.archivo -and (Test-Path $v.archivo) -and -not $script:NoAbrir) { AbreGrande $v.archivo }
}

# avisos de otros modulos (compra.ps1): se ven con el mismo cuadro; si el otro modulo borra su archivo, el cuadro se quita solo
$Trae = { param($h) Add-Type -Namespace NM -Name Tr -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h); [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h); [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int n);' -ErrorAction SilentlyContinue; if ([NM.Tr]::IsIconic($h)) { [void][NM.Tr]::ShowWindowAsync($h, 9) }; [void][NM.Tr]::SetForegroundWindow($h) }
$DirA = Join-Path $Aqui 'avisos'; $script:AvAt = [datetime]::MinValue
function BuscaAvisos {
  if ((Get-Date) -lt $script:AvAt) { return }; $script:AvAt = (Get-Date).AddMilliseconds(900)
  foreach ($v in @($script:Ventas)) { if ($v.avA -and @('aviso', 'voy', 'guia', 'otra') -contains $v.paso -and -not (Test-Path $v.avA)) { $script:Ventas.Remove($v) } elseif ($v.avA -and $v.paso -eq 'fin') { if (Test-Path $v.avA) { Remove-Item $v.avA -Force }; $script:Ventas.Remove($v) } }
  if (-not (Test-Path $DirA)) { return }
  foreach ($f in (Get-ChildItem $DirA -Filter '*.json')) {
    if (((Get-Date) - $f.LastWriteTime).TotalHours -gt 2) { Remove-Item $f.FullName -Force; continue }
    if (@($script:Ventas | Where-Object { $_.avA -eq $f.FullName }).Count) { continue }
    $j = LeeJson $f.FullName; if (-not $j -or -not $j.t) { continue }
    $v = [ordered]@{ fol = '_aviso'; paso = $(if ($j.voy) { 'voy' } elseif ($j.g) { 'guia' } elseif ($j.ops) { 'otra' } else { 'aviso' }); g = $j.g; ops = $j.ops; gAb = $false; avT = [string]$j.t; avX = [string]$j.x; avA = $f.FullName; frente = [string]$j.frente; avR = [string]$j.resp; avS = [string]$j.solo; prueba = $true; paquete = 'si'; verde = 'no'; quien = 'aviso'; precio = 0.0; enganche = 0.0; creada = (Get-Date).ToString('s') }
    [void]$script:Ventas.Add($v); Log "aviso: $($j.t)"
  }
}

# ---------- cuadro Pendientes (Fer 24-dic: «quiero que ese cuadro salga como los cuadros de venta al facturar»; «los pendientes no van en el crm, van en un cuadro en la pc») ----------
# Sale solo a las 10 am y a las 4 pm si hay algo; una venta siempre va primero. Al cerrarlo queda una burbuja azul con «?»; al picarla se abre otra vez. Las listas las hace el CRM (pnd_ver)
# Compu de gerente: nota de credito, quejas y precios. Compu de vendedor: esperando respuesta, insistir y citas. Cada renglon: [titulo, detalle, celular, derecha]
$PendF = Join-Path $Aqui 'pend-visto.txt'; $PendYa = Join-Path $Aqui 'pend-abre.txt'; $script:PendAt = [datetime]::MinValue; $script:PendPide = $false; $script:PendD = $null; $script:PendDia = ''
$PendQ = @{ g = @(@('nc', 'Nota de crédito'), @('qj', 'Quejas'), @('pr', 'Precios')); v = @(@('es', 'Esperando respuesta'), @('in', 'Insistir'), @('ci', 'Citas')) }
$PendEj = @{   # ejemplos para la compu de prueba
  nc = @{ n = 1; l = @(, @('Winmex Classic 190', 'Ticket 1204 · 22 dic', '', '$3,200')) }
  qj = @{ n = 2; l = @(@{ k = 'e1'; m = 'Lerma · 23 dic · 17:20'; n = 'Ejemplo: la moto salió con falla'; ch = @(@('abierto', 'r'), @('rojo', ''), @('garantia', '')); x = 'El cliente dice que su moto se apaga y que nadie le ha dado respuesta.'; d = @(@('Qué hacer', 'Llamarle y darle cita con el mecánico'), @('Escalado hasta', 'Daniel')); tel = '0000000001'; c = @(, @('Compu Lerma · 23/12 · 18:05', 'Ya se le llamó, viene mañana.')) },
      @{ k = 'e2'; m = 'Lerma · 21 dic · 11:02'; n = 'Ejemplo: no le han dado sus placas'; ch = @(@('abierto', 'r'), @('rojo', ''), @('queja', '')); x = 'Lleva un mes esperando sus placas.'; d = @(, @('Qué hacer', 'Revisar el trámite y avisarle')); tel = '0000000002'; c = @() }) }
  pr = @{ n = 1; l = @(, @('Winmex Classic 190', 'Valle la vendió en $29,900. Ana la da en $27,500.', '', '', 'pok', 29900, 27500)) }
  es = @{ n = 2; l = @(@('Cliente de ejemplo 1', 'Preguntó si hay en color negro', '0000000003', 'Katy'), @('Cliente de ejemplo 2', 'Pidió la mensualidad', '0000000004', 'Maggy')) }
  in = @{ n = 1; l = @(, @('Cliente de ejemplo 3', 'Le mandaron la cotización y no contestó', '0000000005', 'Katy')) }
  ci = @{ n = 1; l = @(, @('Cliente de ejemplo 4', 'Viene a ver la moto', '0000000006', 'Hoy')) }
}
function PendUno($v, $k) { if ($v -and $v.pd) { return $v.pd[$k] }; return $null }
function PendN($v, $k) { $x = PendUno $v $k; if ($x -and $null -ne $x['n']) { return [int]$x['n'] }; return $null }   # null = no se pudo leer
function PendAbre($d, $rol) {
  foreach ($v in @($script:Ventas)) { if ($v.paso -like 'pend*') { $v.pd = $d; if ($script:Activa -eq $v) { Pinta }; return $v } }
  $v = [ordered]@{ fol = '_aviso'; paso = 'pend'; pk = ''; rol = $rol; pd = $d; pq = @{}; op = @{}; rollo = 0.0; avA = (Join-Path $DirA 'pend'); prueba = $true; paquete = 'si'; verde = 'no'; quien = 'aviso'; precio = 0.0; enganche = 0.0; mal = $false; re = [datetime]::MinValue; creada = (Get-Date).ToString('s') }
  [void]$script:Ventas.Add($v); Log ('pendientes: ' + (@($PendQ[$rol] | ForEach-Object { "$($_[0])=$(PendN $v $_[0])" }) -join ' ')); return $v
}
function PendTrae([bool]$abre, $turno) {
  if ($script:PendPide) { return }; $script:PendPide = $true; $rl = $(if ($Vend) { 'v' } else { 'g' })
  if ($abre) { [void](PendAbre $(if ($script:PendDia -eq (Get-Date).ToString('yyyy-MM-dd')) { $script:PendD } else { $null }) $rl) }   # se ve de inmediato y se llena en cuanto contesta el CRM
  Crm @{ op = 'pnd_ver' } { param($r, $e) PendLlega $r $e $rl $abre $turno }.GetNewClosure()
}
function PendLlega($r, $e, $rl, $abre, $turno) {
  $script:PendPide = $false; $v = @($script:Ventas | Where-Object { $_.paso -like 'pend*' })[0]
  if (-not ($r -and $r.ok)) {
    $script:PendAt = (Get-Date).AddMinutes(5); Log "pendientes: el CRM no contesto: $e $($r.err)"
    if ($v -and -not $v.pd) { $v.mal = $true; $v.re = (Get-Date).AddSeconds(20); if ($script:Activa -eq $v) { Pinta } }; return
  }
  $d = $r['k']; $script:PendD = $d; $script:PendDia = (Get-Date).ToString('yyyy-MM-dd'); if ($turno) { [IO.File]::WriteAllText($PendF, $turno) }
  if ($v) { $v.mal = $false; $v.pd = $d; foreach ($k in @($v.pq.Keys)) { PendSaca $v ($k -split '\|', 2)[0] ($k -split '\|', 2)[1] }; if ($script:Activa -eq $v) { Pinta }; Log 'pendientes: al dia'; return }
  if ($abre) { return }
  $x = @{ pd = $d }; $hay = 0; foreach ($q in $PendQ[$rl]) { $n = PendN $x $q[0]; if ($n -gt 0) { $hay += $n } }
  if ($hay) { [void](PendAbre $d $rl) } else { Log 'pendientes: nada pendiente' }
}
function PendLlave($k, $f) { if ($k -eq 'qj') { return [string]$f['k'] }; if ($k -eq 'pr') { return [string]$f[0] }; return [string]$f[2] }
function PendSaca($v, $k, $q) {   # ya se atendio: se quita de la lista sin esperar al CRM
  $x = PendUno $v $k; if (-not $x -or -not $x['l']) { return }; $l = @($x['l'] | Where-Object { (PendLlave $k $_) -ne $q }); $m = @($x['l']).Count - $l.Count
  if ($m -gt 0) { $x['l'] = $l; $x['n'] = [math]::Max(0, [int]$x['n'] - $m) }
}
function PendToca { $v = $script:Activa; $v.creada = (Get-Date).ToString('s'); if (-not $v['uso']) { $v['uso'] = 1; Uso 'pen' }; return $v }   # una vez por cada que lo abren y pican algo
function PendWa($tel) {
  $v = PendToca; if ($tel -notmatch '^\d{10}$') { return }; $k = $v.pk; $script:W.Topmost = $false   # que WhatsApp quede al frente
  if ($Cfg.prueba) { Log 'pendientes: WhatsApp (ejemplo)' } else {
    $app = Test-Path (Join-Path $env:LOCALAPPDATA 'Packages\5319275A.WhatsAppDesktop_cv1g1gvanyjgm')   # Fer 24-dic: en la app todo cae en una sola ventana y no pide iniciar sesion a cada rato, como pasa con WhatsApp Web
    try { if (-not $app) { throw 'sin app' }; Start-Process "whatsapp://send?phone=52$tel" } catch { $app = $false; Start-Process "https://wa.me/52$tel" }
    Log "pendientes: WhatsApp desde $k ($(if ($app) { 'app' } else { 'navegador' }))"
  }
  if ($k -ne 'qj') { PendManda $v $k $tel @{ op = 'pnd_wa'; tel = $tel } }   # la queja se quita hasta que piquen Queja resuelta
}
function PendManda($v, $k, $q, $req) {
  PendSaca $v $k $q; $v.pq["$k|$q"] = 1; Pinta; if ($Cfg.prueba) { return }
  $vv = $v; $kk = "$k|$q"; $oo = $req.op
  Crm $req { param($r, $e) if (-not ($r -and $r.ok)) { PendNo $vv $kk "${oo}: $e $($r.err)" } }.GetNewClosure()
}
function PendNo($v, $q, $que) { Log $que; $v.pq.Remove($q); if ($v.paso -like 'pend*') { PendTrae $true '' } }   # no se guardo: vuelve a salir en la lista
function PendComenta($f, $tx) {
  $v = PendToca; $tx = $tx.Trim(); if (-not $tx) { return }
  if ($Cfg.prueba) { $f['c'] = @($f['c']) + , @(('Compu · ' + (Get-Date).ToString('d/M · H:mm')), $tx); Pinta; return }
  $vv = $v; $ff = $f; Crm @{ op = 'pnd_qcom'; k = [string]$f['k']; com = $tx } { param($r, $e) PendComLlega $vv $ff $r $e }.GetNewClosure()
}
function PendComLlega($v, $f, $r, $e) { if ($r -and $r.ok) { $f['c'] = @($r['c']) } else { Log "pnd_qcom: $e $($r.err)" }; if ($script:Activa -eq $v -and $v.paso -eq 'pendl') { Pinta } }
function PendVuelta {
  $b = @($script:Ventas | Where-Object { $_.paso -like 'pend*' })[0]
  if ($b -and ((Get-Date) - [datetime]$b.creada).TotalMinutes -gt 10) { Log 'pendientes: nadie lo toco, se quita'; if ($script:Activa -eq $b) { Pasa 'fin' } else { $b.paso = 'fin' } }
  if (Test-Path $PendYa) { Remove-Item $PendYa -Force; $script:PendClic = $true }
  $clic = [bool]$script:PendClic; $script:PendClic = $false
  if ($b) { if ($clic) { $b.creada = (Get-Date).ToString('s'); $script:W.Topmost = $true; [void]$script:W.Activate() }; if ($b.mal -and $PendTok -and (Get-Date) -gt $b.re) { $b.re = (Get-Date).AddSeconds(30); PendTrae $true '' }; return }
  $n = Get-Date; $ya = ''; if (Test-Path $PendF) { $ya = [IO.File]::ReadAllText($PendF).Trim() }
  if ([IO.File]::Exists((Join-Path $Base 'oficina.txt'))) { return }   # Oficinas (Fer 26-dic): ahi no hay pendientes de agencia; los de ejemplo solo confunden
  if ($Cfg.prueba -or -not $PendTok) {   # en la compu de prueba no hay agencia: salen una vez, con ejemplos (primero el de gerentes, luego el de vendedores)
    if ($ya -and -not $clic) { return }; $q = @('g', 'v'); if ($Vend) { $q = @('v') } elseif ($Cfg.rol) { $q = @('g') }
    if (-not $script:PendTurno) { $script:PendTurno = 0 }; $d = @{}; foreach ($k in $PendEj.Keys) { $d[$k] = @{ n = $PendEj[$k].n; l = @($PendEj[$k].l) } }
    [void](PendAbre $d $q[$script:PendTurno % $q.Count]); $script:PendTurno++; if ($script:PendTurno -ge $q.Count) { [IO.File]::WriteAllText($PendF, 'ejemplo') }; return
  }
  if ($clic) { PendTrae $true ''; return }
  if ($script:PendPide -or $n -lt $script:PendAt -or $n.Hour -lt 10 -or $n.Hour -ge 19) { return }
  $t = $n.ToString('yyyy-MM-dd') + $(if ($n.Hour -ge 16) { ' tarde' } else { ' manana' }); if ($ya -eq $t) { return }
  $script:PendAt = $n.AddMinutes(2); PendTrae $false $t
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
  if ($Cfg.prueba -or -not $script:CrmListo -or -not ($Datos -and (@($Datos.activas) -contains $Suc))) { return }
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
    $tot = Num $x.factura.total; $vale = Num $x.sugerido.nota_credito_vales; if ($vale -gt 0 -and $vale -lt $tot * 0.5) { $tot = $tot - $vale }   # precio real = factura menos la nota de credito
    $eng = Num $x.sugerido.enganche; if ((-not $eng -and -not (Num $x.sugerido.financiera)) -or $eng -gt $tot) { $eng = $tot }
    Crm @{ op = 'vta_abre'; folio = $fo; ticket = [int]$x.ticket; serie = [string]$x.serie_vin } { param($r, $e) if (-not ($r -and $r.ok)) { Log "vta_abre: $e $($r.err)" } }   # el CRM espera estos datos antes de armar las hojas
    [void](NuevaVenta @{ fol = $fo; serie = [string]$x.serie_vin; articulo = [string]@($x.articulos)[0].descripcion; cliente = [string]$x.cliente.nombre; ticket = [int]$x.ticket; precio = $tot; enganche = $eng; cero = [bool](-not $eng -and (Num $x.sugerido.cheque) -gt 0); telm = $(if (-not $x.cliente.PSObject.Properties['celular'] -or (Tel10 $(if ($x.cliente.celular) { $x.cliente.celular } else { $x.cliente.telefono }))) { '' } else { 'pide' })
        pdf = (Join-Path $Base "sicar-trabajo\pdf\$fo factura.pdf") })
  }
  if ($primera -and -not (Test-Path $Vistas)) { [IO.File]::WriteAllText($Vistas, '', $Utf8) }
}

# ---------- cuadro (mismos colores y medidas que Tramitar en el CRM) ----------
$NS = 'xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"'
function Xaml($t) { return [Windows.Markup.XamlReader]::Parse($t) }
$Letra = 'Segoe UI'; if (Test-Path (Join-Path $Aqui 'letra\inter-600.ttf')) { $Letra = (New-Object Uri ((Join-Path $Aqui 'letra') + '\')).AbsoluteUri + '#Inter, Segoe UI' }
# sombra hecha con capas transparentes: el efecto de Windows obliga a redibujar todo en cada movimiento
$Sombra = ''; foreach ($k in 0..17) { $z = 38 - $k * 2; $Sombra += "<Border Margin=`"$($z),$($z + 8),$($z),$($z - 8)`" CornerRadius=`"$(18 + $k * 2)`" Background=`"#$('{0:X2}' -f [int](1 + 3 * [math]::Pow(1 - $k / 18.0, 1.6)))0F1C26`" IsHitTestVisible=`"False`"/>" }
$Marco = @"
<Window $NS Title="Novamotos" WindowStyle="None" AllowsTransparency="True" Background="Transparent" Topmost="True" ResizeMode="NoResize" WindowStartupLocation="Manual" FontFamily="$Letra" Foreground="#17212B" UseLayoutRounding="True" SnapsToDevicePixels="True" TextOptions.TextFormattingMode="Ideal">
 <Window.Resources>
  <Style x:Key="Azul" TargetType="Button"><Setter Property="Foreground" Value="#FFFFFF"/><Setter Property="FontSize" Value="15"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Height" Value="46"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="#1590CC" CornerRadius="10" Padding="22,0"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#107DB3"/></Trigger><Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#0C6896"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#B9D9EA"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Opcion" TargetType="Button"><Setter Property="Foreground" Value="#17212B"/><Setter Property="FontSize" Value="15"/><Setter Property="FontWeight" Value="Normal"/><Setter Property="Height" Value="46"/><Setter Property="Margin" Value="5"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="#EBF1F5" BorderBrush="#EBF1F5" BorderThickness="1" CornerRadius="10"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#1590CC"/></Trigger><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#E4F3FB"/><Setter TargetName="b" Property="BorderBrush" Value="#1590CC"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Fila" TargetType="Button"><Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="Foreground" Value="#17212B"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="Margin" Value="0,0,0,6"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="#EBF1F5" BorderBrush="#EBF1F5" BorderThickness="1" CornerRadius="10" Padding="15,9"><ContentPresenter VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#1590CC"/></Trigger><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#E4F3FB"/><Setter TargetName="b" Property="BorderBrush" Value="#1590CC"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Limpio" TargetType="Button"><Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border Background="Transparent"><ContentPresenter/></Border></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Chico" TargetType="Button"><Setter Property="Foreground" Value="#17212B"/><Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Height" Value="34"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="#FFFFFF" BorderBrush="#CBD5DC" BorderThickness="1" CornerRadius="8" Padding="12,0"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#E4F3FB"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Atras" TargetType="Button"><Setter Property="Cursor" Value="Hand"/><Setter Property="Width" Value="32"/><Setter Property="Height" Value="32"/><Setter Property="ToolTip" Value="Regresar"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="Transparent" CornerRadius="8"><Path Data="M8,2 L2,8 L8,14" Stroke="#5B6873" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#F3F6F8"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Cierra" TargetType="Button"><Setter Property="Cursor" Value="Hand"/><Setter Property="Width" Value="36"/><Setter Property="Height" Value="36"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="Transparent" CornerRadius="8"><Path Data="M2,2 L14,14 M14,2 L2,14" Stroke="#5B6873" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#F3F6F8"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Verde" TargetType="Button"><Setter Property="Foreground" Value="#FFFFFF"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Height" Value="42"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="b" Background="#2FA062" CornerRadius="10" Padding="14,0"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#288A54"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="Caja" TargetType="TextBox"><Setter Property="Height" Value="48"/><Setter Property="FontSize" Value="19"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="#17212B"/><Setter Property="CaretBrush" Value="#1590CC"/><Setter Property="VerticalContentAlignment" Value="Center"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox"><Border x:Name="b" Background="#FFFFFF" BorderBrush="#CBD5DC" BorderThickness="1" CornerRadius="10" Padding="11,0"><ScrollViewer x:Name="PART_ContentHost" RenderOptions.ClearTypeHint="Enabled" VerticalAlignment="Center"/></Border>
    <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#93A3AE"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#1590CC"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
 </Window.Resources>
 <Grid x:Name="Todo" Width="500">
  <Grid x:Name="Placa" VerticalAlignment="Center">
   $Sombra
   <Border x:Name="Tarjeta" Margin="40" Background="#FFFFFF" CornerRadius="16" BorderBrush="#D9E0E5" BorderThickness="1" RenderOptions.ClearTypeHint="Enabled" Padding="27" ClipToBounds="True">
    <ContentControl x:Name="Cuerpo" Focusable="False" VerticalAlignment="Top"><ContentControl.RenderTransform><TranslateTransform x:Name="Mueve"/></ContentControl.RenderTransform></ContentControl>
   </Border>
  </Grid>
 </Grid>
</Window>
"@
$Tit = 'FontSize="21" FontWeight="SemiBold" Foreground="#17212B"'
$Impresora = '<Canvas Width="120" Height="92" HorizontalAlignment="Center" Margin="0,2,0,16"><Border Canvas.Left="28" Canvas.Top="0" Width="64" Height="56" CornerRadius="4" Background="#2E9E62"/><Border Canvas.Left="0" Canvas.Top="38" Width="120" Height="54" CornerRadius="10" Background="#DCE4E9"/><Border Canvas.Left="20" Canvas.Top="52" Width="80" Height="5" CornerRadius="2.5" Background="#8FA0AC"/><Ellipse Canvas.Left="98" Canvas.Top="72" Width="8" Height="8" Fill="#1590CC"/></Canvas>'
$Vistas_ = @{
  verde   = "<StackPanel $NS>$Impresora<TextBlock $Tit HorizontalAlignment=`"Center`">Pon 1 hoja <Run Foreground=`"#1F7F4C`" FontWeight=`"Bold`">VERDE</Run></TextBlock><Button x:Name=`"Si`" Content=`"Listo`" IsDefault=`"True`" Margin=`"0,22,0,0`"/></StackPanel>"
  datos   = "<StackPanel $NS><Grid><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"14`"/><ColumnDefinition/></Grid.ColumnDefinitions><StackPanel><TextBlock Text=`"Precio de venta real`" FontSize=`"13`" Foreground=`"#55626D`" Margin=`"0,0,0,7`"/><TextBox x:Name=`"Precio`"/></StackPanel><StackPanel Grid.Column=`"2`"><TextBlock x:Name=`"EngT`" Text=`"Enganche real`" FontSize=`"13`" Foreground=`"#55626D`" Margin=`"0,0,0,7`"/><TextBox x:Name=`"Enganche`"/></StackPanel></Grid><StackPanel x:Name=`"TelP`" Visibility=`"Collapsed`" Margin=`"0,16,0,0`"><TextBlock x:Name=`"TelT`" Text=`"Falta el teléfono del cliente`" FontSize=`"13`" FontWeight=`"SemiBold`" Foreground=`"#B4321F`" Margin=`"0,0,0,7`"/><TextBox x:Name=`"Tel`" MaxLength=`"16`" AutomationProperties.Name=`"Teléfono del cliente`"/></StackPanel><Grid Margin=`"0,22,0,0`"><Grid.ColumnDefinitions><ColumnDefinition Width=`"Auto`"/><ColumnDefinition/></Grid.ColumnDefinitions><Grid x:Name=`"Reloj`" Width=`"46`" Height=`"46`" Margin=`"0,0,14,0`"><Ellipse Stroke=`"#E3E9ED`" StrokeThickness=`"4`"/><Ellipse x:Name=`"Aro`" Stroke=`"#1590CC`" StrokeThickness=`"4`" RenderTransformOrigin=`"0.5,0.5`"><Ellipse.RenderTransform><RotateTransform Angle=`"-90`"/></Ellipse.RenderTransform></Ellipse><TextBlock x:Name=`"Segundos`" FontSize=`"15`" FontWeight=`"SemiBold`" Foreground=`"#17212B`" HorizontalAlignment=`"Center`" VerticalAlignment=`"Center`"/></Grid><Button x:Name=`"Si`" Grid.Column=`"1`" Content=`"Sí, datos correctos`" IsDefault=`"True`"/></Grid></StackPanel>"
  aviso   = "<StackPanel $NS><TextBlock x:Name=`"AvT`" Text=`"El reporte sigue en camino`" $Tit HorizontalAlignment=`"Center`"/><TextBlock x:Name=`"AvX`" Text=`"Búscalo en el CRM, Tramitar reporte`" FontSize=`"15`" Foreground=`"#55626D`" HorizontalAlignment=`"Center`" Margin=`"0,8,0,0`"/><Button x:Name=`"Si`" Content=`"OK`" IsDefault=`"True`" Margin=`"0,22,0,0`"/><Button x:Name=`"NoP`" Content=`"No puedo`" Visibility=`"Collapsed`" Margin=`"0,10,0,0`"/></StackPanel>"
  guia    = "<StackPanel $NS><TextBlock x:Name=`"AvT`" $Tit TextWrapping=`"Wrap`" HorizontalAlignment=`"Center`" TextAlignment=`"Center`"/><TextBlock x:Name=`"AvX`" FontSize=`"15`" Foreground=`"#55626D`" TextWrapping=`"Wrap`" HorizontalAlignment=`"Center`" TextAlignment=`"Center`" Margin=`"0,8,0,0`"/><UniformGrid x:Name=`"Filas`" Columns=`"3`" Visibility=`"Collapsed`" Margin=`"-4,16,-4,-4`"/><Button x:Name=`"Si`" Margin=`"0,22,0,0`"/><Grid Margin=`"0,10,0,0`"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"Auto`"/></Grid.ColumnDefinitions><Button x:Name=`"NoP`" Content=`"No puedo`"/><Button x:Name=`"Otra`" Grid.Column=`"1`" Content=`"Abrir página`" Visibility=`"Collapsed`"/></Grid></StackPanel>"
  otra    = "<StackPanel $NS><TextBlock x:Name=`"AvT`" $Tit HorizontalAlignment=`"Center`"/><TextBlock x:Name=`"AvX`" FontSize=`"15`" Foreground=`"#55626D`" HorizontalAlignment=`"Center`" TextAlignment=`"Center`" TextWrapping=`"Wrap`" MaxWidth=`"400`" Margin=`"0,8,0,0`"/><UniformGrid x:Name=`"Filas`" Rows=`"1`" Margin=`"-5,22,-5,0`"/><Button x:Name=`"NoP`" Content=`"No, gracias`" Margin=`"0,10,0,0`"/></StackPanel>"
  pend    = "<StackPanel $NS><Grid><TextBlock Text=`"Pendientes`" $Tit VerticalAlignment=`"Center`"/><Button x:Name=`"Cierra`" AutomationProperties.Name=`"Cerrar`" HorizontalAlignment=`"Right`" VerticalAlignment=`"Center`" Margin=`"0,-6,-10,-6`"/></Grid><StackPanel x:Name=`"T1`" Margin=`"0,16,0,-10`"/><TextBlock x:Name=`"AvX`" FontSize=`"13`" Foreground=`"#55626D`" TextWrapping=`"Wrap`" Visibility=`"Collapsed`" Margin=`"0,20,0,0`"/></StackPanel>"
  pendl   = "<StackPanel $NS><Grid Margin=`"0,0,0,12`"><StackPanel Orientation=`"Horizontal`"><Button x:Name=`"Atras`" AutomationProperties.Name=`"Regresar`" Margin=`"-10,0,4,0`"/><TextBlock x:Name=`"Titulo`" $Tit VerticalAlignment=`"Center`"/></StackPanel><Button x:Name=`"Cierra`" AutomationProperties.Name=`"Cerrar`" HorizontalAlignment=`"Right`" VerticalAlignment=`"Center`" Margin=`"0,-6,-10,-6`"/></Grid><ScrollViewer x:Name=`"Rollo`" MaxHeight=`"400`" VerticalScrollBarVisibility=`"Auto`" Focusable=`"False`"><StackPanel x:Name=`"Filas`"/></ScrollViewer><TextBlock x:Name=`"AvX`" FontSize=`"15`" Foreground=`"#55626D`" TextWrapping=`"Wrap`" Visibility=`"Collapsed`" Margin=`"0,4,0,4`"/></StackPanel>"
  voy     = "<StackPanel $NS><TextBlock Text=`"¿Voy bien?`" $Tit/><TextBlock x:Name=`"AvX`" FontSize=`"16`" Foreground=`"#17212B`" TextWrapping=`"Wrap`" MaxHeight=`"230`" Margin=`"0,10,0,0`"/><Grid x:Name=`"Dos`" Margin=`"0,22,0,0`"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"10`"/><ColumnDefinition/></Grid.ColumnDefinitions><Button x:Name=`"NoB`" Content=`"No, porque…`"/><Button x:Name=`"Si`" Grid.Column=`"2`" Content=`"Sí`"/></Grid><Grid x:Name=`"Otro`" Visibility=`"Collapsed`" Margin=`"0,22,0,0`"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"Auto`"/></Grid.ColumnDefinitions><TextBox x:Name=`"Texto`" MaxLength=`"250`" AutomationProperties.Name=`"Porque`"/><Button x:Name=`"Manda`" Grid.Column=`"1`" Content=`"Listo`" IsDefault=`"True`" IsEnabled=`"False`" Height=`"48`" Margin=`"10,0,0,0`"/></Grid></StackPanel>"
  lista   = "<StackPanel $NS><StackPanel Orientation=`"Horizontal`" Margin=`"0,0,0,14`"><Button x:Name=`"Atras`" AutomationProperties.Name=`"Regresar`" Margin=`"-10,0,4,0`"/><TextBlock x:Name=`"Titulo`" $Tit VerticalAlignment=`"Center`"/></StackPanel><UniformGrid x:Name=`"Opciones`" Columns=`"2`" Margin=`"-5,-5,-5,0`"/><Grid x:Name=`"Solo`" Margin=`"-5,0`"/><Grid x:Name=`"Otro`" Visibility=`"Collapsed`" Margin=`"0,10,0,0`"><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"Auto`"/></Grid.ColumnDefinitions><TextBox x:Name=`"Texto`" MaxLength=`"30`"/><Button x:Name=`"Si`" Grid.Column=`"1`" Content=`"Listo`" IsDefault=`"True`" IsEnabled=`"False`" Height=`"48`" Margin=`"10,0,0,0`"/></Grid></StackPanel>"
}
$script:W = $null; $script:Activa = $null; $script:PasoV = ''; $script:C = @{}; $script:PintaAt = [datetime]::MinValue; $script:OcupadoAt = [datetime]::MinValue
function Ventana {
  $w = Xaml $Marco; $script:W = $w
  # en monitores normales (100%) va mas grande: mas puntos por letra, se ve mas nitido
  $esc = [math]::Max(1.0, [math]::Min(1.35, [Windows.SystemParameters]::WorkArea.Height / 720)); $w.FindName('Todo').LayoutTransform = New-Object Windows.Media.ScaleTransform $esc, $esc
  $filas = [math]::Ceiling(([math]::Max(@(ListaDe 'vendedores').Count, @(ListaDe 'origenes').Count) + 1) / 2.0)
  $w.Width = 500 * $esc; $w.Height = [math]::Min([Windows.SystemParameters]::WorkArea.Height, [math]::Max(590, 250 + 56 * $filas) * $esc)   # lo que sobra es transparente y deja pasar los clics
  $ic = Join-Path $Aqui 'icono.png'
  if (Test-Path $ic) { $b = New-Object Windows.Media.Imaging.BitmapImage; $b.BeginInit(); $b.CacheOption = 'OnLoad'; $b.UriSource = New-Object Uri $ic; $b.EndInit(); $w.Icon = $b }   # solo se ve en la barra de tareas
  $w.FindName('Tarjeta').add_MouseLeftButtonDown({ try { $script:W.DragMove() } catch {} })   # se mueve jalando de cualquier parte vacia
  $w.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true } })   # no se cierra a media venta
  $w.add_PreviewMouseDown({ param($s, $e) if ([DateTime]::UtcNow -lt $script:Libre) { $e.Handled = $true; Log "clic de mas en $($script:PasoV): no cuenta" } })
  $w.add_PreviewKeyDown({ param($s, $e) if (@('Return', 'Space') -contains [string]$e.Key -and ([DateTime]::UtcNow -lt $script:Libre -or $e.IsRepeat)) { $e.Handled = $true } })
}
# (Valle 31-dic, VALL-307 quedo a nombre de otro vendedor) si pican dos veces, o la compu se atora y el clic llega tarde, ese clic caia en el cuadro siguiente y elegia un nombre sin querer.
# Lo que se pico antes de que el cuadro nuevo se viera no cuenta: los clics atrasados pasan antes que PintaYa (Background), y despues se da medio segundo mas
$script:Libre = [DateTime]::MinValue; $script:LibreMs = 500
function PintaYa { $script:Libre = [DateTime]::UtcNow.AddMilliseconds($script:LibreMs); $script:LibreMs = 500 }
function N($n) { return $script:C.raiz.FindName($n) }
function Pinta {
  $v = $script:Activa; $cam = $script:PasoV -ne $v.paso; $script:PasoV = $v.paso
  $nom = $(if ($v.paso -eq 'quien' -or $v.paso -eq 'donde') { 'lista' } else { $v.paso })
  $x = Xaml $Vistas_[$nom]; $script:C = @{ raiz = $x }
  $pl = $script:W.FindName('Placa'); $antes = $(if ($script:W.IsVisible) { $pl.ActualHeight } else { 0 })
  $script:W.FindName('Cuerpo').Content = $x
  # siempre se puede regresar a corregir: si ya se habian mandado, se rehacen
  $ver = ($v.paso -eq 'donde') -or ($v.paso -eq 'quien') -or ($v.paso -eq 'pendl'); if ($v.paso -notlike 'pend*' -and -not $script:W.Topmost) { $script:W.Topmost = $true }
  $at = N 'Atras'; if ($at) { $at.Style = $script:W.FindResource('Atras'); $at.Visibility = $(if ($ver) { 'Visible' } else { 'Collapsed' }); $at.add_Click({ Regresa }) }
  $ci = N 'Cierra'; if ($ci) { $ci.Style = $script:W.FindResource('Cierra'); $ci.add_Click({ Pasa 'fin' }) }   # se hace burbuja
  $si = N 'Si'; if ($si) { $si.Style = $script:W.FindResource('Azul') }
  switch ($v.paso) {
    'aviso' {
      if ($v.avT) { (N 'AvT').Text = [string]$v.avT; (N 'AvX').Text = [string]$v.avX }
      if ($v.avR) {   # (Fer 25-dic) una factura que ocupa a una persona: «Listo» = ya lo hice, «No puedo» = que le toque a otra agencia
        $si.Content = 'Listo'; $np = N 'NoP'; $np.Style = $script:W.FindResource('Opcion'); $np.Height = $si.Height; $np.Margin = New-Object Windows.Thickness 0, 10, 0, 0; if ($v.avS) { $np.Parent.Children.Remove($np) } else { $np.Visibility = 'Visible' }
        $np.add_Click({ $v = $script:Activa; Responde ([string]$v.avR) 'nopuedo'; $v.reporte = 'no'; Pasa 'fin' })
      }
      $si.add_Click({ $v = $script:Activa; if ($v.avR) { Responde ([string]$v.avR) 'listo' }; $v.reporte = 'no'; $fr = [string]$v.frente; Pasa 'fin'; if ($fr) { $pf = Get-Process -Name $fr -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1; if ($pf) { Fondo $Trae $pf.MainWindowHandle { param($r, $e) } } } })
    }
    'guia' {   # (Fer 28-dic) la factura la hace una persona: 1) abrir la pagina 2) picar donde va cada dato y luego picar el dato: se pega solo
      (N 'AvT').Text = [string]$v.avT; $np = N 'NoP'; $np.Style = $script:W.FindResource('Opcion'); $np.Height = $si.Height; $np.Margin = New-Object Windows.Thickness 0
      $np.add_Click({ $v = $script:Activa; Responde ([string]$v.avR) 'nopuedo'; $v.reporte = 'no'; Pasa 'fin' })
      if (-not $v.gAb) {
        (N 'AvX').Text = 'Falta facturar este ticket'; $si.Content = 'Abrir página'
        $si.add_Click({ $v = $script:Activa; GuiaAbre $v; Responde ([string]$v.avR) 'abrio'; $v.gAb = $true; Pinta; GuiaOrilla })
      } else {
        (N 'AvX').Text = "Pica el campo en la página y luego el dato.`n" + [string]$v.avX; $si.Content = 'Ya quedó'; $fi = N 'Filas'; $fi.Visibility = 'Visible'
        foreach ($d in @(@($v.g.d) + @($v.g.f))) {
          if (@($d).Count -lt 2) { continue }
          $b = New-Object Windows.Controls.Button; $b.Style = $script:W.FindResource('Fila'); $b.Tag = [string]$d[1]; $b.Margin = New-Object Windows.Thickness 4; $b.Focusable = $false
          $s = New-Object Windows.Controls.StackPanel; $t1 = New-Object Windows.Controls.TextBlock; $t2 = New-Object Windows.Controls.TextBlock
          $t1.Text = [string]$d[0]; $t1.FontSize = 12; $t1.Foreground = '#55626D'; $t2.Text = [string]$d[1]; $t2.FontSize = 15; $t2.FontWeight = 'SemiBold'; $t2.TextTrimming = 'CharacterEllipsis'
          [void]$s.Children.Add($t1); [void]$s.Children.Add($t2); $b.Content = $s; [Windows.Automation.AutomationProperties]::SetName($b, [string]$d[0]); $b.ToolTip = [string]$d[1]
          $b.add_Click({ param($s, $e) GuiaPega ([string]$s.Tag); $s.Opacity = 0.55 }); [void]$fi.Children.Add($b)
        }
        $ot = N 'Otra'; $ot.Style = $script:W.FindResource('Opcion'); $ot.Height = $si.Height; $ot.Width = 130; $ot.Margin = New-Object Windows.Thickness 10, 0, 0, 0; $ot.Visibility = 'Visible'; $ot.add_Click({ GuiaAbre $script:Activa })
        $si.add_Click({ $v = $script:Activa; Responde ([string]$v.avR) 'listo'; $v.reporte = 'no'; Pasa 'fin' })
      }
    }
    'otra' {   # (Fer 28-dic) cual otra financiera: se abre solo la que piquen
      (N 'AvT').Text = [string]$v.avT; (N 'AvX').Text = [string]$v.avX; $np = N 'NoP'; $np.Style = $script:W.FindResource('Opcion'); $np.Margin = New-Object Windows.Thickness 0, 10, 0, 0
      foreach ($d in @($v.ops)) { $b = New-Object Windows.Controls.Button; $b.Style = $script:W.FindResource('Azul'); $b.Content = [string]$d[1]; $b.Tag = [string]$d[0]; $b.Margin = New-Object Windows.Thickness 5, 0, 5, 0; $b.add_Click({ param($s, $e) $v = $script:Activa; Responde ([string]$v.avR) ([string]$s.Tag); $v.reporte = 'no'; Pasa 'fin' }); [void](N 'Filas').Children.Add($b) }
      $np.add_Click({ $v = $script:Activa; Responde ([string]$v.avR) 'no'; $v.reporte = 'no'; Pasa 'fin' })
    }
    'pend' {
      foreach ($q in $PendQ[$(if ($v.rol) { $v.rol } else { 'g' })]) {
        $n = PendN $v $q[0]; $b = New-Object Windows.Controls.Button; $b.Style = $script:W.FindResource('Fila'); $b.Tag = $q[0]; $b.MinHeight = 50; $b.Margin = New-Object Windows.Thickness 0, 0, 0, 10
        $g = New-Object Windows.Controls.DockPanel; $t1 = New-Object Windows.Controls.TextBlock; $t2 = New-Object Windows.Controls.TextBlock; [Windows.Controls.DockPanel]::SetDock($t1, 'Right')
        $t1.Text = $(if (-not $v.pd -and -not $v.mal) { [string][char]0x2026 } elseif ($null -eq $n) { [string][char]0x2013 } elseif ($n -lt 0) { '!' } else { [string]$n }); $t1.FontSize = 17; $t1.FontWeight = 'SemiBold'
        $t2.Text = $q[1]; $t2.FontSize = 15; foreach ($x in $t1, $t2) { $x.VerticalAlignment = 'Center' }; if ($n -eq 0) { $g.Opacity = 0.5 }
        [void]$g.Children.Add($t1); [void]$g.Children.Add($t2); $b.Content = $g; [Windows.Automation.AutomationProperties]::SetName($b, $q[1])
        $b.add_Click({ param($s, $e) $v = $script:Activa; if ($v.pd) { $v.pk = [string]$s.Tag; $v.rollo = 0.0; $v.creada = (Get-Date).ToString('s'); Pasa 'pendl' } })
        [void](N 'T1').Children.Add($b)
      }
      if ($script:AsHay) {
        $on = AsisOn; $b = New-Object Windows.Controls.Button; $b.Style = $script:W.FindResource('Limpio'); $b.Margin = New-Object Windows.Thickness 16, 6, 16, 10; $g = New-Object Windows.Controls.DockPanel; $t1 = New-Object Windows.Controls.TextBlock; $t2 = New-Object Windows.Controls.TextBlock; [Windows.Controls.DockPanel]::SetDock($t1, 'Right')
        $t1.Text = $(if ($on) { 'Prendido' } else { 'Apagado' }); $t2.Text = 'Asistente de financieras'; foreach ($x in $t1, $t2) { $x.FontSize = 13; $x.Foreground = Pincel '#55626D' }; $t1.FontWeight = 'SemiBold'; if ($on) { $t1.Foreground = Pincel '#1590CC' }
        [void]$g.Children.Add($t1); [void]$g.Children.Add($t2); $b.Content = $g; [Windows.Automation.AutomationProperties]::SetName($b, 'Asistente de financieras'); $b.add_Click({ [void](PendToca); AsisPon (-not (AsisOn)); Pinta }); [void](N 'T1').Children.Add($b)
      }
      if ($v.mal -and -not $v.pd) { (N 'AvX').Text = 'Sin conexión con el CRM. Se intenta otra vez solo.'; (N 'AvX').Visibility = 'Visible' }
    }
    'pendl' {
      $q = @(@($PendQ.g) + @($PendQ.v) | Where-Object { $_[0] -eq $v.pk })[0]; (N 'Titulo').Text = $q[1]; $x = PendUno $v $v.pk; $n = PendN $v $v.pk; $hay = @(); if ($x -and $x['l']) { $hay = @($x['l'] | Where-Object { $_ }) }
      if ($v.pk -eq 'qj') { foreach ($f in $hay) { [void](N 'Filas').Children.Add((Queja $f)) }; $fs = @() } else { $fs = $hay }
      $gris = (New-Object Windows.Media.BrushConverter).ConvertFromString('#55626D')
      foreach ($f in $fs) {
        $tel = [string]$f[2]; $der = [string]$f[3]; if ($der -eq $Suc) { $der = '' }; $g = New-Object Windows.Controls.Grid; foreach ($an in 1, 0) { $c = New-Object Windows.Controls.ColumnDefinition; if (-not $an) { $c.Width = [Windows.GridLength]::Auto }; $g.ColumnDefinitions.Add($c) }
        $sp = New-Object Windows.Controls.StackPanel; $a1 = New-Object Windows.Controls.TextBlock; $a1.Text = [string]$f[0]; $a1.FontSize = 15; $a1.FontWeight = 'SemiBold'; $a1.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add($a1)
        if ($f[1]) { $a2 = New-Object Windows.Controls.TextBlock; $a2.Text = [string]$f[1]; $a2.FontSize = 13; $a2.Foreground = $gris; $a2.TextWrapping = 'Wrap'; $a2.MaxHeight = 36; $a2.TextTrimming = 'CharacterEllipsis'; $a2.Margin = New-Object Windows.Thickness 0, 2, 0, 0; [void]$sp.Children.Add($a2) }
        [void]$g.Children.Add($sp); $d = New-Object Windows.Controls.StackPanel; $d.VerticalAlignment = 'Center'; $d.Margin = New-Object Windows.Thickness 12, 0, 0, 0; [Windows.Controls.Grid]::SetColumn($d, 1); [void]$g.Children.Add($d)
        if ($f.Count -gt 6 -and $f[4] -eq 'pok') {   # (Fer 31-dic: «confirmar no se entiende») alguien la vendio a otro precio que el de Ana: se cambia en el CRM y en Ana, o se deja
          $wp = New-Object Windows.Controls.WrapPanel; $wp.Margin = New-Object Windows.Thickness 0, 8, 0, 0
          foreach ($z in @('pnd_prc', "Cambiar a $(Pesos $f[5])"), @('pnd_pok', "Dejar en $(Pesos $f[6])")) {
            $rb = New-Object Windows.Controls.Button; $rb.Style = $script:W.FindResource('Chico'); $rb.Content = $z[1]; $rb.Margin = New-Object Windows.Thickness 0, 0, 8, 0; $rb.Tag = @($z[0], [string]$f[0], $f[5], $f[6]); [Windows.Automation.AutomationProperties]::SetName($rb, "$($z[1]) $($f[0])")
            $rb.add_Click({ param($s, $e) $e.Handled = $true; $q = @($s.Tag); Log "pendientes: precio de $($q[1]): $(if ($q[0] -eq 'pnd_prc') { "cambiar $($q[3]) a $($q[2])" } else { "dejar en $($q[3])" })"; PendManda (PendToca) 'pr' $q[1] @{ op = $q[0]; m = $q[1]; p = $q[2]; a = $q[3] } }); [void]$wp.Children.Add($rb)
          }
          [void]$sp.Children.Add($wp)
        }
        elseif ($f.Count -gt 4 -and $f[4] -eq 'pok') { $rb = New-Object Windows.Controls.Button; $rb.Style = $script:W.FindResource('Chico'); $rb.Content = 'Confirmar'; $rb.Tag = [string]$f[0]; $rb.add_Click({ param($s, $e) $e.Handled = $true; $m = [string]$s.Tag; PendManda (PendToca) 'pr' $m @{ op = 'pnd_pok'; m = $m } }); [void]$d.Children.Add($rb) }
        elseif ($der) { $a3 = New-Object Windows.Controls.TextBlock; $a3.Text = $der; $a3.FontSize = 13; $a3.HorizontalAlignment = 'Right'; $a3.Foreground = $gris; [void]$d.Children.Add($a3) }
        if ($tel) { $a4 = New-Object Windows.Controls.TextBlock; $a4.Text = 'WhatsApp'; $a4.FontSize = 13; $a4.HorizontalAlignment = 'Right'; $a4.Foreground = $gris; [void]$d.Children.Add($a4) }
        $b = New-Object Windows.Controls.Button; $b.Style = $script:W.FindResource('Fila'); $b.Content = $g; $b.Tag = $tel; [Windows.Automation.AutomationProperties]::SetName($b, [string]$f[0])
        if ($tel) { $b.add_Click({ param($s, $e) if ($e.OriginalSource -eq $s) { PendWa ([string]$s.Tag) } }) } else { $b.Cursor = [Windows.Input.Cursors]::Arrow; $b.Focusable = $false }
        [void](N 'Filas').Children.Add($b)
      }
      $nt = $(if ($null -eq $n) { 'No se pudo leer. Se intenta otra vez solo.' } elseif ($n -lt 0) { 'El WhatsApp de esta agencia está desconectado de Ana.' } elseif (-not $hay.Count) { 'Nada pendiente.' } elseif ($n -gt $hay.Count) { "Y $($n - $hay.Count) más." } elseif ($v.pk -eq 'pr') { 'Cambia en el CRM y Ana, en las 7 agencias.' } else { '' })
      if ($nt) { (N 'AvX').Text = $nt; (N 'AvX').Visibility = 'Visible' }
      (N 'Rollo').add_ScrollChanged({ param($s, $e) if ($e.VerticalChange) { $script:Activa.rollo = $s.VerticalOffset; $script:Activa.creada = (Get-Date).ToString('s') } }); if ($v.rollo) { (N 'Rollo').UpdateLayout(); (N 'Rollo').ScrollToVerticalOffset($v.rollo) }
    }
    'voy' {
      (N 'AvX').Text = [string]$v.avX; (N 'NoB').Style = $script:W.FindResource('Opcion'); (N 'NoB').Margin = New-Object Windows.Thickness 0; (N 'NoB').Height = $si.Height; (N 'Texto').Style = $script:W.FindResource('Caja'); (N 'Manda').Style = $script:W.FindResource('Azul')
      $si.add_Click({ Contesta 'Sí' })
      (N 'NoB').add_Click({ (N 'Dos').Visibility = 'Collapsed'; (N 'Otro').Visibility = 'Visible'; [void](N 'Texto').Focus() })
      (N 'Texto').add_TextChanged({ param($s, $e) (N 'Manda').IsEnabled = [bool]$s.Text.Trim() })
      (N 'Manda').add_Click({ Contesta ('No, porque ' + (N 'Texto').Text.Trim()) })
    }
    'verde' { $si.add_Click({ $v = $script:Activa; $v.verde = 'pedida'; Log "venta $($v.fol): pican Listo, hoja verde puesta"; Pasa 'datos'; if (-not $v.prueba) { PideCorte } }) }
    'datos' {
      foreach ($k in 'Precio', 'Enganche') {
        $t = N $k; $t.Style = $script:W.FindResource('Caja'); $t.Tag = $k.ToLower(); $n = [double]$v[$t.Tag]; $t.Text = $(if ($n -gt 0 -or ($v.cero -and $t.Tag -eq 'enganche')) { Pesos $n } else { '' })
        $t.add_GotKeyboardFocus({ param($s, $e) $v = $script:Activa; $v._edita = $true; $n = [double]$v[$s.Tag]; $s.Text = $(if ($n -gt 0 -or ($v.cero -and $s.Tag -eq 'enganche')) { $n.ToString('0.##', $Inv) } else { '' }); $s.SelectAll(); Reloj })
        $t.add_PreviewMouseLeftButtonDown({ param($s, $e) if (-not $s.IsKeyboardFocused) { $e.Handled = $true; [void]$s.Focus() } })
        $t.add_TextChanged({ param($s, $e) if ($s.IsKeyboardFocused) { $script:Activa[$s.Tag] = Num $s.Text; if ($s.Tag -eq 'enganche') { $script:Activa.cero = ($s.Text -match '^\s*\$?\s*0+(\.0*)?\s*$') }; Reloj } })
        $t.add_LostKeyboardFocus({ param($s, $e) $v = $script:Activa; $n = [double]$v[$s.Tag]; $s.Text = $(if ($n -gt 0 -or ($v.cero -and $s.Tag -eq 'enganche')) { Pesos $n } else { '' }); if ($v.fol -ne 'X') { Guarda $v }; $v._edita = $false; $v._limite = $(if (EngOk $v) { (Get-Date).AddSeconds($Seg) } else { $null }); Reloj })
      }
      if ($v.telm) {   # Fer 26-dic: SICAR lo trae cortado o vacio; o se completa aqui o sale una raya, nunca un numero malo
        (N 'TelP').Visibility = 'Visible'; $t = N 'Tel'; $t.Style = $script:W.FindResource('Caja'); $t.Text = [string]$v._tel; TelPinta
        $t.add_GotKeyboardFocus({ param($s, $e) $script:Activa._edita = $true; Reloj })
        $t.add_TextChanged({ param($s, $e) $v = $script:Activa; $v._tel = ([string]$s.Text -replace '\D', ''); $v.tel = Tel10 $v._tel; TelPinta; Reloj })
        $t.add_LostKeyboardFocus({ param($s, $e) $v = $script:Activa; if ($v.fol -ne 'X') { Guarda $v }; $v._edita = $false; $v._limite = $(if (EngOk $v) { (Get-Date).AddSeconds($Seg) } else { $null }); Reloj })
      }
      if (-not $v._limite -and (EngOk $v)) { $v._limite = (Get-Date).AddSeconds($Seg) }
      $si.add_Click({ $v = $script:Activa; $v._edita = $false; $v._pico = $true; Confirma $v; Pasa 'quien' })   # Fer 23-dic: al picar Si sale de inmediato; los 30 s son solo por si nadie pica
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
  }
  $script:PintaAt = Get-Date; if ($antes) { Mueve $antes }
  if ($cam) { $script:Libre = [DateTime]::UtcNow.AddSeconds(2); [void]$script:W.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, [Action]{ PintaYa }) }
}
# la misma tarjeta del menu Quejas del CRM: al picarla se abre
function Pincel($c) { return (New-Object Windows.Media.BrushConverter).ConvertFromString($c) }
function Tx($t, $tam, $col, [bool]$negra, $arriba) { $x = New-Object Windows.Controls.TextBlock; $x.Text = [string]$t; $x.FontSize = $tam; $x.Foreground = Pincel $col; if ($negra) { $x.FontWeight = 'SemiBold' }; $x.TextWrapping = 'Wrap'; $x.Margin = New-Object Windows.Thickness 0, $arriba, 0, 0; return $x }
function Queja($f) {
  $v = $script:Activa; $q = [string]$f['k']; $c = New-Object Windows.Controls.Border; $c.Background = [Windows.Media.Brushes]::White; $c.BorderBrush = Pincel '#D9E0E5'; $c.BorderThickness = New-Object Windows.Thickness 1.5; $c.CornerRadius = New-Object Windows.CornerRadius 14; $c.Padding = New-Object Windows.Thickness 14, 11, 14, 12; $c.Margin = New-Object Windows.Thickness 0, 0, 4, 10
  $s = New-Object Windows.Controls.StackPanel; $c.Child = $s; $cab = New-Object Windows.Controls.Button; $cab.Style = $script:W.FindResource('Limpio'); $h = New-Object Windows.Controls.StackPanel; $cab.Content = $h; [void]$s.Children.Add($cab); [Windows.Automation.AutomationProperties]::SetName($cab, [string]$f['n'])
  [void]$h.Children.Add((Tx $f['m'] 12 '#65737E' $true 0)); [void]$h.Children.Add((Tx $f['n'] 15 '#17212B' $true 3))
  $w = New-Object Windows.Controls.WrapPanel; $w.Margin = New-Object Windows.Thickness 0, 7, 0, 0; [void]$h.Children.Add($w)
  foreach ($k in @($f['ch'])) { $b = New-Object Windows.Controls.Border; $b.CornerRadius = New-Object Windows.CornerRadius 9; $b.Padding = New-Object Windows.Thickness 9, 2, 9, 2; $b.Margin = New-Object Windows.Thickness 0, 0, 6, 0; $co = @('#EBEEED', '#65737E'); if ($k[1] -eq 'r') { $co = @('#FBE5E1', '#B74131') } elseif ($k[1] -eq 'g') { $co = @('#E3F1EA', '#20754D') }; $b.Background = Pincel $co[0]; $b.Child = Tx $k[0] 12 $co[1] $true 0; [void]$w.Children.Add($b) }
  $d = New-Object Windows.Controls.StackPanel; $d.Margin = New-Object Windows.Thickness 0, 11, 0, 0; [void]$s.Children.Add($d); $d.Visibility = $(if ($v.op -and $v.op[$q]) { 'Visible' } else { 'Collapsed' })
  $ra = New-Object Windows.Controls.Border; $ra.Height = 1; $ra.Background = Pincel '#E0E5E3'; [void]$d.Children.Add($ra)
  if ($f['x']) { [void]$d.Children.Add((Tx $f['x'] 15 '#17212B' $false 10)) }
  foreach ($k in @($f['d'])) { if ($k) { [void]$d.Children.Add((Tx ([string]$k[0]).ToUpper() 11.5 '#65737E' $true 9)); [void]$d.Children.Add((Tx $k[1] 14 '#17212B' $false 1)) } }
  if ($f['tel']) { $b = New-Object Windows.Controls.Button; $b.Style = $script:W.FindResource('Verde'); $b.Content = 'WhatsApp al cliente'; $b.Margin = New-Object Windows.Thickness 0, 12, 0, 0; $b.Tag = [string]$f['tel']; $b.add_Click({ param($s, $e) PendWa ([string]$s.Tag) }); [void]$d.Children.Add($b) }
  foreach ($k in @($f['c'])) { if ($k) { [void]$d.Children.Add((Tx $k[0] 11.5 '#65737E' $true 10)); [void]$d.Children.Add((Tx $k[1] 14 '#17212B' $false 1)) } }
  $g = New-Object Windows.Controls.Grid; $g.Margin = New-Object Windows.Thickness 0, 12, 0, 0; $tb = New-Object Windows.Controls.TextBox; $tb.Style = $script:W.FindResource('Caja'); $tb.FontSize = 15; $tb.FontWeight = 'Normal'; $tb.Height = 44; $tb.MaxLength = 900; [Windows.Automation.AutomationProperties]::SetName($tb, 'Comentario')
  $ph = Tx 'Comentario' 15 '#93A1AB' $false 0; $ph.VerticalAlignment = 'Center'; $ph.Margin = New-Object Windows.Thickness 14, 0, 0, 0; $ph.IsHitTestVisible = $false; $tb.Tag = $ph; $tb.add_TextChanged({ param($s, $e) $s.Tag.Visibility = $(if ($s.Text) { 'Collapsed' } else { 'Visible' }); [void](PendToca) }); [void]$g.Children.Add($tb); [void]$g.Children.Add($ph); [void]$d.Children.Add($g)
  $u = New-Object Windows.Controls.Primitives.UniformGrid; $u.Columns = 2; $u.Margin = New-Object Windows.Thickness -4, 8, -4, 0; [void]$d.Children.Add($u)
  $b1 = New-Object Windows.Controls.Button; $b1.Style = $script:W.FindResource('Opcion'); $b1.Content = 'Comentar'; $b2 = New-Object Windows.Controls.Button; $b2.Style = $script:W.FindResource('Verde'); $b2.Content = 'Queja resuelta'; foreach ($b in $b1, $b2) { $b.Height = 42; $b.FontSize = 14; $b.Margin = New-Object Windows.Thickness 4, 0, 4, 0; $b.Tag = @{ f = $f; t = $tb }; [void]$u.Children.Add($b) }
  $b1.add_Click({ param($s, $e) if ($s.Tag.t.Text.Trim()) { $s.IsEnabled = $false; PendComenta $s.Tag.f $s.Tag.t.Text } else { [void]$s.Tag.t.Focus() } })
  $b2.add_Click({ param($s, $e) $q = [string]$s.Tag.f['k']; PendManda (PendToca) 'qj' $q @{ op = 'pnd_qres'; k = $q; com = $s.Tag.t.Text.Trim() } })
  $cab.Tag = @{ d = $d; q = $q }; $cab.add_Click({ param($s, $e) $v = PendToca; $a = $s.Tag.d.Visibility -ne 'Visible'; $s.Tag.d.Visibility = $(if ($a) { 'Visible' } else { 'Collapsed' }); $v.op[$s.Tag.q] = $a; if ($a) { $s.Tag.d.UpdateLayout(); $s.Tag.d.BringIntoView() } })
  return $c
}
# ---------- factura a mano: la pagina se abre en el navegador de siempre; el dato que piquen se pega donde este el cursor de esa pagina ----------
if (-not ('NmG' -as [type])) { Add-Type -TypeDefinition @'
using System;using System.Runtime.InteropServices;
public static class NmG{
 [DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();[DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);[DllImport("user32.dll")]static extern bool SetForegroundWindow(IntPtr h);[DllImport("user32.dll")]static extern bool AttachThreadInput(uint a,uint b,bool f);[DllImport("kernel32.dll")]static extern uint GetCurrentThreadId();[DllImport("user32.dll")]static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")]static extern void keybd_event(byte k,byte s,uint f,UIntPtr x);
 public static IntPtr Pag=IntPtr.Zero;
 static bool Nav(IntPtr h){uint p;GetWindowThreadProcessId(h,out p);try{var n=System.Diagnostics.Process.GetProcessById((int)p).ProcessName.ToLower();return Array.IndexOf(new[]{"chrome","msedge","firefox","brave","opera"},n)>=0;}catch{return false;}}
 public static void Ve(){var h=GetForegroundWindow();if(h!=IntPtr.Zero&&h!=Pag&&Nav(h))Pag=h;}
 public static bool Va(){if(Pag==IntPtr.Zero||!IsWindow(Pag))return false;uint x;var f=GetForegroundWindow();if(f==Pag)return true;var a=GetWindowThreadProcessId(f,out x);var y=GetCurrentThreadId();AttachThreadInput(y,a,true);SetForegroundWindow(Pag);AttachThreadInput(y,a,false);for(int i=0;i<15&&GetForegroundWindow()!=Pag;i++)System.Threading.Thread.Sleep(20);return GetForegroundWindow()==Pag;}
 static void T(byte k,bool b){keybd_event(k,0,b?0u:2u,UIntPtr.Zero);}
 public static void Pega(){T(17,true);T(65,true);T(65,false);T(86,true);T(86,false);T(17,false);}
}
'@ }
function GuiaAbre($v) { $u = [string]$v.g.u; if ($u -notmatch '^https?://[^\s"''<>|^`]{4,300}$') { return }; foreach ($n in '', 'chrome.exe', 'msedge.exe') { try { if ($n) { Start-Process $n $u } else { Start-Process $u }; Log 'factura: se abrio la pagina'; return } catch { Log "factura: no se abrio la pagina ($($_.Exception.Message))" } } }
function GuiaPega($x) {
  $ok = $false; for ($i = 0; $i -lt 6 -and -not $ok; $i++) { try { [Windows.Clipboard]::SetText($x); $ok = $true } catch { Start-Sleep -Milliseconds 90 } }; if (-not $ok) { return }
  if ([NmG]::Va()) { Start-Sleep -Milliseconds 90; [NmG]::Pega(); Log 'factura: dato pegado' } else { Log 'factura: dato copiado (no se vio la pagina)' }
}
$script:GuH = 0.0
function GuiaOrilla { $a = [Windows.SystemParameters]::WorkArea; if (-not $script:GuH) { $script:GuH = $script:W.Height }; $script:W.Height = $a.Height; $script:W.Left = $a.Right - $script:W.Width; $script:W.Top = $a.Top + ($a.Height - $script:W.Height) / 2 }   # deja ver la pagina
function GuiaCentra { if (-not $script:GuH) { return }; $a = [Windows.SystemParameters]::WorkArea; $script:W.Height = $script:GuH; $script:GuH = 0.0; $script:W.Left = $a.Left + ($a.Width - $script:W.Width) / 2; $script:W.Top = $a.Top + ($a.Height - $script:W.Height) / 2 }
function Responde($a, $x) { if ($a -notmatch '^[a-z\-]{3,30}\.json$') { return }; if ($a -eq 'energia-resp.json') { EnergiaPide $x; return }; if ($a -eq 'alto-resp.json') { AltoPide $x; return }; [IO.File]::WriteAllText((Join-Path $Aqui $a), (@{ x = $x } | ConvertTo-Json -Compress), $Utf8); Log "$($a -replace '(-resp)?\.json$', ''): $x" }
function Contesta($x) { [IO.File]::WriteAllText((Join-Path $Aqui 'compra-resp.json'), (@{ x = $x } | ConvertTo-Json -Compress), $Utf8); Log "compra: contestaron $($x.Substring(0, 2))"; Pasa 'fin' }
function Curva($de, $a, $ms) { $n = New-Object Windows.Media.Animation.DoubleAnimation $de, $a, (New-Object Windows.Duration ([TimeSpan]::FromMilliseconds($ms))); $n.FillBehavior = 'Stop'; $n.EasingFunction = $script:Suave; return $n }
$script:Suave = New-Object Windows.Media.Animation.CubicEase; $script:Suave.EasingMode = 'EaseOut'
function Mueve($antes) {   # la tarjeta cambia de alto y lo nuevo entra suave, sin brincos
  $pl = $script:W.FindName('Placa'); $cu = $script:W.FindName('Cuerpo'); $op = [Windows.UIElement]::OpacityProperty
  if (-not $antes) { $pl.BeginAnimation($op, (Curva 0 1 160)); return }
  $al = [Windows.FrameworkElement]::HeightProperty; $pl.BeginAnimation($al, $null); $pl.UpdateLayout(); $n = $pl.ActualHeight
  if ([math]::Abs($n - $antes) -gt 1) { $pl.BeginAnimation($al, (Curva $antes $n 200)) }
  $cu.BeginAnimation($op, (Curva 0 1 180)); $script:W.FindName('Mueve').BeginAnimation([Windows.Media.TranslateTransform]::XProperty, (Curva 18 0 200))
}
function TelPinta { $v = $script:Activa; $n = ([string]$v._tel).Length; $x = N 'TelT'; if ($v.tel) { $x.Text = 'Teléfono del cliente'; $x.Foreground = Pincel '#55626D' } else { $x.Text = $(if ($n) { "Van $n de 10 dígitos" } else { 'Falta el teléfono del cliente' }); $x.Foreground = Pincel '#B4321F' } }
function Reloj {
  $v = $script:Activa; if (-not $v -or $v.paso -ne 'datos') { return }
  $ok = ((EngOk $v) -and ($v.tel -or -not $v._tel)); $r = [double]$Seg; $anda = [bool]($v._limite -and -not $v._edita)
  if ($anda) { $r = [math]::Max(0.0, ($v._limite - (Get-Date)).TotalSeconds) }
  $t = [string][int][math]::Ceiling($r); $x = N 'Segundos'; if ($x.Text -ne $t) { $x.Text = $t }
  $f = ($v.precio -gt 0 -and -not $v.enganche -and -not $v.cero); $e = N 'EngT'; $e.Text = $(if ($f) { 'Enganche (0 si no dio)' } else { 'Enganche real' }); $e.Foreground = Pincel $(if ($f) { '#B4321F' } else { '#55626D' })
  $h = "$anda|$ok|$(if ($anda) { $v._limite.Ticks })"; if ($script:C.reloj -eq $h) { return }; $script:C.reloj = $h
  # el aro lo mueve Windows solo, cuadro por cuadro; aqui nada mas se le dice cuando empieza y cuando termina
  $largo = [math]::PI * 42 / 4; $aro = N 'Aro'; $pr = [Windows.Shapes.Shape]::StrokeDashOffsetProperty
  $aro.StrokeDashArray = New-Object Windows.Media.DoubleCollection (, [double[]]@($largo, 200)); $aro.BeginAnimation($pr, $null); $aro.StrokeDashOffset = 0
  if ($anda -and $r -gt 0) { $a = New-Object Windows.Media.Animation.DoubleAnimation ($largo * (1 - $r / $Seg)), $largo, (New-Object Windows.Duration ([TimeSpan]::FromSeconds($r))); [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, 30); $aro.BeginAnimation($pr, $a) }
  (N 'Reloj').Opacity = $(if ($v._edita -or -not $ok) { 0.35 } else { 1 })
  (N 'Si').IsEnabled = $ok
}
function Pasa($p) {   # primero se ve el cambio y luego se guarda en disco
  $cr = [Diagnostics.Stopwatch]::StartNew(); $v = $script:Activa; $v.paso = $p; Turno; if ($cr.ElapsedMilliseconds -gt 200) { Log "cambio lento a ${p}: $($cr.ElapsedMilliseconds) ms" }; [void]$script:Pend.Add($v)
  [void]$script:W.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, [Action]{ GuardaPend })
}
$script:Pend = New-Object Collections.ArrayList
function GuardaPend { foreach ($v in @($script:Pend)) { $script:Pend.Remove($v); try { Guarda $v } catch { Log "no se guardo $($v.fol): $($_.Exception.Message)" } } }
function Elige($t) {
  if (-not $t) { return }
  $v = $script:Activa
  if ($v.paso -eq 'quien') { $v.vend = $t; Log "venta $($v.fol): pican a $t, $([int]((Get-Date) - $script:PintaAt).TotalMilliseconds) ms despues de salir los nombres"; Pasa 'donde'; return }
  $v.orig = $t; $v.quienAt = (Get-Date).ToString('s'); $v._sig = Get-Date; Log "venta $($v.fol): de $($v.vend), llego por $($v.orig)"
  if (-not $v.prueba) { MandaQuien $v }
  Pasa 'espera'; Trabaja $v
}
function Regresa { $v = $script:Activa; if ($v.paso -eq 'donde') { Pasa 'quien' } elseif ($v.paso -eq 'quien') { $v._limite = $null; Pasa 'datos' } elseif ($v.paso -eq 'pendl') { $v.pk = ''; $v.creada = (Get-Date).ToString('s'); Pasa 'pend' } }
# lo que se confirmo; si regresan y cambian algo, se vuelve a mandar y el CRM rehace las hojas
function Confirma($v) {
  $h = Conf $v; if ($v.conf -eq $h) { $v._limite = $null; return }
  if ($v.conf) { Log "venta $($v.fol): corrigieron los datos" }; $v.paquete = 'no'; $v._limite = Get-Date
}
# una venta a la vez: la mas vieja que tenga algo que preguntar
# (Fer 29-dic: «sicar sigue sin poderse controlar») mientras Claude captura en SICAR, lo que puede esperar no le quita el frente: le frenaba los clics. Una venta y lo que pida la misma compra si salen
$ClS = Join-Path $Aqui 'claude-sicar.txt'; $script:ClA = [datetime]::MinValue; $script:ClV = $false
function ClaudeEnSicar { if ((Get-Date) -ge $script:ClA) { $script:ClA = (Get-Date).AddSeconds(1); $x = $false; try { $x = (Test-Path $ClS) -and ((Get-Date) - (Get-Item $ClS).LastWriteTime).TotalMinutes -lt 15 } catch {}; if ($x -ne $script:ClV) { $script:ClV = $x; Log "Claude en SICAR: $(if ($x) { 'los cuadros esperan' } else { 'ya acabo' })" } }; return $script:ClV }
function Turno {
  $cs = ClaudeEnSicar; $a = $null; foreach ($g in @('verde', 'datos', 'donde', 'quien'), @('aviso', 'voy', 'guia', 'otra'), @('pend', 'pendl')) { foreach ($v in $script:Ventas) { if ($g -contains $v.paso -and -not ($cs -and (@('otra', 'pend', 'pendl') -contains $v.paso -or ($v.paso -eq 'guia' -and -not $v.gAb)))) { $a = $v; break } }; if ($a) { break } }   # una venta siempre va primero
  foreach ($v in @($script:Ventas)) { if ($v.paso -eq 'fin' -and $v.paquete -eq 'si' -and $v.verde -ne 'pedida' -and @('si', 'no') -contains $v.quien) { $script:Ventas.Remove($v) } }
  if (-not $a) { $script:Activa = $null; $script:PasoV = ''; if ($script:W.IsVisible) { $script:W.Hide() }; return }
  if ($script:Activa -ne $a -or $script:PasoV -ne $a.paso) { $script:Activa = $a; Pinta }
  if (-not $script:W.IsVisible) { GuiaCentra; $script:W.Topmost = $true; $script:W.FindName('Placa').Opacity = 1; $script:W.Show(); Mueve 0; [void]$script:W.Activate(); Log "cuadro abierto ($($a.paso))" }
}
# late 10 veces por segundo: mueve los segundos y anota si el cuadro se llego a trabar
$script:Late = $null
function Latido {
  $a = Get-Date; if ($script:PasoV -eq 'guia') { [NmG]::Ve() }
  if ($script:W.IsVisible) { if ($script:Late) { $ms = [int]($a - $script:Late).TotalMilliseconds; if ($ms -gt 350) { Log "se trabo $ms ms ($($script:PasoV))" } }; Reloj; $script:Late = $a } else { $script:Late = $null }
}
function Respira($ms) {   # deja que Windows dibuje durante un momento
  $f = New-Object Windows.Threading.DispatcherFrame; $q = New-Object Windows.Threading.DispatcherTimer; $q.Interval = [TimeSpan]::FromMilliseconds($ms)
  $q.Tag = $f; $q.add_Tick({ param($s, $e) $s.Stop(); $s.Tag.Continue = $false }); $q.Start(); [Windows.Threading.Dispatcher]::PushFrame($f)
}
function Calienta {   # la primera vez todo es lento: al prender se recorre completo fuera de la pantalla
  $w = $script:W; $w.Left = -20000; $w.Top = 0; $w.ShowActivated = $false; $w.ShowInTaskbar = $false
  $v = [ordered]@{ fol = 'X'; precio = 1.0; enganche = 1.0; prueba = $true; paquete = 'no'; paso = 'verde'; _limite = $null; _edita = $false }
  try {
    if (-not $Vend) { Fondo $Imprime @{ calienta = $true; base = $Base } { param($r, $e) } }   # busca la impresora desde ahorita
    if (-not $Vend) { Fondo $Grande '' { param($r, $e) } }   # deja listo lo que agranda Excel
    $script:Activa = $v; Pinta; $w.Show(); Mueve 0; Respira 250
    $v.pd = $PendEj; $v.pk = 'qj'; $v.pq = @{}; $v.op = @{ e1 = $true }; $v.rollo = 0.0; foreach ($p in $(if ($Vend) { @('pend', 'pendl') } else { @('datos', 'quien', 'donde', 'pend', 'pendl') })) { $v.paso = $p; Pinta; if ($p -eq 'datos') { Reloj; $c = N 'Precio'; [void]$c.Focus(); [void](N 'Si').Focus() } elseif ($p -eq 'quien') { (N 'Otro').Visibility = 'Visible'; [void](N 'Texto').Focus() }; Respira 250 }
    $fin = (Get-Date).AddSeconds(12); while ($script:Fondo.Count -and (Get-Date) -lt $fin) { Respira 150; RevisaFondo }
  } finally {
    $w.Hide(); $w.FindName('Cuerpo').Content = $null; $script:Activa = $null; $script:PasoV = ''; $script:C = @{}; $script:PintaAt = [datetime]::MinValue
    $w.ShowActivated = $true; $w.ShowInTaskbar = $true
    $a = [Windows.SystemParameters]::WorkArea; $w.Left = $a.Left + ($a.Width - $w.Width) / 2; $w.Top = $a.Top + ($a.Height - $w.Height) / 2
  }
}
$script:AgM = 0
function AgenteVive {   # el agente cuida a los cuadros y los cuadros cuidan al agente: si lleva 12 min sin dar senales (tres vueltas seguidas), se vuelve a prender
  $v = Join-Path $Base 'vivo.txt'; $a = Join-Path $Base 'agente.ps1'; if (-not (Test-Path $a)) { return }
  $hay = $true; try { ([Threading.Mutex]::OpenExisting('Local\' + (Split-Path -Leaf $Base))).Dispose() } catch { $hay = $_.Exception.GetBaseException() -isnot [Threading.WaitHandleCannotBeOpenedException] }
  if (-not $hay) { if (++$script:AgF -ge 2) { $script:AgF = 0; Log 'el agente se apago: se vuelve a prender'; Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $a + '"')) -WindowStyle Hidden }; return }; $script:AgF = 0
  if (-not (Test-Path $v)) { return }
  if (((Get-Date) - (Get-Item $v).LastWriteTime).TotalMinutes -lt 12) { $script:AgM = 0; return }
  if (++$script:AgM -lt 3) { return }; $script:AgM = 0; Log 'el agente no da senales: se vuelve a prender'
  Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $a + '"')) -WindowStyle Hidden
}
function Adios($x) {   # Windows avisa un instante antes de apagarse o dormirse: se lo dice al CRM para distinguirlo de una falla de internet
  Log "la compu se va: $x"
  try {
    $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = @{ op = 'pnd_luz'; impr = [string]$Cfg.tok; pc = $env:COMPUTERNAME; ev = @(@{ k = 'adios'; q = $x; a = (Get-Date).ToString('yyyy-MM-dd HH:mm'); b = '' }) } } | ConvertTo-Json -Compress -Depth 5))
    $q = [Net.WebRequest]::Create([string]$Url); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 2500; $q.ContentLength = $b.Length; $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close(); $q.GetResponse().Close()
  } catch {}
}
$script:AvisaAt = [datetime]::MinValue; $script:CrmListo = $false   # sin el CRM listo no se abre ningun cuadro real
function Avisa {   # cada 10 min; si esta compu se apaga, el CRM deja de esperar y arma las ventas solo, como antes
  if ($Cfg.prueba -or -not $Cfg.tok -or (Get-Date) -lt $script:AvisaAt -or -not ($Datos -and (@($Datos.activas) -contains $Suc))) { return }
  $script:AvisaAt = (Get-Date).AddMinutes(10); Crm @{ op = 'vta_on' } { param($r, $e) if ($r -and $r.ok -and $r.vta) { if (-not $script:CrmListo) { Log 'el CRM ya recibe los cuadros' }; $script:CrmListo = $true } else { $script:AvisaAt = (Get-Date).AddMinutes(1); Log "vta_on: $e $($r.err)" } }
}
# ---------- boton del CRM en la barra de tareas ----------
# Windows no deja que un programa ancle iconos: es una ventana siempre minimizada; al picarla abre el CRM y se vuelve a minimizar
$UrlCrm = 'https://fernandoabrego2020-pixel.github.io/crm-nm/'
if (-not ('NmB' -as [type])) { Add-Type -TypeDefinition @'
using System;using System.Text;using System.Runtime.InteropServices;
public static class NmB{
 [StructLayout(LayoutKind.Sequential,Pack=4)]struct K{public Guid g;public uint i;}
 [StructLayout(LayoutKind.Explicit)]struct V{[FieldOffset(0)]public ushort t;[FieldOffset(8)]public IntPtr p;[FieldOffset(16)]public IntPtr q;}
 [ComImport,Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]interface S{int C(out uint n);int A(uint i,out K k);int G(ref K k,out V v);[PreserveSig]int P(ref K k,ref V v);[PreserveSig]int M();}
 [DllImport("shell32.dll")]static extern int SHGetPropertyStoreForWindow(IntPtr h,ref Guid i,out S s);
 delegate bool E(IntPtr h,IntPtr l);[DllImport("user32.dll")]static extern bool EnumWindows(E e,IntPtr l);[DllImport("user32.dll")]static extern bool IsWindowVisible(IntPtr h);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")]static extern bool IsIconic(IntPtr h);[DllImport("user32.dll")]static extern bool ShowWindowAsync(IntPtr h,int n);[DllImport("user32.dll")]static extern bool SetForegroundWindow(IntPtr h);
 public static void Id(IntPtr h,string id,string cmd,string ico,string nom){var g=typeof(S).GUID;S s;if(SHGetPropertyStoreForWindow(h,ref g,out s)!=0)return;var a=new[]{cmd,ico,nom,id};uint n=2;foreach(var x in a){var k=new K{g=new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"),i=n++};var v=new V{t=31,p=Marshal.StringToCoTaskMemUni(x)};s.P(ref k,ref v);Marshal.FreeCoTaskMem(v.p);}s.M();}
 public static IntPtr Busca(string t,bool app){IntPtr r=IntPtr.Zero;EnumWindows((h,l)=>{if(!IsWindowVisible(h))return true;var c=new StringBuilder(99);GetClassName(h,c,99);if(c.ToString()!="Chrome_WidgetWin_1")return true;var s=new StringBuilder(300);GetWindowText(h,s,300);var x=s.ToString();if(!x.StartsWith(t)||(app&&(x.EndsWith("Google Chrome")||x.EndsWith("Edge"))))return true;r=h;return false;},IntPtr.Zero);return r;}
 [DllImport("user32.dll")]static extern uint GetDpiForSystem();[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern IntPtr LoadImage(IntPtr i,string n,uint t,int x,int y,uint f);[DllImport("user32.dll")]static extern IntPtr SendMessageTimeout(IntPtr h,uint m,IntPtr w,IntPtr l,uint f,uint ms,out IntPtr r);
 static IntPtr I0,I1;public static int Lado;public static bool Icono(IntPtr h,string ico){if(I1==IntPtr.Zero){int d=96;try{d=(int)GetDpiForSystem();}catch{}Lado=24*d/96;I1=LoadImage(IntPtr.Zero,ico,1,Lado,Lado,16);I0=LoadImage(IntPtr.Zero,ico,1,16*d/96,16*d/96,16);}if(h==IntPtr.Zero||I1==IntPtr.Zero)return false;IntPtr r;SendMessageTimeout(h,0x7F,(IntPtr)1,IntPtr.Zero,2,300,out r);if(r==I1)return false;SendMessageTimeout(h,0x80,(IntPtr)1,I1,2,300,out r);SendMessageTimeout(h,0x80,IntPtr.Zero,I0,2,300,out r);return true;}
 [DllImport("user32.dll")]static extern bool IsWindow(IntPtr h);[DllImport("user32.dll")]static extern int GetSystemMetrics(int n);public static bool Hay(IntPtr h){return IsWindow(h)&&IsWindowVisible(h);}public static bool Apaga(){return GetSystemMetrics(0x2000)!=0;}
 [DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();
 static System.Collections.Generic.HashSet<IntPtr> Nav(){var r=new System.Collections.Generic.HashSet<IntPtr>();EnumWindows((h,l)=>{if(IsWindowVisible(h)){var c=new StringBuilder(99);GetClassName(h,c,99);if(c.ToString()=="Chrome_WidgetWin_1")r.Add(h);}return true;},IntPtr.Zero);return r;}
 [DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);[DllImport("user32.dll")]static extern bool AttachThreadInput(uint a,uint b,bool f);[DllImport("kernel32.dll")]static extern uint GetCurrentThreadId();
 static void Vuelve(IntPtr g,IntPtr f){uint x;var y=GetCurrentThreadId();var a=g==IntPtr.Zero?0:GetWindowThreadProcessId(g,out x);var b=GetWindowThreadProcessId(f,out x);if(a!=0&&a!=y)AttachThreadInput(y,a,true);if(b!=0&&b!=y&&b!=a)AttachThreadInput(y,b,true);SetForegroundWindow(f);if(b!=0&&b!=y&&b!=a)AttachThreadInput(y,b,false);if(a!=0&&a!=y)AttachThreadInput(y,a,false);}   // regresa el teclado a donde estaban
 public static void Abajo(string exe,string arg,string[] tit){   // lo abre minimizado en la barra: la ventana nueva se baja en cuanto nace y se regresa al frente lo que estaba
  var f=GetForegroundWindow();var ya=Nav();var i=new System.Diagnostics.ProcessStartInfo(exe,arg);i.UseShellExecute=true;i.WindowStyle=System.Diagnostics.ProcessWindowStyle.Minimized;System.Diagnostics.Process.Start(i);
  var t=new System.Threading.Thread(()=>{try{var z=DateTime.UtcNow.AddSeconds(30);DateTime? v=null;while(DateTime.UtcNow<z&&(v==null||(DateTime.UtcNow-v.Value).TotalSeconds<6)){foreach(var h in Nav()){if(ya.Contains(h))continue;var s=new StringBuilder(300);GetWindowText(h,s,300);var x=s.ToString();bool es=false;foreach(var q in tit)if(x.StartsWith(q))es=true;if(!es)continue;if(!IsIconic(h)&&(v==null||(DateTime.UtcNow-v.Value).TotalSeconds<2))ShowWindowAsync(h,7);if(v==null)v=DateTime.UtcNow;}if(v!=null&&f!=IntPtr.Zero&&IsWindow(f)&&IsWindowVisible(f)&&!IsIconic(f)){var g=GetForegroundWindow();if(g!=f&&(g==IntPtr.Zero||IsIconic(g)))Vuelve(g,f);}System.Threading.Thread.Sleep(8);}}catch{}});t.IsBackground=true;t.Priority=System.Threading.ThreadPriority.AboveNormal;t.Start();}
 public static bool Frente(string t){var r=Busca(t,true);if(r==IntPtr.Zero)r=Busca(t,false);if(r==IntPtr.Zero)return false;if(IsIconic(r))ShowWindowAsync(r,9);SetForegroundWindow(r);return true;}
}
'@ }
function ExeCrm {   # el navegador de siempre: ahi ya esta la sesion del CRM
  $id = ''; try { $id = [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice').ProgId } catch {}
  $n = $(if ($id -match 'Edge') { 'msedge.exe' } elseif (-not $id -or $id -match 'Chrome') { 'chrome.exe' } else { '' })
  if ($n) { foreach ($k in 'HKCU:', 'HKLM:') { try { $x = [string](Get-ItemProperty "$k\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$n").'(default)'; if ($x -and (Test-Path $x)) { return $x } } catch {} } }
  return ''
}
function AbreCrm {
  if ([NmB]::Frente('CRM Novamotos')) { Log 'CRM: al frente'; return }   # ya estaba abierto
  try { [IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'novamotos-crm.txt'), (Get-Date).ToString('s')) } catch {}
  $x = ExeCrm; if ($x) { Start-Process $x -ArgumentList @("--app=$UrlCrm") } else { Start-Process $UrlCrm }; Log 'CRM: abierto'
}
function IconoCrm {   # el CRM como app en el escritorio: su propia ventana, sin barra de direcciones; es la misma pagina y la misma sesion
  $lk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'CRM Novamotos.lnk'; $x = ExeCrm; if (-not $x) { return }; $ar = "--app=$UrlCrm"
  $l = (New-Object -ComObject WScript.Shell).CreateShortcut($lk); if ($l.TargetPath -eq $x -and $l.Arguments -eq $ar) { return }
  $l.TargetPath = $x; $l.Arguments = $ar; $l.WorkingDirectory = Split-Path $x; $l.IconLocation = (Join-Path $Aqui 'crm.ico'); $l.Description = 'CRM Novamotos'; $l.Save(); Log 'CRM: icono en el escritorio'
}
# con el CRM abierto ya sale su propio icono en la barra: el nuestro se esconde y vuelve al cerrarlo
$script:CrmH = [IntPtr]::Zero
function BarraVe { $hc = [NmB]::Busca('CRM Novamotos', $true); if ($script:Ancla -and $hc -ne [IntPtr]::Zero -and $hc -ne $script:CrmH) { $script:CrmH = $hc; [NmB]::Id($hc, 'Novamotos.CRM', "explorer.exe `"$UrlCrm`"", (Join-Path $Aqui 'crm.ico'), 'CRM Novamotos'); Log 'CRM: junto a su icono de la barra' }
  if (-not $script:BarraV) { if ($hc -ne [IntPtr]::Zero) { [void][NmB]::Icono($hc, (Join-Path $Aqui 'crm.ico')) }; return }; $ab = $hc -ne [IntPtr]::Zero; if ([NmB]::Icono($(if ($ab) { $hc } else { $script:BarraH }), (Join-Path $Aqui 'crm.ico')) -and $ab) { Log "CRM: icono nitido ($([NmB]::Lado))" }   # del tamano exacto de la barra: si Windows lo encoge, sale borroso
  if ($ab -eq $script:BarraV.IsVisible) { if ($ab) { $script:BarraV.Hide() } else { $script:BarraV.WindowState = 'Minimized'; $script:BarraV.Show() } } }
function Barra {
  $b = New-Object Windows.Window; $b.Title = 'CRM Novamotos'; $b.WindowStyle = 'None'; $b.ResizeMode = 'CanMinimize'; $b.AllowsTransparency = $true; $b.Background = [Windows.Media.Brushes]::Transparent
  $b.Width = 1; $b.Height = 1; $b.Left = -20000; $b.Top = 0; $b.ShowActivated = $false; $b.ShowInTaskbar = $true; $b.WindowState = 'Minimized'
  $ic = Join-Path $Aqui 'crm.png'; if (Test-Path $ic) { $im = New-Object Windows.Media.Imaging.BitmapImage; $im.BeginInit(); $im.CacheOption = 'OnLoad'; $im.UriSource = New-Object Uri $ic; $im.EndInit(); $b.Icon = $im }
  $b.add_SourceInitialized({ param($s, $e) try { $script:BarraH = (New-Object Windows.Interop.WindowInteropHelper $s).Handle; [NmB]::Id($script:BarraH, 'Novamotos.CRM', "explorer.exe `"$UrlCrm`"", (Join-Path $Aqui 'crm.ico'), 'CRM Novamotos') } catch { Log "barra: $($_.Exception.Message)" } })
  $b.add_StateChanged({ param($s, $e) if ($s.WindowState -ne 'Minimized') { $s.WindowState = 'Minimized'; $script:BarraAt = (Get-Date).AddSeconds(4); try { AbreCrm } catch { Log "CRM: $($_.Exception.Message)" } } })
  $b.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true; $s.WindowState = 'Minimized' } })
  $b.Show(); $script:BarraV = $b; Log 'boton del CRM en la barra'
}
# si cierran la app del CRM se vuelve a abrir sola (Fer 24-dic: «si detecta que se cerró la app del crm la reabra por default»)
# Fer 28-dic: «el crm si se debe abrir si está cerrado pero no en frente de la pantalla porque interrumpe el trabajo, solo que se abra sin salir en la pantalla hasta que alguien pique el botón del crm». Se abre minimizada. En oficinas no se abre sola (Sergio lo pidio). Tope de 10 al dia, y si 2 veces seguidas no se ve que haya abierto, ya no insiste ese dia (crm-abri.txt)
$CrmD = Join-Path $Aqui 'crm-abri.txt'
$CrmF = Join-Path $env:LOCALAPPDATA 'novamotos-crm.txt'; $script:CrmV = [IntPtr]::Zero; $script:CrmNo = $null; $script:CrmFa = 0; $script:CrmAt = [datetime]::MinValue; $CrmX = Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'   # con este archivo no la abre
function CrmVive {
  if ([IO.File]::Exists($CrmX) -or [IO.File]::Exists((Join-Path $Base 'oficina.txt'))) { $script:CrmNo = $null; return }
  $h = [NmB]::Busca('CRM Novamotos', $true); if ($h -eq [IntPtr]::Zero) { $h = [NmB]::Busca('fernandoabrego2020-pixel.github.io', $true) }; if ($h -ne [IntPtr]::Zero) { $script:CrmV = $h; $script:CrmFa = 0 }   # mientras carga, el titulo es la direccion
  if ($script:CrmV -ne [IntPtr]::Zero -and [NmB]::Hay($script:CrmV)) { $script:CrmNo = $null; return }
  $a = Get-Date; if (-not $script:CrmNo) { $script:CrmNo = $a; return }; if (($a - $script:CrmNo).TotalSeconds -lt 5 -or ($script:Activa -and $script:Activa.paso -notlike 'pend*' -and $script:W.IsVisible) -or [NmB]::Apaga() -or [Environment]::HasShutdownStarted) { return }   # con un cuadro de venta abierto no estorba
  $x = ExeCrm; if (-not $x) { return }; $ho = $a.ToString('yyyy-MM-dd'); $ve = 0; if ([IO.File]::Exists($CrmD)) { $z = [IO.File]::ReadAllText($CrmD).Split('|'); if ($z[0] -eq $ho -and $z.Count -gt 1) { $ve = [int]$z[1] } }; if ($ve -ge 10 -or $script:CrmFa -ge 2 -or $a -lt $script:CrmAt) { return }
  if ([IO.File]::Exists($CrmF) -and [math]::Abs(($a - [IO.File]::GetLastWriteTime($CrmF)).TotalSeconds) -lt 40) { return }; [IO.File]::WriteAllText($CrmF, $a.ToString('s'))   # si hay dos programas en la misma compu, solo uno la abre
  [IO.File]::WriteAllText($CrmD, "$ho|$($ve + 1)"); $script:CrmNo = $a; $script:CrmFa++; $script:CrmAt = $a.AddSeconds(60); [NmB]::Abajo($x, "--app=$UrlCrm", [string[]]@('CRM Novamotos', 'fernandoabrego2020-pixel.github.io')); Log 'CRM: estaba cerrado, se abrio minimizado'
}
# videos y fotos del CRM a WhatsApp (Fer 24-dic: «sería bueno que se copie en el portapapeles y me permita enviarlo por wats»)
# una pagina no puede copiar un video: el CRM lo baja como «wats-<grupo>-<1>de<n>-<moto>.mp4», aqui se guarda aparte, se copia como archivo y se pone WhatsApp al frente
$WatD = Join-Path $Base 'wats'; $script:WatAt = [datetime]::MinValue; $script:WatDe = ''; $script:WatYa = ''
function Bajadas { try { $k = [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders').'{374DE290-123F-4565-9164-39C4925E467B}'; if ($k) { $k = [Environment]::ExpandEnvironmentVariables($k); if ([IO.Directory]::Exists($k)) { return $k } } } catch {}; return (Join-Path $env:USERPROFILE 'Downloads') }
function WatsVe {
  if ((Get-Date) -lt $script:WatAt) { return }; $script:WatAt = (Get-Date).AddMilliseconds(900); if (-not $script:WatDe) { $script:WatDe = Bajadas }; if (-not [IO.Directory]::Exists($script:WatDe)) { return }
  $L = @([IO.Directory]::GetFiles($script:WatDe, 'wats-*') | Where-Object { [IO.Path]::GetFileName($_) -match '^wats-([a-z0-9]+)-(\d+)de(\d+)-.+\.(mp4|mov|jpg|png|webm|3gp)$' -and ((Get-Date) - [IO.File]::GetLastWriteTime($_)).TotalMinutes -lt 10 }); if (-not $L.Count) { return }
  foreach ($g in ($L | Group-Object { [regex]::Match([IO.Path]::GetFileName($_), '^wats-([a-z0-9]+)-').Groups[1].Value })) {
    $n = [int][regex]::Match([IO.Path]::GetFileName($g.Group[0]), '^wats-[a-z0-9]+-\d+de(\d+)-').Groups[1].Value; if ($g.Count -lt $n -or $script:WatYa -eq $g.Name) { continue }
    if ([IO.Directory]::Exists($WatD)) { Get-ChildItem $WatD -File | Where-Object { ((Get-Date) - $_.CreationTime).TotalHours -gt 12 } | Remove-Item -Force -ErrorAction SilentlyContinue } else { [void][IO.Directory]::CreateDirectory($WatD) }
    $c = New-Object Collections.Specialized.StringCollection
    foreach ($x in ($g.Group | Sort-Object)) { $y = Join-Path $WatD ([regex]::Replace([IO.Path]::GetFileName($x), '^wats-([a-z0-9]+)-(\d+)de\d+-(.+)(\.\w+)$', '$3-$1$2$4')); if ([IO.File]::Exists($y)) { [IO.File]::Delete($y) }; [IO.File]::Move($x, $y); [IO.File]::SetCreationTime($y, (Get-Date)); [void]$c.Add($y) }
    $script:WatYa = $g.Name; for ($i = 0; $i -lt 6; $i++) { try { [Windows.Clipboard]::SetFileDropList($c); break } catch { Start-Sleep -Milliseconds 120 } }
    if ($script:Activa -and $script:Activa.paso -like 'pend*') { $script:W.Topmost = $false }; Log "a WhatsApp: $($c.Count) copiado(s)"; Uso 'wat'; $a = @(Get-StartApps | Where-Object { $_.Name -eq 'WhatsApp' })[0]; if ($a) { Start-Process "shell:AppsFolder\$($a.AppID)" } else { Start-Process 'https://web.whatsapp.com/' }
  }
}
# burbuja azul con «?»: al cerrar Pendientes se hace chiquita; se pica para abrirlo y se puede arrastrar a otro lado
$BurF = Join-Path $Aqui 'burbuja.txt'
function Burbuja {
  $b = Xaml "<Window $NS Title=`"Pendientes`" WindowStyle=`"None`" AllowsTransparency=`"True`" Background=`"Transparent`" Topmost=`"True`" ResizeMode=`"NoResize`" ShowInTaskbar=`"False`" ShowActivated=`"False`" Width=`"64`" Height=`"64`" WindowStartupLocation=`"Manual`" FontFamily=`"$Letra`" UseLayoutRounding=`"True`"><Grid x:Name=`"G`" Cursor=`"Hand`" AutomationProperties.Name=`"Abrir Pendientes`" RenderTransformOrigin=`"0.5,0.5`"><Grid.RenderTransform><ScaleTransform x:Name=`"Z`"/></Grid.RenderTransform><Ellipse Width=`"60`" Height=`"60`" Fill=`"#0A0F1C26`" Margin=`"0,3,0,0`"/><Ellipse Width=`"55`" Height=`"55`" Fill=`"#160F1C26`" Margin=`"0,3,0,0`"/><Ellipse x:Name=`"C`" Width=`"50`" Height=`"50`" Fill=`"#1590CC`"/><TextBlock Text=`"?`" FontSize=`"29`" FontWeight=`"SemiBold`" Foreground=`"#FFFFFF`" HorizontalAlignment=`"Center`" VerticalAlignment=`"Center`"/></Grid></Window>"
  $a = [Windows.SystemParameters]::WorkArea; $b.Left = $a.Right - 80; $b.Top = $a.Bottom - 84
  try { $p = [IO.File]::ReadAllText($BurF) -split '\|'; if ($p.Count -eq 2) { $b.Left = [double]::Parse($p[0], $Inv); $b.Top = [double]::Parse($p[1], $Inv) } } catch {}
  $b.Left = [math]::Max($a.Left, [math]::Min($a.Right - 64, $b.Left)); $b.Top = [math]::Max($a.Top, [math]::Min($a.Bottom - 64, $b.Top))
  $b.add_MouseEnter({ $script:Bur.FindName('C').Fill = Pincel '#107DB3' }); $b.add_MouseLeave({ $script:Bur.FindName('C').Fill = Pincel '#1590CC' })
  $b.add_MouseLeftButtonDown({ $b = $script:Bur; $x = $b.Left; $y = $b.Top; $script:BurArr = $true; try { $b.DragMove() } catch {}; $script:BurArr = $false
      if ([math]::Abs($b.Left - $x) + [math]::Abs($b.Top - $y) -lt 5) { $script:PendClic = $true; Vuelta } else { try { [IO.File]::WriteAllText($BurF, $b.Left.ToString($Inv) + '|' + $b.Top.ToString($Inv)) } catch {} } })
  $b.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true } }); $script:Bur = $b; Log 'burbuja lista'
}
# ---------- Pláticas (Fer 30-dic: «Los dos tienen que verse en la pc para que sea en segundos lo que necesitan no entrar al crm») ----------
# Dos botones en la pantalla mientras WhatsApp, el escritorio o el CRM estan al frente: «Ver plática» y «Mejor respuesta». Abren la pagina de Pláticas del CRM en su propia ventana.
# De que cliente: primero se lee que chat esta abierto en WhatsApp (el nombre o numero de arriba y los ultimos mensajes, solo para saber cual es; no se guarda ni se manda a ningun lado), luego un numero recien copiado; si no, se elige en la lista. Se arrastran a donde no estorben
$PlU = $UrlCrm + 'platica.html'; $PlF = Join-Path $Aqui 'platica-boton.txt'; $script:Pl = $null; $script:PlAt = [datetime]::MinValue; $script:PlArr = $false; $script:PlQue = ''; $script:PlVa = ''; $script:PlWa = $false; $script:PlSec = -1; $script:PlCop = [datetime]::MinValue
$PlOk = (@('lerma', 'atlacomulco') -contains $Suc) -and -not [IO.File]::Exists((Join-Path $Base 'oficina.txt'))
if ($PlOk -and -not ('NmW' -as [type])) { Add-Type -ReferencedAssemblies UIAutomationClient, UIAutomationTypes, WindowsBase -TypeDefinition @'
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;using System.Threading;using System.Windows.Automation;
public static class NmW{[DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);[DllImport("user32.dll")]public static extern uint GetClipboardSequenceNumber();
 static uint yo=(uint)System.Diagnostics.Process.GetCurrentProcess().Id;static uint Pd,Pv;static string Pn="";public static string Proc(){if(Pd!=Pv){Pv=Pd;try{Pn=System.Diagnostics.Process.GetProcessById((int)Pd).ProcessName;}catch{Pn="";}}return Pn;}public static IntPtr H;public static string Titulo(){var h=GetForegroundWindow();if(h==IntPtr.Zero)return "";uint p;GetWindowThreadProcessId(h,out p);if(p==yo)return "*";H=h;Pd=p;var s=new StringBuilder(300);GetWindowText(h,s,300);return s.ToString();}
 public static volatile bool Listo;public static volatile string Texto="";static int vez;
 public static void Empieza(IntPtr h,int ms){Listo=false;Texto="";int v=++vez;var t=new Thread(()=>{var z=DateTime.UtcNow.AddMilliseconds(ms);string r="";try{while(DateTime.UtcNow<z&&v==vez){r=Una(h);if(r.IndexOf('\t')>0)break;Thread.Sleep(200);}}catch{}if(v==vez){Texto=r;Listo=true;}});t.IsBackground=true;t.Start();var u=new Thread(()=>{Thread.Sleep(ms+400);if(v==vez&&!Listo)Listo=true;});u.IsBackground=true;u.Start();}
 static string Lim(string s){s=(s??"").Replace('\t',' ').Replace('\r',' ').Replace('\n',' ').Trim();return s.Length>90?s.Substring(0,90):s;}
 static string Una(IntPtr h){   // arriba a la derecha el nombre o numero; abajo los ultimos mensajes
  var e=AutomationElement.FromHandle(h);var b=e.Current.BoundingRectangle;var c=new CacheRequest();c.Add(AutomationElement.NameProperty);c.Add(AutomationElement.BoundingRectangleProperty);c.AutomationElementMode=AutomationElementMode.None;
  AutomationElementCollection L;using(c.Activate()){L=e.FindAll(TreeScope.Descendants,new PropertyCondition(AutomationElement.ControlTypeProperty,ControlType.Text));}
  var A=new List<KeyValuePair<double,string>>();var M=new List<KeyValuePair<double,string>>();double iz=b.Left+b.Width*.27,ab=b.Top+b.Height*.2;
  foreach(AutomationElement x in L){var r=x.Cached.BoundingRectangle;if(r.IsEmpty||r.Width<4||r.Left<iz||r.Top<b.Top+28||r.Bottom>b.Bottom)continue;var n=Lim(x.Cached.Name);if(n.Length<2)continue;if(r.Top<ab)A.Add(new KeyValuePair<double,string>(r.Top*10000+r.Left,n));else if(n.Length>7)M.Add(new KeyValuePair<double,string>(r.Top*10000+r.Left,n));}
  A.Sort((p,q)=>p.Key.CompareTo(q.Key));M.Sort((p,q)=>q.Key.CompareTo(p.Key));var a=new List<string>();foreach(var x in A){if(a.Count<3&&x.Value.IndexOf("WhatsApp")<0)a.Add(x.Value);}var m=new List<string>();foreach(var x in M){if(m.Count<6)m.Add(x.Value);}
  return a.Count+m.Count==0?"":string.Join("\n",a.ToArray())+"\t"+string.Join("\n",m.ToArray());}}
'@ }
# ---------- respuesta de Ana sobre lo que esta en pantalla (Fer 2-ene: «en atlacomulco en su pc que al picar un botón estando en wats app o chrome se active una ia con el prompt de Ana, genere una respuesta, vea la respuesta y el vendedor decida si enviarla sin abrir el crm») ----------
# Solo al picar el boton se toma foto de ESA ventana (en WhatsApp sin la lista de chats), se manda al servidor y se olvida; no se guarda en la compu. La respuesta sale en un cuadro: se puede corregir, pegar en el chat (nunca se manda sola) o pedir otra
$RaOk = $PlOk -and @('atlacomulco') -contains $Suc; $script:Ra = $null; $script:RaH = [IntPtr]::Zero; $script:RaEs = ''; $script:RaNum = 0; $script:RaDij = ''; $script:RaDe = ''; $script:RaTx = [datetime]::MinValue
if ($RaOk -and -not ('NmR' -as [type])) { Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System;using System.IO;using System.Drawing;using System.Drawing.Imaging;using System.Drawing.Drawing2D;using System.Runtime.InteropServices;using System.Threading;
public static class NmR{[StructLayout(LayoutKind.Sequential)]public struct R{public int L,T,D,B;}
 [DllImport("user32.dll")]static extern bool GetWindowRect(IntPtr h,out R r);[DllImport("user32.dll")]static extern bool PrintWindow(IntPtr h,IntPtr dc,uint f);[DllImport("user32.dll")]static extern bool SetForegroundWindow(IntPtr h);[DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();[DllImport("user32.dll")]static extern void keybd_event(byte k,byte s,uint f,UIntPtr e);
 public static volatile bool Listo,Pego,PegoBien;public static volatile string B64="";
 static bool Lisa(Bitmap b){int a=b.GetPixel(b.Width/2,b.Height/2).ToArgb(),n=0;for(int i=1;i<14;i++)for(int j=1;j<14;j++)if(b.GetPixel(b.Width*i/14,b.Height*j/14).ToArgb()!=a)n++;return n<4;}
 public static void Foto(IntPtr h,double quita){Listo=false;B64="";var t=new Thread(()=>{try{R r;GetWindowRect(h,out r);int w=r.D-r.L,a=r.B-r.T;if(w>200&&a>200){using(var b=new Bitmap(w,a,PixelFormat.Format24bppRgb)){
  using(var g=Graphics.FromImage(b)){var d=g.GetHdc();bool ok=PrintWindow(h,d,2);g.ReleaseHdc(d);}if(Lisa(b)){using(var g=Graphics.FromImage(b))g.CopyFromScreen(r.L,r.T,0,0,new Size(w,a));}
  int x=(int)(w*quita),u=w-x;double k=Math.Min(1.0,1500.0/u);int W=(int)(u*k),A=(int)(a*k);using(var c=new Bitmap(W,A,PixelFormat.Format24bppRgb)){using(var g=Graphics.FromImage(c)){g.InterpolationMode=InterpolationMode.HighQualityBicubic;g.DrawImage(b,new Rectangle(0,0,W,A),new Rectangle(x,0,u,a),GraphicsUnit.Pixel);}
   ImageCodecInfo e=null;foreach(var z in ImageCodecInfo.GetImageEncoders())if(z.MimeType=="image/jpeg")e=z;var q=new EncoderParameters(1);q.Param[0]=new EncoderParameter(System.Drawing.Imaging.Encoder.Quality,84L);using(var m=new MemoryStream()){c.Save(m,e,q);B64=Convert.ToBase64String(m.ToArray());}}}}}catch{}Listo=true;});t.IsBackground=true;t.Start();}
 public static void Pega(IntPtr h){Pego=false;PegoBien=false;var t=new Thread(()=>{try{SetForegroundWindow(h);for(int i=0;i<12&&GetForegroundWindow()!=h;i++)Thread.Sleep(50);Thread.Sleep(180);if(GetForegroundWindow()==h){keybd_event(17,0,0,UIntPtr.Zero);keybd_event(86,0,0,UIntPtr.Zero);Thread.Sleep(30);keybd_event(86,0,2,UIntPtr.Zero);keybd_event(17,0,2,UIntPtr.Zero);PegoBien=true;}}catch{}Pego=true;});t.IsBackground=true;t.Start();}}
"@ }
function RaVentana {
  $b = Xaml "<Window $NS Title=`"Respuesta de Ana`" WindowStyle=`"None`" AllowsTransparency=`"True`" Background=`"Transparent`" Topmost=`"True`" ResizeMode=`"NoResize`" ShowInTaskbar=`"False`" ShowActivated=`"False`" SizeToContent=`"WidthAndHeight`" WindowStartupLocation=`"Manual`" FontFamily=`"$Letra`" Foreground=`"#17212B`" UseLayoutRounding=`"True`"><Border Width=`"400`" Background=`"#FFFFFF`" CornerRadius=`"16`" BorderBrush=`"#CBD5DC`" BorderThickness=`"1`" Padding=`"18,12,12,16`" RenderOptions.ClearTypeHint=`"Enabled`"><StackPanel><DockPanel><Button x:Name=`"X`" DockPanel.Dock=`"Right`" AutomationProperties.Name=`"Cerrar`" VerticalAlignment=`"Top`" Margin=`"6,-4,-4,0`"/><StackPanel><TextBlock x:Name=`"T`" FontSize=`"17`" FontWeight=`"SemiBold`" TextTrimming=`"CharacterEllipsis`"/><TextBlock x:Name=`"U`" FontSize=`"13`" Foreground=`"#55626D`" TextWrapping=`"Wrap`" MaxHeight=`"36`" TextTrimming=`"CharacterEllipsis`" Margin=`"0,2,0,0`"/></StackPanel></DockPanel><StackPanel x:Name=`"C`" Margin=`"0,10,6,0`"><Border Background=`"#F1F5F7`" CornerRadius=`"12`" Padding=`"12,10,8,10`"><TextBox x:Name=`"R`" AutomationProperties.Name=`"Respuesta`" FontSize=`"15.5`" TextWrapping=`"Wrap`" AcceptsReturn=`"True`" MaxHeight=`"300`" VerticalScrollBarVisibility=`"Auto`" Background=`"Transparent`" BorderThickness=`"0`" Foreground=`"#17212B`"/></Border><TextBlock x:Name=`"O`" FontSize=`"13`" Foreground=`"#B4531F`" TextWrapping=`"Wrap`" Margin=`"2,8,0,0`"/></StackPanel><DockPanel x:Name=`"K`" Margin=`"0,12,6,0`"><Button x:Name=`"B`" DockPanel.Dock=`"Right`" MinWidth=`"92`" Margin=`"8,0,0,0`" Content=`"Otra`"/><Button x:Name=`"P`" Content=`"Pegar en el chat`"/></DockPanel></StackPanel></Border></Window>"
  $b.FindName('X').Style = $script:W.FindResource('Cierra'); $b.FindName('P').Style = $script:W.FindResource('Azul'); $b.FindName('B').Style = $script:W.FindResource('Chico'); $b.FindName('B').Height = 46
  $b.FindName('X').add_Click({ $script:RaNum++; $script:RaEs = ''; $script:Ra.Hide(); PlTextos }); $b.FindName('P').add_Click({ RaPega }); $b.FindName('B').add_Click({ RaPide $script:RaDij })
  $b.add_MouseLeftButtonDown({ try { $script:Ra.DragMove() } catch {} }); $b.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true } }); $script:Ra = $b
}
function RaPon($t, $u, $r, $o, $bot) {   # $bot: 2 = pegar y otra, 1 = solo otra vez, 0 = esperando
  $b = $script:Ra; $b.FindName('T').Text = [string]$t; $b.FindName('U').Text = [string]$u; $b.FindName('U').Visibility = $(if ($u) { 'Visible' } else { 'Collapsed' }); $b.FindName('R').Text = [string]$r; $b.FindName('O').Text = [string]$o; $b.FindName('O').Visibility = $(if ($o) { 'Visible' } else { 'Collapsed' })
  $b.FindName('C').Visibility = $(if ($r) { 'Visible' } else { 'Collapsed' }); $b.FindName('K').Visibility = $(if ($bot) { 'Visible' } else { 'Collapsed' }); $b.FindName('P').Visibility = $(if ($bot -eq 2) { 'Visible' } else { 'Collapsed' }); $b.FindName('B').Content = $(if ($bot -eq 2) { 'Otra' } else { 'Otra vez' })
  if (-not $b.IsVisible) { $b.Left = -20000; $b.Show() }; $b.UpdateLayout(); $a = [Windows.SystemParameters]::WorkArea; $p = $script:Pl; $x = $p.Left + $p.ActualWidth - $b.ActualWidth; $y = $p.Top - $b.ActualHeight - 8; if ($y -lt $a.Top + 8) { $y = $p.Top + $p.ActualHeight + 8 }
  $b.Left = [math]::Max($a.Left + 8, [math]::Min($a.Right - $b.ActualWidth - 8, $x)); $b.Top = [math]::Max($a.Top + 8, [math]::Min($a.Bottom - $b.ActualHeight - 8, $y))
}
function RaPide($antes) {
  if ($script:RaEs) { return }; if (-not $script:Ra) { RaVentana }; if (-not $antes -or $script:RaH -eq [IntPtr]::Zero) { $script:RaH = [NmW]::H; $script:RaWa = $script:PlWa }
  $script:RaDij = [string]$antes; $script:RaEs = 'foto'; $script:RaNum++; $script:RaT0 = Get-Date; $script:Pl.FindName('TB').Text = 'Ana está leyendo...'; [NmR]::Foto($script:RaH, $(if ($script:RaWa) { 0.25 } else { 0.0 })); RaPon 'Ana está leyendo...' '' '' '' 0
}
function RaSigue {   # cada vuelta del reloj: ya esta la foto, o ya se pego
  if ($script:RaEs -eq 'foto' -and [NmR]::Listo) {
    $f = [NmR]::B64; [NmR]::B64 = ''; if (-not $f) { RaLlega $null 'sin foto' $script:RaNum; return }
    $script:RaEs = 'ia'; $q = @{ op = 'ana_resp'; impr = $PendTok; img = $f }; if ($script:RaDij) { $q.antes = $script:RaDij }
    Fondo $Pide @{ url = $Url; req = $q } ([scriptblock]::Create("param(`$r, `$e) RaLlega `$r `$e $($script:RaNum)"))
  }
  if ($script:RaEs -eq 'pega' -and [NmR]::Pego) { $script:RaEs = ''; $script:Pl.FindName('TB').Text = $(if ([NmR]::PegoBien) { 'Revísala y mándala' } else { 'Copiada: Ctrl + V' }); $script:RaTx = (Get-Date).AddSeconds(5); Log "respuesta de Ana: $(if ([NmR]::PegoBien) { 'pegada' } else { 'copiada' })"; Uso 'anp' }
  if ($script:RaTx -ne [datetime]::MinValue -and (Get-Date) -gt $script:RaTx -and -not $script:RaEs) { $script:RaTx = [datetime]::MinValue; PlTextos }
}
function RaLlega($r, $e, $n) {
  if ($n -ne $script:RaNum) { return }; $script:RaEs = ''; PlTextos; $s = [int]((Get-Date) - $script:RaT0).TotalSeconds
  if ($r -and $r.ok) { $script:RaDij = [string]$r.mejor; $u = $(if ($r.ultimo) { "«$($r.ultimo)»" } else { '' }); RaPon $(if ($r.cliente) { $r.cliente } else { 'Respuesta de Ana' }) $u (([string]$r.mejor) -replace "`r?`n", "`r`n") $r.ojo 2; Log "respuesta de Ana: lista en $s s"; Uso 'anr'; return }
  $k = $(if ($r) { [string]$r.err } else { [string]$e }); $m = $(if ($k -eq 'nada') { 'No veo ninguna plática abierta' } elseif ($k -eq 'limite') { 'Ya fueron muchas. Espera un rato' } elseif ($k -eq 'perm') { 'Aquí todavía no está prendido' } else { 'No se pudo. Intenta otra vez' })
  RaPon $m $(if ($r -and $r.msg) { $r.msg } else { '' }) '' '' 1; $script:RaDij = ''; Log "respuesta de Ana: no salio en $s s ($k)"
}
function RaPega {
  $t = $script:Ra.FindName('R').Text.Trim(); if (-not $t -or $script:RaEs) { return }; $ok = $false; for ($i = 0; $i -lt 5 -and -not $ok; $i++) { try { [Windows.Clipboard]::SetDataObject($t, $true); $ok = $true } catch { Start-Sleep -Milliseconds 60 } }
  if (-not $ok) { Log 'respuesta de Ana: no se pudo copiar'; $script:Ra.FindName('O').Text = 'No se pudo copiar. Intenta otra vez'; $script:Ra.FindName('O').Visibility = 'Visible'; return }
  $script:RaEs = 'pega'; $script:Ra.Hide(); [NmR]::Pega($script:RaH)
}
function PlTel($t) { if (-not $t -or $t.Length -gt 40 -or $t -match '[a-zA-Z$]') { return '' }; $d = $t -replace '\D', ''; if ($d.Length -eq 10) { return $d }; if ($d -match '^(521|52)(\d{10})$') { return $Matches[2] }; return '' }
function AbrePlat($que, $tx) {
  $u = '#w=1' + $(if ($que -eq 'ia') { '&ia=1' }); $de = 'sin cliente'; $t = ''; $p = ([string]$tx).Split("`t"); foreach ($x in $p[0].Split("`n")) { if (-not $t) { $t = PlTel $x } }
  if ($t) { $u += "&t=$t"; $de = 'el chat abierto' }
  else {
    if ($p.Count -gt 1 -and ($p[0] -or $p[1])) { $u += '&h=' + [Uri]::EscapeDataString($p[0]) + '&m=' + [Uri]::EscapeDataString($p[1]); if ($u.Length -gt 1800) { $u = $u.Substring(0, 1800) -replace '%[0-9A-F]?$', '' }; $de = 'leido de WhatsApp' }
    if (((Get-Date) - $script:PlCop).TotalSeconds -lt 120) { try { $t = PlTel ([string][Windows.Clipboard]::GetText()) } catch {}; if ($t) { $u = ($u -replace '&[hm]=[^&]*', '') + "&t=$t"; $de = 'el numero copiado' } }
  }
  $x = ExeCrm; if ($x) { Start-Process $x -ArgumentList @("--app=$PlU$u") } else { Start-Process ($PlU + $u) }; Log "platicas: $(if ($que -eq 'ia') { 'mejor respuesta' } else { 'ver' }), $de"; Uso $(if ($que -eq 'ia') { 'plr' } else { 'pla' }); if ($Cfg.prueba) { Log "platicas prueba: $([Uri]::UnescapeDataString($u) -replace "[\n\t]", "/")" }
}
function PlPide($que) {
  if ($RaOk) { RaPide ''; return }   # con WhatsApp al frente se lee que chat es (1.6 segundos cuando mucho) y luego se abre
  if ($script:PlVa) { return }; $script:PlVa = $que; $script:Pl.FindName($(if ($que -eq 'ia') { 'TB' } else { 'TA' })).Text = 'Abriendo...'
  if ($script:PlWa) { [NmW]::Empieza([NmW]::H, 1600) } else { [NmW]::Texto = ''; [NmW]::Listo = $true }
}
function IconoPlat {
  if ($RaOk) { $lk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Platicas.lnk'; if ([IO.File]::Exists($lk)) { [IO.File]::Delete($lk); Log 'platicas: se quita el icono' }; return }   # Fer 2-ene: no era eso lo que pidio
  $x = ExeCrm; if (-not $x) { return }; $lk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Platicas.lnk'; $ar = "--app=$PlU"
  $l = (New-Object -ComObject WScript.Shell).CreateShortcut($lk); if ($l.TargetPath -eq $x -and $l.Arguments -eq $ar) { return }
  $l.TargetPath = $x; $l.Arguments = $ar; $l.WorkingDirectory = Split-Path $x; $l.IconLocation = (Join-Path $Aqui 'crm.ico'); $l.Description = 'Platicas'; $l.Save(); Log 'platicas: icono en el escritorio'
}
function PlTextos { if ($RaOk) { $script:Pl.FindName('TB').Text = 'Respuesta de Ana'; return }; $script:Pl.FindName('TA').Text = "Ver pl$([char]0xE1)tica"; $script:Pl.FindName('TB').Text = 'Mejor respuesta' }
function PlBoton {
  $q = { param($n, $k, $c) "<Border x:Name=`"$n`" Cursor=`"Hand`" AutomationProperties.Name=`"$n`" Background=`"$c`" CornerRadius=`"20`" Padding=`"17,9,17,10`" Margin=`"3`"><TextBlock x:Name=`"$k`" FontSize=`"15.5`" FontWeight=`"SemiBold`" Foreground=`"#FFFFFF`"/></Border>" }
  $b = Xaml "<Window $NS Title=`"Pl&#225;ticas de WhatsApp`" WindowStyle=`"None`" AllowsTransparency=`"True`" Background=`"Transparent`" Topmost=`"True`" ResizeMode=`"NoResize`" ShowInTaskbar=`"False`" ShowActivated=`"False`" SizeToContent=`"WidthAndHeight`" WindowStartupLocation=`"Manual`" FontFamily=`"$Letra`" UseLayoutRounding=`"True`"><Border Background=`"#18202B`" CornerRadius=`"24`" Padding=`"3`" Margin=`"4`"><StackPanel Orientation=`"Horizontal`">$(& $q 'BA' 'TA' '#2F3B4B')$(& $q 'BB' 'TB' '#E8481C')</StackPanel></Border></Window>"
  $b.FindName('BA').add_PreviewMouseLeftButtonDown({ $script:PlQue = 'ver' }); $b.FindName('BB').add_PreviewMouseLeftButtonDown({ $script:PlQue = 'ia' })
  $b.add_MouseLeftButtonDown({ $b = $script:Pl; $q = $script:PlQue; $script:PlQue = ''; $x = $b.Left; $y = $b.Top; $script:PlArr = $true; try { $b.DragMove() } catch {}; $script:PlArr = $false
      if ([math]::Abs($b.Left - $x) + [math]::Abs($b.Top - $y) -lt 5) { if ($q) { try { PlPide $q } catch { Log "platicas: $($_.Exception.Message)" } } } else { try { [IO.File]::WriteAllText($PlF, $b.Left.ToString($Inv) + '|' + $b.Top.ToString($Inv)) } catch {} } })
  $b.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true } }); $script:Pl = $b; if ($RaOk) { $b.FindName('BA').Visibility = 'Collapsed' }; PlTextos; Log 'platicas: botones listos'
}
function PlatVe {
  if (-not $PlOk -or $script:PlArr) { return }
  if ($RaOk) { RaSigue }
  if ($script:PlVa -and [NmW]::Listo) { $q = $script:PlVa; $script:PlVa = ''; PlTextos; AbrePlat $q ([NmW]::Texto) }
  if ((Get-Date) -lt $script:PlAt) { return }; $script:PlAt = (Get-Date).AddMilliseconds(500); $n = [NmW]::GetClipboardSequenceNumber(); if ($n -ne $script:PlSec) { if ($script:PlSec -ge 0) { $script:PlCop = Get-Date }; $script:PlSec = $n }
  $v = $script:Activa -and $script:Activa.paso -notlike 'pend*' -and $script:W.IsVisible; $t = [NmW]::Titulo(); if ($t -eq '*' -and -not $v) { return }   # con una venta en pantalla no estorba
  $script:PlWa = $t -match '^(\(\d+\) )?WhatsApp'; $ve = -not $v -and ($script:PlWa -or $(if ($RaOk) { [NmW]::Proc() -match '^(chrome|msedge|firefox|brave|opera|WhatsApp)' -and $t -notmatch 'CRM Novamotos|galgo|maxi ?(web|kash)|atrato|bazcredito' } else { $t -match '^(Program Manager$|CRM Novamotos)' }))
  if ($ve) { if (-not $script:Pl) { PlBoton }; if (-not $script:Pl.IsVisible) { $a = [Windows.SystemParameters]::WorkArea; $script:Pl.Left = -20000; $script:Pl.Show(); $x = $a.Right - $script:Pl.ActualWidth - 90; $y = $a.Bottom - 146
      try { $p = [IO.File]::ReadAllText($PlF) -split '\|'; if ($p.Count -eq 2) { $x = [double]::Parse($p[0], $Inv); $y = [double]::Parse($p[1], $Inv) } } catch {}
      $script:Pl.Left = [math]::Max($a.Left, [math]::Min($a.Right - $script:Pl.ActualWidth, $x)); $script:Pl.Top = [math]::Max($a.Top, [math]::Min($a.Bottom - $script:Pl.ActualHeight, $y)) } }
  elseif ($script:Pl -and $script:Pl.IsVisible -and -not $script:PlVa -and -not $script:RaEs) { $script:Pl.Hide(); if ($script:Ra -and $script:Ra.IsVisible) { $script:RaNum++; $script:Ra.Hide() } }
}
# ---------- guia de la entrega (Fer 30-dic: «que aparezca en un cuadro aparte de la pc con tache independiente de los cuadros normales de venta y que no se tapen para ya no imprimirla») ----------
# papeles.ps1 deja guias\<factura>.json al empezar a imprimir. Va a la izquierda; los cuadros de venta van al centro. Lo palomeado se guarda; con la tache se quita y sale la de la otra venta, si hay.
$PgD = Join-Path $Aqui 'guias'; $PgF = Join-Path $Aqui 'guia-lugar.txt'; $script:Pg = $null; $script:PgO = $null; $script:PgAt = [datetime]::MinValue; $script:PgArr = $false; $script:PgCo = @('#A7540B', '#2B6B88', '#37825F')
function PgLista {   # las que nadie ha cerrado, la mas nueva primero; a las 12 horas se quitan solas
  if (-not [IO.Directory]::Exists($PgD)) { return @() }; $l = @()
  foreach ($f in [IO.Directory]::GetFiles($PgD, '*.json')) { $h = ((Get-Date) - [IO.File]::GetCreationTime($f)).TotalHours; if ($h -gt 48) { try { [IO.File]::Delete($f) } catch {}; continue }; if ($h -gt 12) { continue }; $j = LeeJson $f; if ($j -and @($j.pasos).Count -and -not $j.fin) { $l += [pscustomobject]@{ f = $f; fo = [IO.Path]::GetFileNameWithoutExtension($f); t = [IO.File]::GetCreationTime($f); j = $j } } }
  return @($l | Sort-Object t -Descending)
}
function PgGuarda { $o = $script:PgO; try { [IO.File]::WriteAllText($o.f, ([ordered]@{ cliente = [string]$o.j.cliente; pasos = @($o.j.pasos); ya = @($o.ya); fin = [bool]$o.fin } | ConvertTo-Json -Depth 5), $Utf8) } catch { Log "guia: no se guardo: $($_.Exception.Message)" } }
function PgVentana {
  $b = Xaml "<Window $NS Title=`"Gu&#237;a de la entrega`" WindowStyle=`"None`" AllowsTransparency=`"True`" Background=`"Transparent`" Topmost=`"True`" ResizeMode=`"NoResize`" ShowInTaskbar=`"False`" ShowActivated=`"False`" SizeToContent=`"WidthAndHeight`" WindowStartupLocation=`"Manual`" FontFamily=`"$Letra`" Foreground=`"#17212B`" UseLayoutRounding=`"True`"><Border Width=`"292`" Background=`"#FFFFFF`" CornerRadius=`"14`" BorderBrush=`"#CBD5DC`" BorderThickness=`"1`" Padding=`"18,12,12,14`" RenderOptions.ClearTypeHint=`"Enabled`"><StackPanel><DockPanel><Button x:Name=`"X`" DockPanel.Dock=`"Right`" AutomationProperties.Name=`"Cerrar gu&#237;a`" VerticalAlignment=`"Top`" Margin=`"6,-4,-4,0`"/><StackPanel><TextBlock x:Name=`"T`" FontSize=`"16`" FontWeight=`"SemiBold`" TextTrimming=`"CharacterEllipsis`"/><TextBlock x:Name=`"S`" FontSize=`"12.5`" Foreground=`"#55626D`" Margin=`"0,1,0,0`"/></StackPanel></DockPanel><StackPanel x:Name=`"L`"/></StackPanel></Border></Window>"
  $x = $b.FindName('X'); $x.Style = $script:W.FindResource('Cierra'); $x.add_Click({ PgCierra })
  $b.add_MouseLeftButtonDown({ $b = $script:Pg; $x = $b.Left; $y = $b.Top; $script:PgArr = $true; try { $b.DragMove() } catch {}; $script:PgArr = $false; if ([math]::Abs($b.Left - $x) + [math]::Abs($b.Top - $y) -gt 5) { try { [IO.File]::WriteAllText($PgF, $b.Left.ToString($Inv) + '|' + $b.Top.ToString($Inv)) } catch {} } })
  $b.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true } }); $script:Pg = $b
}
function PgCierra { $o = $script:PgO; if (-not $o) { return }; $o.fin = $true; PgGuarda; Log "guia $($o.fo): la cerraron con $(@($o.ya).Count) de $($o.n)"; $script:PgO = $null; $script:Pg.Hide(); $script:PgAt = [datetime]::MinValue }
function PgFila($i, $tx) {
  $b = New-Object Windows.Controls.Button; $b.Style = $script:W.FindResource('Limpio'); $b.Focusable = $false; $b.Tag = $i; $g = New-Object Windows.Controls.DockPanel; $g.Margin = New-Object Windows.Thickness 0, 3.5, 0, 3.5
  $c = New-Object Windows.Controls.Border; $c.Width = 18; $c.Height = 18; $c.CornerRadius = New-Object Windows.CornerRadius 5; $c.BorderThickness = New-Object Windows.Thickness 1.5; $c.VerticalAlignment = 'Top'; $c.Margin = New-Object Windows.Thickness 0, 1, 9, 0
  $m = New-Object Windows.Shapes.Path; $m.Data = [Windows.Media.Geometry]::Parse('M3.5,7.5 L6.5,10.5 L12,4.5'); $m.Stroke = Pincel '#FFFFFF'; $m.StrokeThickness = 2; $c.Child = $m; $t = Tx $tx 14 '#17212B' $false 0; $t.TextWrapping = 'Wrap'
  [void]$g.Children.Add($c); [void]$g.Children.Add($t); $b.Content = $g; [Windows.Automation.AutomationProperties]::SetName($b, [string]$tx); PgMarca $b
  $b.add_Click({ param($s, $e) $o = $script:PgO; $k = [string]$s.Tag; if (@($o.ya) -contains $k) { $o.ya = @($o.ya | Where-Object { $_ -ne $k }) } else { $o.ya = @($o.ya) + $k }; PgMarca $s; PgGuarda }); return $b
}
function PgMarca($b) { $si = @($script:PgO.ya) -contains [string]$b.Tag; $c = $b.Content.Children[0]; $c.Background = Pincel $(if ($si) { '#2FA062' } else { '#FFFFFF' }); $c.BorderBrush = Pincel $(if ($si) { '#2FA062' } else { '#93A3AE' }); $b.Content.Children[1].Opacity = $(if ($si) { 0.5 } else { 1 }) }
function PgPinta($o, $mas) {
  $script:PgO = $o; $L = $script:Pg.FindName('L'); $L.Children.Clear(); $n = [string]$o.j.cliente; if ($n) { $n = $CulMx.TextInfo.ToTitleCase($n.ToLower($CulMx)) } else { $n = $o.fo }
  $script:Pg.FindName('T').Text = $n; $script:Pg.FindName('S').Text = $o.fo + $(if ($mas) { " · y $mas más" } else { '' }); $p = 0; $i = 0
  foreach ($q in @($o.j.pasos)) {
    $h = New-Object Windows.Controls.StackPanel; $h.Orientation = 'Horizontal'; $h.Margin = New-Object Windows.Thickness 0, 12, 0, 4; $c = New-Object Windows.Controls.Border; $c.Width = 22; $c.Height = 22; $c.CornerRadius = New-Object Windows.CornerRadius 11; $c.Background = Pincel $script:PgCo[$p % 3]
    $t = Tx ([string]($p + 1)) 12.5 '#FFFFFF' $true 0; $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'; $c.Child = $t; $u = Tx ([string]$q.t) 14.5 $script:PgCo[$p % 3] $true 0; $u.Margin = New-Object Windows.Thickness 8, 0, 0, 0; $u.VerticalAlignment = 'Center'
    [void]$h.Children.Add($c); [void]$h.Children.Add($u); [void]$L.Children.Add($h); foreach ($x in @($q.i)) { [void]$L.Children.Add((PgFila ([string]$i) $x)); $i++ }; $p++
  }; $o.n = $i
}
function PgLugar {   # nunca encima del cuadro de venta: su tarjeta mide 420 al centro; aqui se usa lo que sobra a la izquierda, mas chico si la pantalla es chica
  $a = [Windows.SystemParameters]::WorkArea; $esc = [math]::Max(1.0, [math]::Min(1.35, $a.Height / 720)); $lib = ($a.Width - 420 * $esc) / 2 - 20; $s = $script:Pg.Content; $s.LayoutTransform = $null; $s.Measure((New-Object Windows.Size 2000, 4000))
  $k = [math]::Max(0.7, [math]::Min($esc, [math]::Min($lib / 292, ($a.Height - 16) / $s.DesiredSize.Height))); $s.LayoutTransform = New-Object Windows.Media.ScaleTransform $k, $k; $script:Pg.UpdateLayout()
  $w = $script:Pg.ActualWidth; $h = $script:Pg.ActualHeight; $x = $a.Left + 10; $y = $a.Top + ($a.Height - $h) / 2
  try { $p = [IO.File]::ReadAllText($PgF) -split '\|'; if ($p.Count -eq 2) { $x2 = [math]::Max($a.Left, [math]::Min($a.Right - $w, [double]::Parse($p[0], $Inv))); $y2 = [math]::Max($a.Top, [math]::Min($a.Bottom - $h, [double]::Parse($p[1], $Inv))); $me = $a.Left + $a.Width / 2; if ($x2 + $w -le $me - 210 * $esc -or $x2 -ge $me + 210 * $esc) { $x = $x2; $y = $y2 } } } catch {}   # donde la dejaron, si ahi no tapa la venta
  $script:Pg.Left = $x; $script:Pg.Top = $y
}
function PgCalienta {   # la primera vez tarda en armarse (hasta 0.4 s) y caia justo en «¿De quién es la venta?»: se arma al prender, sin que se vea
  PgVentana; $o = @{ f = ''; fo = 'X'; j = [pscustomobject]@{ cliente = 'X'; pasos = @([pscustomobject]@{ t = 'X'; i = @('X', 'X') }) }; ya = @('1'); fin = $false; n = 0 }
  try { PgPinta $o 0; $script:Pg.Opacity = 0; $script:Pg.Left = -20000; $script:Pg.Show(); $script:Pg.UpdateLayout(); PgLugar; PgMarca $script:Pg.FindName('L').Children[1]; [void]($o.j | ConvertTo-Json -Depth 5 | ConvertFrom-Json); Respira 200 } finally { $script:Pg.Hide(); $script:Pg.Opacity = 1; $script:Pg.FindName('L').Children.Clear(); $script:PgO = $null }
}
function PgVe {
  if ($script:PgArr) { return }; $n = Get-Date; if ($n -lt $script:PgAt) { return }; $script:PgAt = $n.AddMilliseconds(900)
  if (ClaudeEnSicar) { if ($script:Pg -and $script:Pg.IsVisible) { $script:Pg.Hide() }; return }   # mientras Claude captura en SICAR no se le atraviesa
  $l = @(PgLista); if (-not $l.Count) { if ($script:Pg -and $script:Pg.IsVisible) { $script:Pg.Hide(); $script:PgO = $null }; return }
  if (-not $script:Pg) { PgVentana }; $o = $l[0]; $m = $l.Count - 1; $cam = -not $script:PgO -or $script:PgO.fo -ne $o.fo -or $script:PgM -ne $m
  if ($cam) { $script:PgM = $m; $o = @{ f = $o.f; fo = $o.fo; j = $o.j; ya = @($o.j.ya | Where-Object { $_ -ne $null } | ForEach-Object { [string]$_ }); fin = $false; n = 0 }; PgPinta $o $m }
  if (-not $script:Pg.IsVisible) { $script:Pg.Left = -20000; $script:Pg.Show(); $script:Pg.UpdateLayout(); PgLugar; Log "guia $($script:PgO.fo): en pantalla ($([int]$script:Pg.Left),$([int]$script:Pg.Top) $([int]$script:Pg.ActualWidth)x$([int]$script:Pg.ActualHeight))" } elseif ($cam) { PgLugar; Log "guia $($script:PgO.fo): en pantalla" }
}
# ---------- cuadro para apagar el asistente de financieras (Fer 24-dic: «poder desactivar al asistente de financieras con un cuadro por si llega a estorbar») ----------
# Sale solo mientras esta ayudando en una pagina de financiera. Apagado se queda asi hasta que lo prendan, aqui o abajo en Pendientes
$AsApaF = Join-Path $Aqui 'asistente-apagado.txt'; $AsActF = Join-Path $Aqui 'asistente-activo.txt'; $script:As = $null; $script:AsNo = ''; $script:AsHasta = [datetime]::MinValue
$script:AsHay = $false; foreach ($m in @((LeeJson (Join-Path $Aqui 'version.json')).modulos)) { if ($m.id -eq 'asistente') { $script:AsHay = (@($m.sucs) -contains '*') -or (@($m.sucs) -contains [string]$Cfg.suc) -or ($Cfg.prueba -and @($m.sucs) -contains 'prueba') } }
# (Fer 27-dic: «Préndelo… solo en la de almoloya que estaba apagada») una sola vez y solo en la compu del vendedor de Almoloya: quita el apagado de antes de las 12:45. Si alguien lo apaga después, se respeta
try { if ($Suc -eq 'almoloya' -and $Vend -and [IO.File]::Exists($AsApaF) -and [IO.File]::GetLastWriteTime($AsApaF) -lt [datetime]'2026-12-27T12:45:00') { [IO.File]::Delete($AsApaF); Log 'asistente de financieras: prendido a distancia' } } catch {}
function AsisOn { return -not [IO.File]::Exists($AsApaF) }
function AsisPon([bool]$on) {
  try { if ($on) { Remove-Item $AsApaF -Force -ErrorAction SilentlyContinue } else { [IO.File]::WriteAllText($AsApaF, (Get-Date).ToString('s')); Remove-Item $AsActF -Force -ErrorAction SilentlyContinue } } catch { Log "asistente: $($_.Exception.Message)" }
  Log "asistente de financieras: $(if ($on) { 'prendido' } else { 'apagado' }) por una persona"; $script:AsHasta = (Get-Date).AddSeconds(8); if ($script:As -and $script:As.IsVisible) { AsisTexto }
}
function AsisTexto { $o = AsisOn; $script:As.FindName('T').Text = $(if ($o) { 'Asistente de financieras' } else { 'Asistente apagado' }); $script:As.FindName('B').Content = $(if ($o) { 'Apagar' } else { 'Prender' }) }
function AsisCuadro {
  $b = Xaml "<Window $NS Title=`"Asistente de financieras`" WindowStyle=`"None`" AllowsTransparency=`"True`" Background=`"Transparent`" Topmost=`"True`" ResizeMode=`"NoResize`" ShowInTaskbar=`"False`" ShowActivated=`"False`" SizeToContent=`"WidthAndHeight`" WindowStartupLocation=`"Manual`" FontFamily=`"$Letra`" UseLayoutRounding=`"True`"><Border Background=`"#FFFFFF`" CornerRadius=`"12`" BorderBrush=`"#CBD5DC`" BorderThickness=`"1`" Padding=`"16,8,6,8`" RenderOptions.ClearTypeHint=`"Enabled`"><StackPanel Orientation=`"Horizontal`"><TextBlock x:Name=`"T`" FontSize=`"14`" FontWeight=`"SemiBold`" Foreground=`"#17212B`" VerticalAlignment=`"Center`" Margin=`"0,0,14,0`"/><Button x:Name=`"B`" MinWidth=`"82`"/><Button x:Name=`"X`" AutomationProperties.Name=`"Quitar`" VerticalAlignment=`"Center`" Margin=`"4,0,0,0`"/></StackPanel></Border></Window>"
  $b.FindName('B').Style = $script:W.FindResource('Chico'); $b.FindName('X').Style = $script:W.FindResource('Cierra')
  $b.FindName('B').add_Click({ AsisPon (-not (AsisOn)) }); $b.FindName('X').add_Click({ try { $script:AsNo = [IO.File]::ReadAllText($AsActF) } catch {}; $script:AsHasta = [datetime]::MinValue; $script:As.Hide() })
  $b.add_MouseLeftButtonDown({ try { $script:As.DragMove() } catch {} }); $b.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true } }); $script:As = $b; AsisTexto
}
function AsisVe {
  if (-not $script:AsHay) { return }; $ve = (Get-Date) -lt $script:AsHasta -and $script:As -and $script:As.IsVisible
  if (-not $ve -and (AsisOn) -and [IO.File]::Exists($AsActF) -and ((Get-Date) - [IO.File]::GetLastWriteTime($AsActF)).TotalSeconds -lt 10) { try { $ve = [IO.File]::ReadAllText($AsActF) -ne $script:AsNo } catch { $ve = $script:As -and $script:As.IsVisible } }
  if ($ve) { if (-not $script:As) { AsisCuadro }; if (-not $script:As.IsVisible) { AsisTexto; $script:As.Left = -20000; $script:As.Show(); $a = [Windows.SystemParameters]::WorkArea; $script:As.Left = $a.Right - $script:As.ActualWidth - 20; $script:As.Top = $a.Bottom - 100 - $script:As.ActualHeight; Log 'asistente: cuadro para apagarlo' } }
  elseif ($script:As -and $script:As.IsVisible) { $script:As.Hide() }
}
# ---------- consejo del dia (Fer 24-dic: «solo por esta semana que salga una vez al dia un cuadro en la pc que se pueda cerrar») ----------
# Uno distinto cada dia, de 10 a 19, nunca encima de una venta. La lista y hasta que dia salen vienen en datos.json
$ConsF = Join-Path $Aqui 'consejos-vistos.txt'; $script:Co = $null; $script:CoPausa = $false; $script:CoAt = (Get-Date).AddMinutes(2); if ($Cfg.prueba) { $script:CoAt = Get-Date }
function ConsejoToca($hoy) {   # da el que sigue, o nada si hoy ya salio uno, ya se acabaron o ya paso la semana
  if (-not $Datos -or -not $Datos.consejos -or $hoy -gt [string]$Datos.consejos.hasta) { return $null }
  $vi = @(); if ([IO.File]::Exists($ConsF)) { $vi = @([IO.File]::ReadAllLines($ConsF)) }; if (@($vi | Where-Object { $_.StartsWith($hoy) }).Count) { return $null }
  $rl = $(if ($Vend) { 'v' } else { 'g' }); foreach ($c in @($Datos.consejos.lista)) { if (@('*', $rl) -contains [string]$c.para -and -not @($vi | Where-Object { $_.EndsWith("|$($c.id)") }).Count) { return $c } }; return $null
}
function ConsejoCuadro($t) {
  $b = Xaml "<Window $NS Title=`"Principales funciones`" WindowStyle=`"None`" AllowsTransparency=`"True`" Background=`"Transparent`" Topmost=`"True`" ResizeMode=`"NoResize`" ShowInTaskbar=`"False`" ShowActivated=`"False`" SizeToContent=`"WidthAndHeight`" WindowStartupLocation=`"Manual`" FontFamily=`"$Letra`" UseLayoutRounding=`"True`"><Border Width=`"400`" Background=`"#FFFFFF`" CornerRadius=`"14`" BorderBrush=`"#CBD5DC`" BorderThickness=`"1`" RenderOptions.ClearTypeHint=`"Enabled`"><StackPanel><Border Background=`"#1590CC`" CornerRadius=`"13,13,0,0`" Padding=`"22,12,10,12`"><Grid><TextBlock Text=`"Principales funciones`" FontSize=`"18`" FontWeight=`"SemiBold`" Foreground=`"#FFFFFF`" VerticalAlignment=`"Center`"/><Button x:Name=`"X`" AutomationProperties.Name=`"Cerrar`" HorizontalAlignment=`"Right`" VerticalAlignment=`"Center`"/></Grid></Border><TextBlock x:Name=`"T`" FontSize=`"16`" LineHeight=`"24`" Foreground=`"#55626D`" TextWrapping=`"Wrap`" Margin=`"22,18,22,22`"/></StackPanel></Border></Window>"
  $x = $b.FindName('X'); $x.Style = $script:W.FindResource('Cierra'); [void]$x.ApplyTemplate(); $pa = $x.Template.FindName('b', $x); if ($pa) { $pa.Child.Stroke = Pincel '#FFFFFF' }
  $x.add_Click({ $script:Co.Hide(); Log 'consejo: cerrado' }); $b.add_MouseLeftButtonDown({ try { $script:Co.DragMove() } catch {} }); $b.add_Closing({ param($s, $e) if (-not $script:Salir) { $e.Cancel = $true } })
  $esc = [math]::Max(1.0, [math]::Min(1.35, [Windows.SystemParameters]::WorkArea.Height / 720)); $b.Content.LayoutTransform = New-Object Windows.Media.ScaleTransform $esc, $esc
  $b.FindName('T').Text = [string]$t; $script:Co = $b; $b.Left = -20000; $b.Show(); $a = [Windows.SystemParameters]::WorkArea; $b.Left = $a.Right - $b.ActualWidth - 20; $b.Top = $a.Bottom - 100 - $b.ActualHeight
}
function ConsejoVe {
  if ($script:Co -and $script:Co.IsVisible) { if ($script:Activa) { $script:Co.Hide(); $script:CoPausa = $true }; return }; if ($script:CoPausa -and -not $script:Activa) { $script:CoPausa = $false; $script:Co.Show(); return }   # si abren otro cuadro se quita y luego regresa
  if ((Get-Date) -lt $script:CoAt) { return }; $script:CoAt = (Get-Date).AddSeconds(30); $h = (Get-Date).Hour
  if ($script:Activa -or ($script:As -and $script:As.IsVisible) -or (-not $Cfg.prueba -and ($h -lt 10 -or $h -ge 19))) { return }
  $hoy = (Get-Date).ToString('yyyy-MM-dd'); $c = ConsejoToca $hoy; if (-not $c) { return }
  [IO.File]::AppendAllText($ConsF, "$hoy|$($c.id)`r`n", $Utf8); ConsejoCuadro $c.t; Log "consejo del dia: $($c.id)"
}
# ---------- chat con Ana en las compus de oficina y de gerente (Fer 26-dic: «un chat chiquito en la pc asi como el cuadro de ventas, porque asi no te ignoran») ----------
# El agente deja chat.json (toda la platica). Burbuja igual que la de Pendientes: se pica para abrir y para cerrar, y se puede arrastrar. Un mensaje nuevo lo abre solo, sin quitarle el teclado a nadie; cerrado, la burbuja dice cuantos hay sin leer
# En oficinas siempre esta; en agencias solo si hay mensajes de las ultimas 24 h. Con una venta en curso se quita y luego regresa
$ChF = Join-Path $Aqui 'chat.json'; $ChM = Join-Path $Aqui 'chat-mini.txt'; $ChV = Join-Path $Aqui 'chat-vistos.txt'; $ChP = Join-Path $Aqui 'chat-burbuja.txt'; $script:Ch = $null; $script:ChB = $null; $script:ChAt = Get-Date; $script:ChH = ''; $script:ChMios = New-Object Collections.ArrayList; $script:ChUlt = ''
$script:ChL = @(); $script:ChYa = @{}; if (Test-Path $ChV) { foreach ($x in [IO.File]::ReadAllLines($ChV)) { if ($x) { $script:ChYa[$x] = 1 } } }; $script:ChSal = @{}; $script:ChToco = $false; $script:ChDesde = [datetime]::MaxValue; $script:ChMov = $false; $script:ChArr = $false; $script:ChTira = $false; $script:ChMal = 0; $script:ChRevAt = [datetime]::MinValue; $script:ChOk = $false; $script:ChDg = ''; $script:ChBk = ''; $script:ChBt = [datetime]::MinValue; $script:ChTap = 0
# Sergio (Fer 26-dic): el programa dijo «en pantalla» y el no vio nada. Ahora se le pregunta a Windows donde quedo: visible, dentro de un monitor, en este escritorio y sin algo encima
if (-not ('NmC' -as [type])) { Add-Type -TypeDefinition @'
using System;using System.Text;using System.Diagnostics;using System.Runtime.InteropServices;
public static class NmC{[StructLayout(LayoutKind.Sequential)]struct R{public int l,t,r,b;}[StructLayout(LayoutKind.Sequential)]struct P{public int x,y;}[StructLayout(LayoutKind.Sequential)]struct MI{public int s;public R m,w;public uint f;}[StructLayout(LayoutKind.Sequential)]struct L{public uint s,t;}
 [DllImport("user32.dll")]static extern bool IsWindowVisible(IntPtr h);[DllImport("user32.dll")]static extern bool GetWindowRect(IntPtr h,out R r);[DllImport("user32.dll")]static extern int GetWindowLong(IntPtr h,int i);[DllImport("user32.dll")]static extern IntPtr MonitorFromRect(ref R r,uint f);[DllImport("user32.dll")]static extern bool GetMonitorInfo(IntPtr m,ref MI i);
 [DllImport("user32.dll")]static extern int GetSystemMetrics(int i);[DllImport("user32.dll")]static extern IntPtr WindowFromPoint(P p);[DllImport("user32.dll")]static extern IntPtr GetAncestor(IntPtr h,uint f);[DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);[DllImport("user32.dll")]static extern bool GetLastInputInfo(ref L l);
 [DllImport("user32.dll")]static extern bool SetWindowPos(IntPtr h,IntPtr a,int x,int y,int w,int z,uint f);[DllImport("dwmapi.dll")]static extern int DwmGetWindowAttribute(IntPtr h,int a,out int v,int n);[DllImport("kernel32.dll")]static extern uint WTSGetActiveConsoleSessionId();
 public static double Quieto(){var l=new L{s=8};GetLastInputInfo(ref l);return unchecked((uint)Environment.TickCount-l.t)/1000.0;}
 // [bien, a la vista aunque algo la tape, dato corto para el aviso]
 public static object[] Ve(IntPtr h){R r;GetWindowRect(h,out r);bool v=IsWindowVisible(h);int c=0;try{DwmGetWindowAttribute(h,14,out c,4);}catch{}bool top=(GetWindowLong(h,-20)&8)!=0;var i=new MI{s=Marshal.SizeOf(typeof(MI))};var m=MonitorFromRect(ref r,0);bool den=false;if(m!=IntPtr.Zero&&GetMonitorInfo(m,ref i))den=r.l>=i.m.l-12&&r.t>=i.m.t-12&&r.r<=i.m.r+12&&r.b<=i.m.b+12&&r.r-r.l>20;
  string en="";var w=WindowFromPoint(new P{x=(r.l+r.r)/2,y=(r.t+r.b)/2});var a=w==IntPtr.Zero?w:GetAncestor(w,2);if(a!=h){en="nada";if(a!=IntPtr.Zero){uint p;GetWindowThreadProcessId(a,out p);en="otro";try{en=Process.GetProcessById((int)p).ProcessName;}catch{}}}
  bool vi=v&&c==0&&den&&top;int se=0;try{se=Process.GetCurrentProcess().SessionId;}catch{}
  return new object[]{vi&&en=="",vi,string.Format("{0} v{1}c{2}t{3} r{4},{5},{6},{7} m{8}:{9},{10},{11},{12} s{13}/{14} q{15}{16}",vi&&en==""?1:0,v?1:0,c,top?1:0,r.l,r.t,r.r,r.b,GetSystemMetrics(80),i.m.l,i.m.t,i.m.r,i.m.b,se,(int)WTSGetActiveConsoleSessionId(),(int)Quieto(),en==""?"":" encima:"+en)};}
 [DllImport("user32.dll")]static extern IntPtr GetWindow(IntPtr h,uint c);[DllImport("user32.dll")]static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);public static bool Quita(IntPtr h){var d=GetWindow(h,6);if(d==IntPtr.Zero||d==h)return false;PostMessage(d,0x10,IntPtr.Zero,IntPtr.Zero);return true;}[DllImport("user32.dll")]static extern bool EnableWindow(IntPtr h,bool b);public static void Usable(IntPtr h){EnableWindow(h,true);}
 public static void Sube(IntPtr h){SetWindowPos(h,new IntPtr(-1),0,0,0,0,0x0053);}
 public static void Trae(IntPtr h){var i=new MI{s=Marshal.SizeOf(typeof(MI))};var z=new R{l=0,t=0,r=1,b=1};GetMonitorInfo(MonitorFromRect(ref z,1),ref i);R r;GetWindowRect(h,out r);SetWindowPos(h,new IntPtr(-1),i.w.r-(r.r-r.l)-16,i.w.b-(r.b-r.t)-90,0,0,0x0051);}
}
'@ }
function MsVa($op, $id, $x) { [IO.File]::WriteAllText((Join-Path $Aqui ('mensaje-va-' + (Get-Date).Ticks + '.json')), (@{ op = $op; id = $id; x = $x; c = [string]$script:ChCta } | ConvertTo-Json -Compress), $Utf8); Start-Sleep -Milliseconds 2 }
# ---------- archivos en el chat (Fer 26-dic: «que en ese cuadro de chat puedan adjuntar imagenes y documentos para evitar que te lo tenga que mandar por wats») ----------
# Aqui solo se copian a la carpeta «adjuntos» y se ensena como van; los sube y los baja agente.ps1 aparte, para no estorbar a las ventas. <id>.json = falta subirlo, .mal = no se pudo (se intenta otra vez solo), nada = ya esta
# baja-<id>.json = falta bajar lo que mando Ana, baja-<id>.ok = donde quedo. Nunca se abre nada que no pidan con el boton
$AdD = Join-Path $Base 'adjuntos'; $AdRe = '\.(jpe?g|png|webp|pdf|xlsx|xls|docx|csv|txt)$'; $AdMb = 10485760
$script:ChAdj = New-Object Collections.ArrayList; $script:ChAdN = 0; $script:ChAdS = ''; $script:ChDlg = $false; $script:ChErr = ''; $script:ChCta = ''; $script:ChTi = ''; $script:ChEsp = 0; $script:ChAbreId = ''; $script:ChAbreAt = [datetime]::MinValue
try {   # si algo falla aqui, el programa de ventas prende igual
  New-Item -ItemType Directory -Force -Path $AdD | Out-Null; Remove-Item (Join-Path $AdD 'tmp-*') -Force -ErrorAction SilentlyContinue
  foreach ($x in [IO.Directory]::GetFiles($AdD, 's*')) { if ($x -notlike '*.json' -and -not [IO.File]::Exists([IO.Path]::ChangeExtension($x, '.json'))) { [IO.File]::Delete($x) } }   # se apago a la mitad: nada queda suelto
  foreach ($x in [IO.Directory]::GetFiles($AdD, 's*.json')) { $j = LeeJson $x; if ($j -and $j.id) { [void]$script:ChMios.Add(@{ id = [string]$j.id; s = 1; x = ''; t = [double]$j.t; a = @{ n = [string]$j.n; z = [double]$j.z; s = 1 } }) } }   # lo que faltaba por subir antes de apagar
} catch { Log "chat: archivos: $($_.Exception.GetType().Name)" }
$AdCopia = {   # aparte, para que un archivo pesado o una memoria lenta no detengan nada. Se puede aunque este abierto en Excel
  param($a); $k = $a.k
  try {
    $i = [IO.File]::Open($a.de, 'Open', 'Read', 'ReadWrite, Delete'); $im = $a.de -match '\.(jpe?g|png)$'
    try { $z = $i.Length; if (-not $z) { return @{ k = $k; er = 'Ese archivo está vacío.' } }; if ($z -gt $(if ($im) { 41943040 } else { 10485760 })) { return @{ k = $k; er = 'Ese archivo pesa más de 10 MB.' } }; $o = [IO.File]::Create($a.a); try { $i.CopyTo($o) } finally { $o.Close() } } finally { $i.Close() }
    $i = [IO.File]::OpenRead($a.a); $b = New-Object byte[] 1024; $n = $i.Read($b, 0, 1024); $i.Close(); $c = [Text.Encoding]::GetEncoding(28591).GetString($b, 0, $n); $x = [IO.Path]::GetExtension($a.de).ToLower()
    $ok = $(switch -regex ($x) { '^\.(jpe?g|png|webp)$' { $c -match '^(\xFF\xD8\xFF|\x89PNG|RIFF[\s\S]{4}WEBP)' } '^\.pdf$' { $c.Contains('%PDF-') } '^\.(xlsx|docx)$' { $c -cmatch '^PK\x03\x04' } '^\.xls$' { $c -match '^\xD0\xCF\x11\xE0' } default { $c -match '^(\xFF\xFE|\xFE\xFF)' -or ($c -cnotmatch '^(PK\x03|%PDF|\xD0\xCF)' -and -not $c.Contains([string][char]0)) } })
    if (-not $ok) { return @{ k = $k; er = 'Ese archivo está dañado o no es lo que dice.' } }; return @{ k = $k; z = $z }
  } catch { return @{ k = $k; er = 'No se pudo leer ese archivo.' } }
}
function AdKb($z) { $z = [double]$z; if ($z -ge 1048576) { return ($z / 1048576).ToString('0.0', $CulMx) + ' MB' }; return ([math]::Max(1, [math]::Round($z / 1024))).ToString() + ' KB' }
function AdDi($t) { $w = $script:Ch.FindName('W'); $w.Text = $t; $w.Visibility = $(if ($t) { 'Visible' } else { 'Collapsed' }) }
function AdQuita($k) { foreach ($x in @($script:ChAdj)) { if ($x.k -eq $k) { $script:ChAdj.Remove($x); Remove-Item $x.f -Force -ErrorAction SilentlyContinue } }; AdPinta }
function AdMete($n, $de) {   # $de = archivo que eligieron; vacio = ya esta puesto (captura)
  if ($script:ChAdj.Count -ge 5) { AdDi 'Máximo 5 archivos por envío.'; return $null }; $script:ChAdN++; $k = "$($script:ChAdN)"; [void][IO.Directory]::CreateDirectory($AdD); $f = Join-Path $AdD ('tmp-' + (Get-Date).Ticks + "-$k" + [IO.Path]::GetExtension($n).ToLower())
  $x = @{ k = $k; n = $n; f = $f; z = 0; ok = $false }; [void]$script:ChAdj.Add($x)
  if ($de) { Fondo $AdCopia @{ k = $k; de = $de; a = $f } { param($r, $e) if (-not $r) { $r = @{ er = 'No se pudo leer ese archivo.' } }; foreach ($q in @($script:ChAdj)) { if ($q.k -eq $r.k) { if ($r.er) { AdQuita $q.k; AdDi $r.er } else { $q.z = $r.z; $q.ok = $true; AdPinta } } } } }; return $x
}
function ChAgrega($l) { $script:ChToco = $true; AdDi ''; foreach ($p in @($l)) { if (-not $p) { continue }; if ([IO.Directory]::Exists($p) -or $p -notmatch $AdRe) { AdDi 'Ese tipo no se puede. Sirven fotos, PDF, Excel, Word, csv y txt.'; continue }; if (-not (AdMete ([IO.Path]::GetFileName($p)) $p)) { break } }; AdPinta }
function ChCaptura {   # Ctrl+V de una captura
  $i = [Windows.Clipboard]::GetImage(); if (-not $i) { return $false }; $script:ChToco = $true; AdDi ''; $x = AdMete ('captura ' + (Get-Date).ToString('H-mm-ss') + '.png') ''; if (-not $x) { return $true }
  $c = New-Object Windows.Media.Imaging.FormatConvertedBitmap $i, ([Windows.Media.PixelFormats]::Bgr24), $null, 0; $e = New-Object Windows.Media.Imaging.PngBitmapEncoder; $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($c)); $o = [IO.File]::Create($x.f); try { $e.Save($o); $x.z = $o.Length } finally { $o.Close() }; $x.ok = $true; AdPinta; return $true
}
function ChPega { try { if ([Windows.Clipboard]::ContainsFileDropList()) { ChAgrega @([Windows.Clipboard]::GetFileDropList()); return $true }; if ([Windows.Clipboard]::ContainsImage() -and -not [Windows.Clipboard]::ContainsText()) { return (ChCaptura) } } catch { Log "chat: no se pudo pegar ($($_.Exception.Message))"; AdDi 'No se pudo pegar. Intenta otra vez.' }; return $false }
function ChClip {
  if ($script:ChDlg) { return }; $script:ChToco = $true; ChVistos; $script:ChDlg = $true
  try { $d = New-Object Microsoft.Win32.OpenFileDialog; $d.Multiselect = $true; $d.Title = 'Adjuntar'; $d.Filter = 'Fotos y documentos|*.jpg;*.jpeg;*.png;*.webp;*.pdf;*.xlsx;*.xls;*.docx;*.csv;*.txt'; if ($d.ShowDialog($script:Ch)) { ChAgrega $d.FileNames } } catch { Log "chat: elegir archivo: $($_.Exception.Message)" } finally { $script:ChDlg = $false; [NmC]::Usable((ChHwnd $script:Ch)) }
}
function ChBoton { $l = @($script:ChAdj); $script:Ch.FindName('E').IsEnabled = ([bool]$script:Ch.FindName('X').Text.Trim() -or $l.Count) -and -not @($l | Where-Object { -not $_.ok }).Count }
function AdPinta {   # lo que se va a mandar, arriba de donde se escribe
  if (-not $script:Ch) { return }; $p = $script:Ch.FindName('A'); $p.Children.Clear()
  foreach ($x in @($script:ChAdj)) {
    $b = New-Object Windows.Controls.Border; $b.CornerRadius = '8'; $b.Background = Pincel '#EBF1F5'; $b.Margin = '0,0,0,5'; $b.Padding = '10,0,0,0'; $g = New-Object Windows.Controls.DockPanel; $b.Child = $g
    $m = New-Object Windows.Controls.Button; $m.Style = $script:W.FindResource('Cierra'); $m.Width = 30; $m.Height = 30; $m.Tag = $x.k; [Windows.Automation.AutomationProperties]::SetName($m, "Quitar $($x.n)"); $m.LayoutTransform = New-Object Windows.Media.ScaleTransform 0.85, 0.85; $m.add_Click({ param($s, $e) AdDi ''; AdQuita $s.Tag }); [Windows.Controls.DockPanel]::SetDock($m, 'Right'); [void]$g.Children.Add($m)
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $x.n; $t.FontSize = 13; $t.Foreground = Pincel '#17212B'; $t.TextTrimming = 'CharacterEllipsis'; $t.VerticalAlignment = 'Center'; [void]$g.Children.Add($t); [void]$p.Children.Add($b)
  }
  ChBoton
}
function AdEstado($id) {   # va, mal o listo
  $f = Join-Path $AdD $id; if (-not [IO.File]::Exists("$f.mal")) { if ([IO.File]::Exists("$f.json")) { return 'va', '' }; return 'listo', '' }; $m = ''; try { $m = [IO.File]::ReadAllText("$f.mal") } catch {}; return 'mal', $m
}
function AdOtra($id) { try { [IO.File]::Delete((Join-Path $AdD "$id.mal")) } catch {}; ChPinta 1 }
function AdYaBajo($id) { $f = Join-Path $AdD "baja-$id.ok"; if ([IO.File]::Exists($f)) { try { $p = [IO.File]::ReadAllText($f, $Utf8).Trim(); if ([IO.File]::Exists($p) -and $p -match $AdRe) { return $p } } catch {} }; return '' }
function AdAbre($id, $n) {   # se baja a Descargas y se abre con el programa de siempre, solo porque lo pidieron
  if ($id -notmatch '^m\d{13,16}$') { return }; $p = AdYaBajo $id; if ($p) { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $p + '"'); Log 'chat: abrieron un archivo'; return }
  $f = Join-Path $AdD "baja-$id"; [IO.File]::Delete("$f.ok"); [IO.File]::Delete("$f.mal"); [IO.File]::WriteAllText("$f.json", (@{ id = $id; n = $n } | ConvertTo-Json -Compress), $Utf8); $script:ChAbreId = $id; $script:ChAbreAt = Get-Date; ChPinta 1
}
function AdVe {   # cambio algo en la carpeta: se vuelve a pintar; y si acaban de picar Abrir, se abre al terminar de bajar
  if (-not [IO.Directory]::Exists($AdD)) { return }; $s = ''; foreach ($x in (New-Object IO.DirectoryInfo $AdD).GetFiles()) { if ($x.Extension -ne '.parte' -and $x.Name -notlike 'tmp-*') { $s += "$($x.Name)$($x.LastWriteTimeUtc.Ticks)|" } }; if ($s -ne $script:ChAdS) { $pr = -not $script:ChAdS; $script:ChAdS = $s; if (-not $pr -or $s) { ChPinta 1 } }
  if ($script:ChAbreId -and (AdYaBajo $script:ChAbreId)) { $id = $script:ChAbreId; $script:ChAbreId = ''; if (((Get-Date) - $script:ChAbreAt).TotalSeconds -lt 90) { AdAbre $id '' } }
}
function AdTarjeta($m) {   # nombre, tamano y como va
  $s = New-Object Windows.Controls.StackPanel; $t = New-Object Windows.Controls.TextBlock; $t.Text = [string]$m.a.n; $t.TextWrapping = 'Wrap'; $t.FontSize = 14; $t.FontWeight = 'SemiBold'; $t.Foreground = Pincel '#17212B'; [void]$s.Children.Add($t)
  $id = [string]$m.id; $k = AdKb $m.a.z; $bt = ''; $col = '#55626D'
  if ($m.s) { $q = AdEstado $id; $e = $(if ($q[0] -eq 'va') { 'Subiendo…' } elseif ($q[0] -eq 'listo') { 'Listo' } elseif ($q[1] -match '^no grande') { 'No se pudo: pesa más de 10 MB' } elseif ($q[1] -like 'no perdido*') { 'No se pudo, mándalo otra vez' } elseif ($q[1] -like 'no*') { 'No se pudo: ese archivo no se recibe' } else { $bt = 'Reintentar'; 'No se pudo' }); if ($q[0] -eq 'mal') { $col = '#B3341F' } }
  else { $q = AdEstado "baja-$id"; $e = ''; $bt = 'Abrir'; if ($q[0] -eq 'va') { $e = 'Bajando…'; $bt = '' } elseif ($q[0] -eq 'mal') { $col = '#B3341F'; if ($q[1] -like 'no*') { $e = 'Ya no está, pídelo otra vez'; $bt = '' } else { $e = 'No se pudo'; $bt = 'Reintentar' } } elseif (AdYaBajo $id) { $e = 'Está en Descargas' } }
  $t = New-Object Windows.Controls.TextBlock; $t.Text = $(if ($e) { "$k · $e" } else { $k }); $t.FontSize = 12.5; $t.Foreground = Pincel $col; $t.TextWrapping = 'Wrap'; $t.Margin = '0,2,0,0'; [void]$s.Children.Add($t)
  if ($bt) { $b = New-Object Windows.Controls.Button; $b.Style = $script:W.FindResource('Chico'); $b.Content = $bt; $b.Height = 32; $b.HorizontalAlignment = 'Left'; $b.Margin = '0,8,0,2'; $b.Tag = @($id, [string]$m.a.n, $bt, [bool]$m.s); [Windows.Automation.AutomationProperties]::SetName($b, "$bt $($m.a.n)")
    $b.add_Click({ param($s, $e) $a = $s.Tag; $script:ChToco = $true; try { if ($a[2] -eq 'Abrir') { AdAbre $a[0] $a[1] } elseif ($a[3]) { AdOtra $a[0] } else { $script:ChAbreId = $a[0]; $script:ChAbreAt = Get-Date; AdOtra "baja-$($a[0])" } } catch { Log "chat: archivo: $($_.Exception.Message)" } }); [void]$s.Children.Add($b) }
  return $s
}
function ChOfi { return [IO.File]::Exists((Join-Path $Base 'oficina.txt')) }
function ChHwnd($w) { return (New-Object Windows.Interop.WindowInteropHelper $w).Handle }
function ChPon($w, $x, $y) { if ([math]::Abs($w.Left - $x) + [math]::Abs($w.Top - $y) -gt 0.6) { $w.Left = $x; $w.Top = $y } }
function ChLugar {   # la burbuja junto a la de Pendientes, y el cuadro arriba de su burbuja; nunca encima de otro cuadro del programa
  if ($script:ChArr) { return }; $a = [Windows.SystemParameters]::WorkArea; $x = $a.Right - 80; $y = $a.Bottom - 84
  try { if ([IO.File]::Exists($ChP)) { $p = [IO.File]::ReadAllText($ChP) -split '\|'; if ($p.Count -eq 2) { $x = [double]::Parse($p[0], $Inv); $y = [double]::Parse($p[1], $Inv) } } } catch {}
  $x = [math]::Max($a.Left, [math]::Min($a.Right - 64, $x)); $y = [math]::Max($a.Top, [math]::Min($a.Bottom - 64, $y))
  if ($script:Bur -and -not (ChOfi) -and [math]::Abs($x - $script:Bur.Left) -lt 64 -and [math]::Abs($y - $script:Bur.Top) -lt 64) { $x = $script:Bur.Left - 66; $y = $script:Bur.Top; if ($x -lt $a.Left) { $x = $script:Bur.Left + 66 } }
  ChPon $script:ChB $x $y; if ($script:ChMov -or -not $script:Ch.IsVisible) { return }
  $w = $script:Ch.Width; $h = $script:Ch.Height; $i = [math]::Max($a.Left + 4, [math]::Min($a.Right - $w - 14, $x + 64 - $w)); $s = $y - $h - 4; if ($s -lt $a.Top) { $s = [math]::Min($a.Bottom - $h - 4, $y + 68) }; if ($s -lt $a.Top) { $s = $a.Top }
  foreach ($o in $script:As, $script:Co) { if ($o -and $o.IsVisible -and $o.Left -gt -9000 -and $o.Left -lt $i + $w -and $o.Left + $o.ActualWidth -gt $i -and $o.Top -lt $s + $h -and $o.Top + $o.ActualHeight -gt $s -and $o.Left - $w - 10 -ge $a.Left) { $i = $o.Left - $w - 10 } }
  ChPon $script:Ch $i $s
}
function ChArma {
  $b = Xaml "<Window $NS Title=`"Ana`" WindowStyle=`"None`" AllowsTransparency=`"True`" Background=`"Transparent`" Topmost=`"True`" ResizeMode=`"NoResize`" ShowInTaskbar=`"False`" ShowActivated=`"False`" Width=`"356`" Height=`"456`" WindowStartupLocation=`"Manual`" FontFamily=`"$Letra`" UseLayoutRounding=`"True`"><Border Background=`"#FFFFFF`" CornerRadius=`"14`" BorderBrush=`"#CBD5DC`" BorderThickness=`"1`"><Grid><Grid.RowDefinitions><RowDefinition Height=`"Auto`"/><RowDefinition/><RowDefinition Height=`"Auto`"/></Grid.RowDefinitions><Border x:Name=`"H`" Background=`"#1590CC`" CornerRadius=`"13,13,0,0`" Padding=`"16,6,6,6`"><Grid><TextBlock x:Name=`"T`" Text=`"Ana`" FontSize=`"16`" FontWeight=`"SemiBold`" Foreground=`"#FFFFFF`" VerticalAlignment=`"Center`" TextTrimming=`"CharacterEllipsis`" Margin=`"0,0,42,0`"/><Button x:Name=`"M`" AutomationProperties.Name=`"Cerrar`" HorizontalAlignment=`"Right`" VerticalAlignment=`"Center`"/></Grid></Border><ScrollViewer x:Name=`"S`" Grid.Row=`"1`" VerticalScrollBarVisibility=`"Auto`" Padding=`"12,10,8,4`"><StackPanel x:Name=`"P`"/></ScrollViewer><Border Grid.Row=`"2`" BorderBrush=`"#E3E9ED`" BorderThickness=`"0,1,0,0`" Padding=`"10,10,10,10`"><Grid><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width=`"44`"/><ColumnDefinition Width=`"96`"/></Grid.ColumnDefinitions><Grid.RowDefinitions><RowDefinition Height=`"Auto`"/><RowDefinition Height=`"Auto`"/></Grid.RowDefinitions><StackPanel Grid.ColumnSpan=`"3`"><TextBlock x:Name=`"W`" FontSize=`"12.5`" Foreground=`"#B3341F`" TextWrapping=`"Wrap`" Margin=`"2,0,2,7`" Visibility=`"Collapsed`"/><StackPanel x:Name=`"A`"/></StackPanel><Button x:Name=`"L`" Grid.Row=`"1`" Grid.Column=`"1`" AutomationProperties.Name=`"Adjuntar`" ToolTip=`"Adjuntar`" VerticalAlignment=`"Bottom`" HorizontalAlignment=`"Center`"/><TextBox x:Name=`"X`" Grid.Row=`"1`" AutomationProperties.Name=`"Escribe aquí`" MinHeight=`"40`" MaxHeight=`"96`" MaxLength=`"1400`" AcceptsReturn=`"True`" TextWrapping=`"Wrap`" VerticalScrollBarVisibility=`"Auto`" FontSize=`"14.5`" Padding=`"8,8`" BorderBrush=`"#CBD5DC`"/><TextBlock x:Name=`"G`" Grid.Row=`"1`" Text=`"Escribe aquí`" FontSize=`"14.5`" Foreground=`"#8A97A1`" Margin=`"13,10,0,0`" IsHitTestVisible=`"False`"/><Button x:Name=`"E`" Grid.Row=`"1`" Grid.Column=`"2`" Content=`"Enviar`" IsEnabled=`"False`" VerticalAlignment=`"Bottom`"/></Grid></Border></Grid></Border></Window>"
  $e = $b.FindName('E'); $e.Style = $script:W.FindResource('Azul'); $e.Height = 40; $e.FontSize = 14; $e.Padding = '0'
  $m = $b.FindName('M'); $m.Style = $script:W.FindResource('Cierra'); [void]$m.ApplyTemplate(); $pa = $m.Template.FindName('b', $m); if ($pa) { $pa.Child.Stroke = Pincel '#FFFFFF' }; $m.add_Click({ ChCierra })
  $l = $b.FindName('L'); $l.Style = $script:W.FindResource('Cierra'); $l.Height = 40; [void]$l.ApplyTemplate(); $pa = $l.Template.FindName('b', $l); if ($pa) { $pa.Child.Data = [Windows.Media.Geometry]::Parse('M15.5,8 L8.6,14.9 C6.7,16.8 3.8,16.8 2,15 C0.2,13.2 0.2,10.3 2.1,8.4 L8.9,1.6 C10.2,0.3 12.2,0.3 13.4,1.5 C14.6,2.7 14.6,4.7 13.3,6 L6.8,12.5 C6.1,13.2 5.1,13.2 4.5,12.6 C3.9,12 3.9,11 4.6,10.3 L10.4,4.5'); $pa.Child.StrokeThickness = 1.6 }; $l.add_Click({ ChClip })
  $b.AllowDrop = $true; $b.add_PreviewDragOver({ param($s, $e) $h = $e.Data.GetDataPresent([Windows.DataFormats]::FileDrop); if ($h) { $e.Effects = 'Copy'; $e.Handled = $true } }); $b.add_PreviewDrop({ param($s, $e) if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) { $e.Handled = $true; try { ChAgrega $e.Data.GetData([Windows.DataFormats]::FileDrop) } catch { Log "chat: soltar: $($_.Exception.Message)" } } })
  $b.FindName('H').add_MouseLeftButtonDown({ $script:ChMov = $true; try { $script:Ch.DragMove() } catch {} }); $b.add_PreviewMouseDown({ $script:ChToco = $true })
  $b.FindName('X').add_TextChanged({ param($s, $e) ChBoton; $script:Ch.FindName('G').Visibility = $(if ($s.Text) { 'Collapsed' } else { 'Visible' }); if ($s.Text) { $script:ChToco = $true } })
  $b.FindName('X').add_PreviewKeyDown({ param($s, $e) if ($e.Key -eq 'Return' -and -not ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift)) { $e.Handled = $true; ChEnvia } elseif ($e.Key -eq 'V' -and [Windows.Input.Keyboard]::Modifiers -eq [Windows.Input.ModifierKeys]::Control) { if (ChPega) { $e.Handled = $true } } })
  $e.add_Click({ ChEnvia }); $b.add_Closing({ param($s, $e) if (-not $script:Salir -and -not $script:ChTira) { $e.Cancel = $true } }); $script:Ch = $b; AdPinta
  $c = Xaml "<Window $NS Title=`"Chat con Ana`" WindowStyle=`"None`" AllowsTransparency=`"True`" Background=`"Transparent`" Topmost=`"True`" ResizeMode=`"NoResize`" ShowInTaskbar=`"False`" ShowActivated=`"False`" Width=`"64`" Height=`"64`" WindowStartupLocation=`"Manual`" FontFamily=`"$Letra`" UseLayoutRounding=`"True`"><Grid x:Name=`"G`" Cursor=`"Hand`" AutomationProperties.Name=`"Abrir chat con Ana`" RenderTransformOrigin=`"0.5,0.5`"><Grid.RenderTransform><ScaleTransform x:Name=`"Z`"/></Grid.RenderTransform><Ellipse Width=`"60`" Height=`"60`" Fill=`"#0A0F1C26`" Margin=`"0,3,0,0`"/><Ellipse Width=`"55`" Height=`"55`" Fill=`"#160F1C26`" Margin=`"0,3,0,0`"/><Ellipse x:Name=`"C`" Width=`"50`" Height=`"50`" Fill=`"#1590CC`"/><TextBlock Text=`"Ana`" FontSize=`"15`" FontWeight=`"SemiBold`" Foreground=`"#FFFFFF`" HorizontalAlignment=`"Center`" VerticalAlignment=`"Center`"/><Border x:Name=`"N`" MinWidth=`"22`" Height=`"22`" CornerRadius=`"11`" Padding=`"5,0,5,0`" Background=`"#D8402B`" BorderBrush=`"#FFFFFF`" BorderThickness=`"2`" HorizontalAlignment=`"Right`" VerticalAlignment=`"Top`" Margin=`"0,2,2,0`" Visibility=`"Collapsed`"><TextBlock x:Name=`"NT`" FontSize=`"11.5`" FontWeight=`"SemiBold`" Foreground=`"#FFFFFF`" HorizontalAlignment=`"Center`" VerticalAlignment=`"Center`"/></Border></Grid></Window>"
  $c.add_MouseEnter({ $script:ChB.FindName('C').Fill = Pincel '#107DB3' }); $c.add_MouseLeave({ $script:ChB.FindName('C').Fill = Pincel '#1590CC' })
  $c.add_MouseLeftButtonDown({ $b = $script:ChB; $x = $b.Left; $y = $b.Top; $script:ChArr = $true; try { $b.DragMove() } catch {}; $script:ChArr = $false
      if ([math]::Abs($b.Left - $x) + [math]::Abs($b.Top - $y) -lt 5) { $script:ChToco = $true; if ($script:Ch.IsVisible) { ChCierra } else { Log 'chat: lo abrieron'; ChAbre; [void]$script:Ch.Activate(); [void]$script:Ch.FindName('X').Focus() } } else { $script:ChMov = $false; try { [IO.File]::WriteAllText($ChP, $b.Left.ToString($Inv) + '|' + $b.Top.ToString($Inv)) } catch {}; ChLugar } })
  $c.add_Closing({ param($s, $e) if (-not $script:Salir -and -not $script:ChTira) { $e.Cancel = $true } }); $script:ChB = $c
}
function ChSube($h) { [NmC]::Sube($h); if ($script:W -and $script:W.IsVisible) { [NmC]::Sube((ChHwnd $script:W)) } }   # si esta abierto Pendientes, el chat va atras: nunca lo tapa
function ChRehace {   # Windows la dejo en otro escritorio o nunca la pinto: se tira y se hace otra
  $x = $script:Ch.FindName('X').Text; $ab = $script:Ch.IsVisible; $script:ChTira = $true; try { $script:Ch.Close(); $script:ChB.Close() } catch {}; $script:ChTira = $false
  ChArma; ChPinta; ChCuenta; ChMuestra $script:ChB; if ($ab) { ChAbre }; if ($x) { $script:Ch.FindName('X').Text = $x }; Log 'chat: se hizo otra vez la ventana'
}
function ChMuestra($w) { if (-not $w.IsVisible) { $w.Left = -20000; $w.Show(); $w.UpdateLayout(); ChLugar; ChSube (ChHwnd $w); $script:ChRevAt = [datetime]::MinValue } }
function ChAbre { if (Test-Path $ChM) { Remove-Item $ChM -Force }; if (-not $script:Ch.IsVisible) { $script:ChDesde = Get-Date; $script:ChMov = $false; ChMuestra $script:Ch }; $script:Ch.FindName('S').ScrollToEnd() }
function ChCierra { [IO.File]::WriteAllText($ChM, (Get-Date).ToString('s')); ChVistos; $script:Ch.Hide(); $script:ChDesde = [datetime]::MaxValue; ChCuenta; Log 'chat: cerrado' }
function ChEsconde { if ($script:Ch.IsVisible) { $script:Ch.Hide(); $script:ChDesde = [datetime]::MaxValue }; if ($script:ChB.IsVisible) { $script:ChB.Hide() } }
$ChSu = $(if ($Vend) { '1' } else { '' }); $ChQ = $(if ($Vend) { 'v' } else { 'g' })   # en la de vendedor el numero lleva un 1 mas: nunca es el mismo que el de la compu de gerente
function ChEnvia {
  $c = $script:Ch.FindName('X'); $x = $c.Text.Trim(); if (-not $script:Ch.FindName('E').IsEnabled) { return }; $script:ChToco = $true; ChVistos; $ms = [long]([DateTime]::UtcNow - [datetime]'1970-01-01').TotalMilliseconds; $id = 's' + $ms + $ChSu
  if ($x) { MsVa 'pnd_ofi_dice' $id $x; [void]$script:ChMios.Add(@{ id = $id; s = 1; x = $x; t = $ms }); $c.Text = ''; Log 'chat: escribieron' }
  $n = 0; foreach ($q in @($script:ChAdj)) { try { $n++; $i = 's' + ($ms + $n) + $ChSu; $d = $i + [IO.Path]::GetExtension($q.f); [IO.File]::Move($q.f, (Join-Path $AdD $d)); $p = Join-Path $AdD "$i.parte"; [IO.File]::WriteAllText($p, (@{ id = $i; n = $q.n; f = $d; z = $q.z; t = $ms + $n; c = [string]$script:ChCta } | ConvertTo-Json -Compress), $Utf8); [IO.File]::Move($p, (Join-Path $AdD "$i.json")); [void]$script:ChMios.Add(@{ id = $i; s = 1; x = ''; t = $ms + $n; a = @{ n = $q.n; z = $q.z; s = 1 } }) } catch { Log "chat: archivo: $($_.Exception.Message)" } }
  if ($n) { $script:ChAdj.Clear(); Log "chat: mandaron $n archivo$(if ($n -gt 1) { 's' })" }; AdDi ''; AdPinta; ChPinta
}
function ChLista { $h = @{}; $o = @($script:ChL); foreach ($m in $o) { $h[[string]$m.id] = 1 }; foreach ($m in @($script:ChMios)) { if ($h[[string]$m.id]) { $script:ChMios.Remove($m) } else { $o += $m } }; return $o }
function ChFaltan { return @($script:ChL | Where-Object { -not $_.s -and -not $script:ChYa[[string]$_.id] }) }
function ChCuenta { $n = @(ChFaltan).Count; $b = $script:ChB.FindName('N'); $script:ChB.FindName('NT').Text = $(if ($n -gt 9) { '9+' } else { [string]$n }); $b.Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' }) }
function ChVistos {   # «visto» de verdad: esta a la vista y alguien lo toco, o lleva 5 s ahi con alguien usando la compu
  if (-not $script:Ch.IsVisible -or -not $script:ChOk) { return }; if (-not $script:ChToco -and (((Get-Date) - $script:ChDesde).TotalSeconds -lt 5 -or [NmC]::Quieto() -gt 20)) { return }
  if (-not $script:ChToco -and [NmC]::Quieto() -lt 0.7 -and $script:ChEsp -lt 3) { $script:ChEsp++; return }; $script:ChEsp = 0   # acaban de mover algo: a la siguiente vuelta ya se sabe si picaron aqui
  $n = 0; foreach ($m in (ChFaltan)) { $script:ChYa[[string]$m.id] = 1; [IO.File]::AppendAllText($ChV, "$($m.id)`r`n"); MsVa 'pnd_ofi_visto' ([string]$m.id) "$($script:ChDg)$(if ($script:ChToco) { ' toco' })"; $n++ }; if ($n) { ChCuenta; Log "chat: visto$(if ($script:ChToco) { ', lo tocaron' })" }
}
function ChRevisa {   # cada 2 s se le pregunta a Windows si de verdad esta en la pantalla; si no, se corrige
  if ((Get-Date) -lt $script:ChRevAt) { return }; $script:ChRevAt = (Get-Date).AddSeconds(2); $ab = $script:Ch.IsVisible; $w = $(if ($ab) { $script:Ch } else { $script:ChB }); $h = ChHwnd $w; $v = [NmC]::Ve($h)
  if ($ab -and $script:ChB.IsVisible -and $v[1]) { $q = [NmC]::Ve((ChHwnd $script:ChB)); if (-not $q[1]) { $v = $q; $h = ChHwnd $script:ChB } }
  $script:ChOk = [bool]$v[0]; $script:ChDg = [string]$v[2]
  # cerrado: la burbuja tiene que verse. Si algo la tapa se vuelve a subir, y se anota donde esta para poder saberlo a distancia
  if (-not $ab) { $k = $script:ChDg -replace ' q\d+', ''; if ($k -ne $script:ChBk -or (Get-Date) -ge $script:ChBt) { $script:ChBk = $k; $script:ChBt = (Get-Date).AddMinutes(1); try { [IO.File]::WriteAllText((Join-Path $Aqui 'chat-lugar.txt'), $k) } catch {} }
    if ($v[1] -and -not $v[0] -and $k -notmatch 'encima:powershell') { $script:ChTap++; if ($script:ChTap % 3 -eq 0) { ChSube $h; if ($script:ChTap -eq 3) { Log "chat: algo tapaba la burbuja ($k)" } } } else { $script:ChTap = 0 } }
  if ($v[1] -and ($v[0] -or -not $ab)) { $script:ChMal = 0; if ($ab) { foreach ($m in (ChFaltan)) { if ($script:ChSal[[string]$m.id] -ne 1) { $script:ChSal[[string]$m.id] = 1; MsVa 'pnd_ofi_sale' ([string]$m.id) $script:ChDg; Log 'chat: en pantalla' } } }; return }
  $script:ChMal++; $n = $script:ChMal; if ($n -le 6 -or $n % 30 -eq 0) { Log "chat: no se ve ($($v[2]))" }
  if ($v[1]) { ChSube $h } elseif ($n -eq 3 -or $n % 60 -eq 0) { ChRehace } elseif ($n -eq 1) { $script:ChMov = $false; ChLugar; ChSube $h } else { $script:ChMov = $true; [NmC]::Trae($h) }
  if ($n -eq 5 -and $ab) { foreach ($m in (ChFaltan)) { if (-not $script:ChSal[[string]$m.id]) { $script:ChSal[[string]$m.id] = 2; MsVa 'pnd_ofi_sale' ([string]$m.id) ([string]$v[2]) } } }
}
function ChPinta($quieto) {
  if (-not $script:Ch) { return }; $sv = $script:Ch.FindName('S'); $y = $sv.VerticalOffset; if ($y -ge $sv.ScrollableHeight - 4) { $quieto = 0 }; $L = @(ChLista); $p = $script:Ch.FindName('P'); $p.Children.Clear(); $dia = ''
  if (-not $L.Count) { $t = New-Object Windows.Controls.TextBlock; $t.Text = 'Aquí me puedes escribir.'; $t.FontSize = 14; $t.Foreground = Pincel '#55626D'; $t.Margin = '4,6,4,6'; [void]$p.Children.Add($t) }
  foreach ($m in $L) {
    $f = ([datetime]'1970-01-01').AddMilliseconds([double]$m.t).ToLocalTime(); $d = $f.ToString('d MMM', $CulMx); if ([double]$m.t -gt 0 -and $d -ne $dia) { $dia = $d; $t = New-Object Windows.Controls.TextBlock; $t.Text = $(if ($f.Date -eq (Get-Date).Date) { 'Hoy' } else { $d }); $t.FontSize = 11.5; $t.Foreground = Pincel '#8A97A1'; $t.HorizontalAlignment = 'Center'; $t.Margin = '0,2,0,8'; [void]$p.Children.Add($t) }
    $b = New-Object Windows.Controls.Border; $b.CornerRadius = '12'; $b.Padding = '12,8,12,8'; $b.MaxWidth = 268; $b.Margin = '0,0,0,2'; $b.HorizontalAlignment = $(if ($m.s) { 'Right' } else { 'Left' }); $b.Background = Pincel $(if ($m.s) { '#D9EEF8' } else { '#F0F3F5' })
    $t = New-Object Windows.Controls.TextBlock; $t.Text = [string]$m.x; $t.TextWrapping = 'Wrap'; $t.FontSize = 14.5; $t.LineHeight = 20; $t.Foreground = Pincel '#17212B'; $b.Child = $t
    if ($m.a) { $z = AdTarjeta $m; if ($m.a.s) { $b.Child = $z } else { $b.Child = $null; $t.Margin = '0,0,0,8'; $z.Children.Insert(0, $t); $b.Child = $z } }; [void]$p.Children.Add($b)
    $t = New-Object Windows.Controls.TextBlock; $t.Text = $(if ([double]$m.t -gt 0) { $f.ToString('h:mm') } else { '' }) + $(if ($m.s -and $m.qn -and ($m.ot -or -not $script:ChTi.StartsWith($m.qn + ','))) { ' · ' + $m.qn } elseif ($m.s -and $m.q -and ($m.ot -or $m.q -ne $ChQ)) { $(if ($m.q -eq 'v') { ' · Vendedor' } else { ' · Gerente' }) } else { '' }); $t.FontSize = 11; $t.Foreground = Pincel '#8A97A1'; $t.Margin = '6,0,6,8'; $t.HorizontalAlignment = $b.HorizontalAlignment; [void]$p.Children.Add($t)
  }
  $script:Ch.UpdateLayout(); if ($quieto) { $sv.ScrollToVerticalOffset($y) } else { $sv.ScrollToEnd() }
}
function MsVe {
  if ((Get-Date) -lt $script:ChAt) { return }; $script:ChAt = (Get-Date).AddSeconds(1); if (-not [IO.File]::Exists($ChF)) { return }; $of = ChOfi; if (-not $of -and $Cfg.prueba) { return }
  if (-not $script:Ch) { ChArma; Log 'chat: listo' }; if ($script:ChArr) { return }
  if ($script:Activa -and $script:Activa.paso -notlike 'pend*') { if ($script:ChDlg) { [void][NmC]::Quita((ChHwnd $script:Ch)) }; ChEsconde; return }   # primero la venta; al terminar regresa
  if ($script:ChDlg) { return }   # estan eligiendo un archivo
  $h = [string][IO.File]::GetLastWriteTimeUtc($ChF).Ticks
  if ($h -ne $script:ChH) { $j = LeeJson $ChF; if ($null -eq $j) { return }; $script:ChH = $h; $script:ChL = @($j.c | Where-Object { $_ -and $_.id }); $script:ChCta = [string]$j.cta; $script:ChTi = [string]$j.ti; $script:Ch.FindName('T').Text = $(if ($script:ChTi) { 'Ana · ' + $script:ChTi } else { 'Ana' }); ChPinta; ChCuenta }; AdVe
  $l = @(ChLista); $vj = $false; if (-not $of) { $t = 0; foreach ($m in $l) { $t = [math]::Max($t, [double]$m.t) }; if (([DateTime]::UtcNow - ([datetime]'1970-01-01').AddMilliseconds($t)).TotalHours -ge 24) { $vj = $true } }   # (Fer 31-dic: «las 17 compus deben tener bolita de ana») la burbuja esta siempre; lo de hace mas de 24 h ya no abre el cuadro solo
  $a = @($script:ChL | Where-Object { -not $_.s }); $u = $(if ($a.Count) { [string]$a[-1].id } else { '' }); $nu = $u -and $u -ne $script:ChUlt; $pri = -not $script:ChUlt; $script:ChUlt = $u; $mini = [IO.File]::Exists($ChM); if ($nu -and $pri -and $mini -and $script:ChYa[$u]) { $nu = $false }; if ($vj) { $nu = $false }   # al prender la compu no se abre por algo que ya vio
  ChMuestra $script:ChB
  if ($nu) { $script:ChToco = $false; $script:ChDesde = Get-Date; ChAbre; $z = $script:ChB.FindName('Z'); foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $z.BeginAnimation($p, (Curva 1.6 1 500)) } }
  elseif ($mini) { if ($l.Count -and -not $vj -and -not $l[-1].s -and ((Get-Date) - [IO.File]::GetLastWriteTime($ChM)).TotalMinutes -ge 60) { $script:ChToco = $false; ChAbre } }   # si sigue sin contestar, a la hora se vuelve a abrir
  elseif (-not $script:Ch.IsVisible) { if ($l.Count -and -not $vj) { ChAbre } else { [IO.File]::WriteAllText($ChM, (Get-Date).ToString('s')) } }
  ChLugar; ChRevisa; ChVistos
}
# ---------- que programas se usan (Fer 24-dic: «un programa que rastree que hacen en las compus para ver que mas podemos automatizar») ----------
# Solo mide mientras este prendido (actividad-on.txt). Anota tiempo y clics por programa, brincos entre programas, de donde a donde copian y cuanto estuvo prendida sin que nadie la usara.
# NUNCA guarda lo que se teclea, lo que se copia, titulos de ventanas, direcciones, fotos de pantalla ni nombres: el titulo solo se usa en el momento para saber que programa es.
$ActOn = Join-Path $Aqui 'actividad-on.txt'; $script:Ac = $null
# cuantos clics (solo el numero: ni donde ni en que). Windows avisa a una ventana invisible aparte; no se mete en el camino del raton, asi que no lo hace lento
if (-not ('NmU' -as [type])) { Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
using System;using System.Text;using System.IO;using System.Threading;using System.Windows.Forms;using System.Runtime.InteropServices;
public class NmClic:NativeWindow{[StructLayout(LayoutKind.Sequential)]struct D{public ushort p,u;public uint f;public IntPtr h;}
 [DllImport("user32.dll",SetLastError=true)]static extern bool RegisterRawInputDevices(D[] d,uint n,uint s);[DllImport("user32.dll")]static extern uint GetRawInputData(IntPtr h,uint c,IntPtr b,ref uint n,uint e);[DllImport("user32.dll")]static extern bool PostMessage(IntPtr h,int m,IntPtr w,IntPtr l);
 static int n;static NmClic yo;static Thread th;static readonly object cd=new object();public static string Falla="";IntPtr b=Marshal.AllocHGlobal(256);
 public static int N{get{return Volatile.Read(ref n);}}
 public static void Prende(){lock(cd){if(th!=null)return;th=new Thread(Corre);th.IsBackground=true;th.SetApartmentState(ApartmentState.STA);th.Start();}}
 public static void Apaga(){lock(cd){if(th==null)return;var y=yo;if(y!=null)PostMessage(y.Handle,0x8001,IntPtr.Zero,IntPtr.Zero);th=null;yo=null;}}
 static void Corre(){try{var w=new NmClic();var c=new CreateParams();c.Caption="";c.Parent=(IntPtr)(-3);w.CreateHandle(c);if(!RegisterRawInputDevices(new D[]{new D{p=1,u=2,f=0x100,h=w.Handle}},1,(uint)Marshal.SizeOf(typeof(D))))Falla="registro "+Marshal.GetLastWin32Error();yo=w;Application.Run();}catch(Exception e){Falla=e.Message;}}
 protected override void WndProc(ref Message m){
  if(m.Msg==0x00FF){uint z=256,e=(uint)(8+2*IntPtr.Size);uint r=GetRawInputData(m.LParam,0x10000003,b,ref z,e);if(r!=0xFFFFFFFF&&r>=e+8&&Marshal.ReadInt32(b)==0){int f=(ushort)Marshal.ReadInt16(b,(int)e+4);if((f&1)!=0)Interlocked.Increment(ref n);if((f&4)!=0)Interlocked.Increment(ref n);if((f&16)!=0)Interlocked.Increment(ref n);}}
  else if(m.Msg==0x8001){RegisterRawInputDevices(new D[]{new D{p=1,u=2,f=1,h=IntPtr.Zero}},1,(uint)Marshal.SizeOf(typeof(D)));DestroyHandle();Application.ExitThread();return;}
  base.WndProc(ref m);}}
public static class NmU{struct L{public uint s,t;}[DllImport("user32.dll")]static extern bool GetLastInputInfo(ref L l);[DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")]static extern uint GetClipboardSequenceNumber();[DllImport("kernel32.dll")]static extern IntPtr OpenProcess(uint a,bool i,uint p);[DllImport("kernel32.dll")]static extern bool CloseHandle(IntPtr h);[DllImport("kernel32.dll",CharSet=CharSet.Unicode)]static extern bool QueryFullProcessImageName(IntPtr h,uint f,StringBuilder s,ref int n);
 static uint up;static string un="";public static object[] Ve(){var l=new L{s=8};GetLastInputInfo(ref l);double q=unchecked((uint)Environment.TickCount-l.t)/1000.0;var h=GetForegroundWindow();var s=new StringBuilder(300);GetWindowText(h,s,300);uint p;GetWindowThreadProcessId(h,out p);if(p!=up){up=p;un="";var o=OpenProcess(0x1000,false,p);if(o!=IntPtr.Zero){var b=new StringBuilder(600);int n=600;if(QueryFullProcessImageName(o,0,b,ref n))un=Path.GetFileNameWithoutExtension(b.ToString());CloseHandle(o);}}return new object[]{un,s.ToString(),q,GetClipboardSequenceNumber()};}}
'@ }
function ActCl { return [NmClic]::N }
function ActVe { return [NmU]::Ve() }
function ActQue($p, $t) {   # clave de 3 letras del programa; '' = nada que contar
  $p = ([string]$p).ToLower(); $t = [string]$t
  if ($p -match '^(chrome|msedge|brave|firefox|opera)$') {
    $t = $t -replace '\s+-\s+(Google Chrome|[^-]*Microsoft\W*Edge)( - .*)?$', ''
    foreach ($x in @('^CRM Novamotos', 'CRM'), @('^seller\b|galgo', 'GAL'), @('maxi ?(web|kash)', 'MAX'), @('atrato', 'ATR'), @('azteca|baz ?credito', 'AZT'), @('whatsapp', 'WAP'), @('claude', 'CLA'), @('gmail|outlook|correo|bandeja', 'COR'), @('facebook|messenger|meta business|marketplace', 'FAC'), @('repuve', 'REP'), @('\bSAT\b|cfdi|factura', 'FIS'), @('\.pdf\b', 'PDF'), @('google (drive|docs|sheets)|hojas de c|- google', 'GOO')) { if ($t -match $x[0]) { return $x[1] } }; return 'WEB'
  }
  if ($p -match 'sicar|^javaw?$' -or $t -match '\bSICAR\b') { foreach ($x in @('compra', 'SCO'), @('factura|cfdi', 'SFA'), @('reporte|utilidad|corte', 'SRE'), @('inventario|art[ií]culo|traspaso', 'SIN'), @('venta', 'SVE')) { if ($t -match $x[0]) { return $x[1] } }; return 'SIC' }
  if ($p -eq 'excel') { if ($t -match 'rep\w* ?ve?n?ta|repventas|reporte') { return 'EXR' }; if ($t -match 'inventar|traspas|compra') { return 'EXI' }; return 'EXC' }
  if ($p -eq 'explorer') { if (-not $t -or $t -eq 'Program Manager') { return '' }; return 'ARC' }
  foreach ($x in @('whatsapp', 'WAP'), @('^claude', 'CLA'), @('winword', 'WOR'), @('acro|sumatra|foxit', 'PDF'), @('outlook|olk|hxoutlook', 'COR'), @('anydesk|teamviewer', 'REM'), @('calc', 'CAL'), @('photos|snip|mspaint|screensketch', 'FOT'), @('lockapp|logonui|screensaver', '-')) { if ($p -match $x[0]) { return $x[1].Trim('-') } }
  if ($p -eq 'applicationframehost') { if ($t -match 'whatsapp') { return 'WAP' }; if ($t -match 'calculad') { return 'CAL' } }
  if ($p -eq 'powershell') { return 'NOV' }; if (-not $p) { return '' }; return 'OTR'
}
function ActNuevo($dia) {
  $o = @{ dia = $dia; f = (Join-Path $Aqui "act-$dia.json"); s = @{}; v = @{}; p = @{}; t = @{}; c = @{}; k = @{}; q = @{}; cl = $null; cur = ''; dado = $false; curAt = [datetime]::MinValue; ya = ''; ya2 = ''; yaAt = [datetime]::MinValue; seq = $null; cop = ''; copAt = [datetime]::MinValue; mu = ''; ult = [datetime]::MinValue; guarda = [datetime]::MinValue; toco = $false }
  $j = LeeJson $o.f; if ($j) { foreach ($k in 's', 'v', 'p', 't', 'c', 'k', 'q') { if ($j.$k) { foreach ($x in $j.$k.PSObject.Properties) { $o[$k][$x.Name] = [double]$x.Value } } } }; return $o
}
function ActGuarda($o) { $j = @{}; foreach ($k in 's', 'v', 'p', 't', 'c', 'k', 'q') { $m = [ordered]@{}; foreach ($x in ($o[$k].GetEnumerator() | Sort-Object -Property @{ E = 'Value'; Descending = $true }, Name | Select-Object -First $(if ($k -eq 't') { 20 } else { 40 }))) { $m[$x.Name] = [math]::Round($x.Value) }; $j[$k] = $m }; [IO.File]::WriteAllText($o.f, ($j | ConvertTo-Json -Compress -Depth 4), $Utf8); $o.toco = $false }
function ActMide([datetime]$a) {
  if (-not [IO.File]::Exists($ActOn)) { if ($script:Ac) { if ($script:Ac.toco) { ActGuarda $script:Ac }; $script:Ac = $null; [NmClic]::Apaga() }; return }
  $dia = $a.ToString('yyyy-MM-dd'); if (-not $script:Ac -or $script:Ac.dia -ne $dia) { if ($script:Ac -and $script:Ac.toco) { ActGuarda $script:Ac }; $script:Ac = ActNuevo $dia; [NmClic]::Prende() }
  $o = $script:Ac; $dt = [math]::Min(5.0, [math]::Max(0.0, [double]($a - $o.ult).TotalSeconds)); $o.ult = $a; $x = ActVe; $k = ''; if ($x[2] -le 90) { $k = ActQue $x[0] $x[1] } elseif ($dt -gt 0) { $o.q['SIN'] = $dt + [double]$o.q['SIN']; $o.toco = $true }   # 90 s sin mover nada: no cuenta como uso, se anota aparte
  $n = ActCl; if ($null -ne $o.cl -and $n -gt $o.cl) { $z = $(if ($k) { $k } else { 'ESC' }); $o.k[$z] = ($n - $o.cl) + [double]$o.k[$z]; $o.toco = $true }; $o.cl = $n   # ESC: en el escritorio
  if ($null -ne $o.seq -and $o.seq -ne $x[3]) { $o.cop = $(if ($o.mu) { $o.mu } else { $k }); $o.copAt = $a }; $o.seq = $x[3]; $o.mu = $k   # solo sabe QUE copiaron, no que cosa
  if ($k) {
    $o.s[$k] = $dt + [double]$o.s[$k]; $o.toco = $true
    if ($k -ne $o.cur) { $o.cur = $k; $o.curAt = $a; $o.dado = $false }
    if (-not $o.dado -and ($a - $o.curAt).TotalSeconds -ge 3) {   # menos de 3 segundos es de paso
      $o.dado = $true; if (($a - $o.yaAt).TotalMinutes -gt 5) { $o.ya = ''; $o.ya2 = '' }; if ($o.ya -ne $k) { $o.v[$k] = 1 + [double]$o.v[$k] }
      if ($o.ya -and $o.ya -ne $k) { $q = "$($o.ya)>$k"; $o.p[$q] = 1 + [double]$o.p[$q]; if ($o.ya2) { $q = "$($o.ya2)>$q"; $o.t[$q] = 1 + [double]$o.t[$q] } }
      if ($o.cop -and $o.cop -ne $k -and ($a - $o.copAt).TotalSeconds -le 90) { $q = "$($o.cop)>$k"; $o.c[$q] = 1 + [double]$o.c[$q]; $o.cop = '' }
      if ($o.ya -ne $k) { $o.ya2 = $o.ya; $o.ya = $k }
    }
    if ($o.dado) { $o.yaAt = $a }
  } else { $o.cur = '' }
  if ($o.toco -and ($a - $o.guarda).TotalSeconds -ge 60) { $o.guarda = $a; ActGuarda $o }
}
# ---------- mirar como se llama la pantalla de Compras de SICAR (Fer 31-dic: solo Lerma, sin mostrar nada) ----------
# datos.json «sicar_cuadro.candado.<agencia>» = mira. Anota en detalle-<fecha>.txt (lo sube el agente) que ventana de SICAR estuvo al frente, su tamano y cuanto duro. El titulo solo se escribe si dice «compra», y con los numeros tapados;
# de las demas, solo palabras de su menu y cuantas letras tiene: nunca nombres
$SiOn = $false; try { $SiOn = -not $Vend -and [string]$Datos.sicar_cuadro.candado.$Suc -eq 'mira' } catch {}; $script:Si = $null; $script:SiN = 0; $script:SiDia = ''; $script:SiB = @(); $script:SiQ = 0
if ($SiOn -and -not ('NmR' -as [type])) { Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class NmR{struct R{public int l,t,r,b;}[DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();[DllImport("user32.dll")]static extern bool GetWindowRect(IntPtr h,out R r);public static long[] F(){var h=GetForegroundWindow();R r;GetWindowRect(h,out r);return new long[]{(long)h,r.r-r.l,r.b-r.t};}}' }
function SiR { return [NmR]::F() }
function SiNombre($t) {
  $t = ([string]$t).Trim(); if ($t -match 'compra' -and $t.Length -le 80) { return '«' + ($t -replace '\d', '#') + '»' }
  $w = @('sicar', 'venta', 'cotiza', 'factura', 'cliente', 'proveedor', 'art[ií]culo', 'caracter[ií]stica', 'serie', 'inventario', 'cobr', 'pag', 'busc', 'usuario', 'nota de cr', 'aviso', 'mensaje', 'confirm', 'imprim', 'importe', 'categor[ií]a', 'departamento' | Where-Object { $t -match $_ } | ForEach-Object { $_ -replace '\[ií\]', 'i' }) -join '+'
  return "otra ($(if ($w) { "$w, " })$($t.Length) letras)"
}
function SiAnota([datetime]$a, $x, [bool]$c) {   # solo alrededor de una de compras: las 5 de antes y las 4 de despues, para no llenar el registro
  $l = $a.ToString('HH:mm:ss') + "|sic|$x`r`n"; if ($c) { $script:SiQ = 5 }
  if ($script:SiQ -le 0) { $script:SiB = @(@($script:SiB) + $l | Select-Object -Last 5); return }; $script:SiQ--; $l = (@($script:SiB) -join '') + $l; $script:SiB = @(); if ($script:SiN -ge 90) { return }; $script:SiN += ($l -split "`n").Count - 1
  try { [IO.File]::AppendAllText((Join-Path $Aqui ('detalle-' + $a.ToString('yyyy-MM-dd') + '.txt')), $l, $Utf8) } catch {}
}
function SiMira([datetime]$a) {
  if (-not $SiOn) { return }; $d = $a.ToString('yyyy-MM-dd'); if ($d -ne $script:SiDia) { $script:SiDia = $d; $script:SiN = 0 }
  $x = ActVe; $k = ''; if ([string]$x[0] -match 'sicar|^javaw?$') { $r = SiR; $k = "$($r[0])|$($x[1])" }; if ($script:Si -and $script:Si.k -eq $k) { return }
  if ($script:Si) { SiAnota $script:Si.t "$($script:Si.x), $([int]($a - $script:Si.t).TotalSeconds) s" $script:Si.c }
  if (-not $k) { $script:Si = $null; return }
  $script:Si = @{ k = $k; t = $a; c = ([string]$x[1] -match 'compra'); x = "$(SiNombre $x[1]) $($r[1])x$($r[2])$(if ($script:SiH -eq $r[0]) { ' misma ventana' })" }; $script:SiH = $r[0]
}
$script:BurAt = [datetime]::MinValue; $script:BurTap = 0; $script:BurArr = $false
function BurSube {   # (Fer 26-dic: «en las agencias no se pierde? al igual que el circulo de pendientes») cada 3 s se le pregunta a Windows si se ve; si algo la tapa se vuelve a subir y si quedo fuera de la pantalla regresa a su esquina
  if ((Get-Date) -lt $script:BurAt -or $script:BurArr) { return }; $script:BurAt = (Get-Date).AddSeconds(3); $h = ChHwnd $script:Bur; $v = [NmC]::Ve($h); if ($v[0]) { $script:BurTap = 0; return }
  if ($v[1] -and [string]$v[2] -match 'encima:powershell') { return }   # la tapa otro cuadro del programa: ese va primero
  $script:BurTap++; if ($script:BurTap % 2) { return }; $n = $script:BurTap
  if (-not $v[1]) { $a = [Windows.SystemParameters]::WorkArea; $script:Bur.Left = $a.Right - 80; $script:Bur.Top = $a.Bottom - 84; $script:Bur.Topmost = $false; $script:Bur.Topmost = $true }
  [NmC]::Sube($h); if ($n -eq 2 -or $n % 100 -eq 0) { Log "pendientes: el circulo no se veia, se vuelve a poner ($($v[2]))" }
}
function BurbujaVe {
  if (-not $script:Bur) { return }; if ([IO.File]::Exists((Join-Path $Base 'oficina.txt'))) { if ($script:Bur.IsVisible) { $script:Bur.Hide() }; return }; $ab = @($script:Ventas | Where-Object { $_.paso -like 'pend*' }).Count -gt 0
  if ($script:Bur.IsVisible -and -not $ab) { BurSube }
  if ($ab -and $script:Bur.IsVisible) { $script:Bur.Hide() } elseif (-not $ab -and -not $script:Bur.IsVisible) { $script:Bur.Show(); $z = $script:Bur.FindName('Z'); foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $z.BeginAnimation($p, (Curva 2.2 1 220)) } }
}
# ---------- permiso para la energia (Fer 25-dic: «hay otro boton suspender que confunde seria mejor desactivarlo y que el boton fisico hiberne») ----------
# Windows solo deja cambiarlo con el «Si» de alguien en la compu. Fer 26-dic: «que ese cuadro les aparezca hasta que piquen si, porque ni leen y cierran»:
# mientras no lo den, vuelve a salir a los 2 min de que lo cierran o dicen «No», con alguien enfrente y sin ventas abiertas (una venta siempre va primero). Si la cuenta de Windows no es de administrador, cada 2 horas
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class NmE{struct L{public uint s,t;}[DllImport("user32.dll")]static extern bool GetLastInputInfo(ref L l);public static double Quieto(){var l=new L{s=8};GetLastInputInfo(ref l);return unchecked((uint)Environment.TickCount-l.t)/1000.0;}}'
$EnF = Join-Path $Base 'energia.txt'; $EnV = Join-Path $Aqui 'energia-visto.txt'; $script:EnUac = $false; $script:EnAdm = $null; $script:EnSi = 0; $script:EnAt = (Get-Date).AddMinutes($(if ($env:NM_ENERGIA) { 0 } else { 4 }))
function EnergiaVe {
  if ($Vend -or $Cfg.prueba -or -not $Cfg.tok -or (Get-Date) -lt $script:EnAt) { return }; $script:EnAt = (Get-Date).AddSeconds($(if ($env:NM_ENERGIA) { 2 } else { 20 }))
  if ((Test-Path $EnF) -and [IO.File]::ReadAllText($EnF) -match '^2') { $script:EnAt = (Get-Date).AddHours(6); return }
  $h = Get-Date; if (-not $env:NM_ENERGIA -and ($h.Hour -lt 10 -or $h.Hour -ge 19 -or [NmE]::Quieto() -gt 45)) { return }; if ($script:Ventas.Count) { return }
  if ($script:EnUac) { return }   # Windows ya les esta preguntando
  $n = 0; $u = [datetime]::MinValue; if (Test-Path $EnV) { $x = [IO.File]::ReadAllText($EnV).Split('|'); [void][datetime]::TryParse($x[0], [ref]$u); if ($x.Count -gt 1) { $n = [int]$x[1] } }
  if ($null -eq $script:EnAdm) { try { $script:EnAdm = [bool](@([Security.Principal.WindowsIdentity]::GetCurrent().Claims | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count) } catch { $script:EnAdm = $true }; if (-not $script:EnAdm) { Log 'energia: esta cuenta de Windows no es de administrador, va a pedir contrasena' } }
  if (($h - $u).TotalSeconds -lt $(if ($env:NM_ENERGIA) { 6 } elseif ($script:EnAdm -and $script:EnSi -lt 3) { 120 } else { 7200 })) { return }
  if ($n % 10 -eq 0) { Log "energia: vez $($n + 1) que se pide" }
  [IO.File]::WriteAllText($EnV, "$($h.ToString('s'))|$($n + 1)"); New-Item -ItemType Directory -Force $DirA | Out-Null
  [IO.File]::WriteAllText((Join-Path $DirA 'energia.json'), (@{ t = 'Falta un permiso de Windows'; x = 'Pica Listo y luego «Sí»'; frente = ''; resp = 'energia-resp.json'; solo = 1 } | ConvertTo-Json -Compress), $Utf8)
}
function EnergiaPide($x) {
  if ($x -ne 'listo') { return }; $script:EnUac = $true
  $falta = -not (Test-Path (Join-Path $Base 'anclado.txt')); $yo = [Security.Principal.WindowsIdentity]::GetCurrent()
  $a = '-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $Aqui 'equipo.ps1') + '" -Admin' + $(if (-not $falta) { ' -Energia' }) + ' -Rol gerente -Sid ' + $yo.User.Value + ' -Usuario "' + $yo.Name + '"'; Log "energia: se pide el permiso$(if ($falta) { ' (con barra y horario)' })"
  Fondo { param($a) try { [void](Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -PassThru -ArgumentList $a); 'dieron el permiso' } catch { 'no dieron el permiso' } } $a { param($r, $e) $script:EnUac = $false; if ($r -eq 'dieron el permiso') { $script:EnSi++ }; Log "energia: $r $e"; [IO.File]::WriteAllText($EnV, "$((Get-Date).ToString('s'))|1") }
}
# ---------- permiso para que Claude abra como administrador, igual que SICAR (Fer 28-dic: «que siempre Claude pueda usar sicar») ----------
$AlU = Join-Path $Aqui 'alto-urge.txt'; $AlV = Join-Path $Aqui 'alto-visto.txt'; $script:AlAt = (Get-Date).AddMinutes($(if ($env:NM_ALTO) { 0 } else { 3 }))
function AltoVe {   # sale con alguien enfrente y sin ventas; si estan pidiendo una compra, sale luego luego
  $h = Get-Date; $ur = [IO.File]::Exists($AlU); if ($h -lt $script:AlAt -and -not $ur) { return }; if ($ur -and $h -lt $script:AlUr) { return }; $script:AlAt = $h.AddSeconds(20); $script:AlUr = $h.AddSeconds(3)
  if ($Vend -or ($Cfg.prueba -and -not $env:NM_ALTO) -or [IO.File]::Exists((Join-Path $Base 'oficina.txt'))) { $script:AlAt = $h.AddHours(6); return }
  if (Test-Path (Join-Path $env:ProgramFiles 'Novamotos\alto.ps1')) { $script:AlAt = $h.AddHours(1); if ($ur) { Remove-Item $AlU -Force }; return }
  $sc = @(foreach ($d in ${env:ProgramFiles(x86)}, $env:ProgramFiles, 'C:\') { Get-ChildItem $d -Directory -Filter 'SICAR*' -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'sicarlauch.exe') } }).Count; if (-not $sc) { $script:AlAt = $h.AddHours(6); return }
  $mo = ''; try { $mo = [string](([IO.File]::ReadAllText((Join-Path $Aqui 'datos.json')) | ConvertFrom-Json).claude_alto.([string]$Cfg.suc)) } catch {}; if ($mo -eq 'no') { $script:AlAt = $h.AddHours(1); return }
  if (-not [bool](@([Security.Principal.WindowsIdentity]::GetCurrent().Claims | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count)) { if (-not $script:AlNo) { $script:AlNo = 1; Log 'alto: esta cuenta de Windows no es de administrador, no se puede pedir' }; $script:AlAt = $h.AddHours(6); return }
  if ($script:EnUac -or $script:Ventas.Count) { return }; if (-not $ur -and -not $env:NM_ALTO -and ($h.Hour -lt 10 -or $h.Hour -ge 18 -or [NmE]::Quieto() -gt 45)) { return }   # a la hora del corte no
  if (-not $ur -and @('compra-estado.json', 'factura-estado.json', 'compra-pedida.json', 'factura-pedida.json' | Where-Object { [IO.File]::Exists((Join-Path $Aqui $_)) }).Count) { return }   # Claude se cierra y se abre: nunca a media compra
  $n = 0; $u = [datetime]::MinValue; if (Test-Path $AlV) { $x = [IO.File]::ReadAllText($AlV).Split('|'); [void][datetime]::TryParse($x[0], [ref]$u); if ($x.Count -gt 1) { $n = [int]$x[1] } }
  if (($h - $u).TotalSeconds -lt $(if ($ur) { 15 } elseif ($n -lt 3) { 1200 } else { 7200 })) { return }
  Log "alto: vez $($n + 1) que se pide$(if ($ur) { ' (hay una compra)' })"; [IO.File]::WriteAllText($AlV, "$($h.ToString('s'))|$($n + 1)"); New-Item -ItemType Directory -Force $DirA | Out-Null
  [IO.File]::WriteAllText((Join-Path $DirA 'alto.json'), (@{ t = 'Claude necesita un permiso'; x = 'Pica Listo y luego «Sí»'; frente = ''; resp = 'alto-resp.json'; solo = 1 } | ConvertTo-Json -Compress), $Utf8)
}
function AltoPide($x) {
  if ($x -ne 'listo') { return }; $script:EnUac = $true; $yo = [Security.Principal.WindowsIdentity]::GetCurrent(); Log 'alto: se pide el permiso'
  $a = '-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $Aqui 'equipo.ps1') + '" -Admin -Alto -Sid ' + $yo.User.Value + ' -Usuario "' + $yo.Name + '"'
  Fondo { param($a) try { [void](Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -PassThru -ArgumentList $a); 'dieron el permiso' } catch { 'no dieron el permiso' } } $a { param($r, $e) $script:EnUac = $false; Log "alto: $r $e"; $script:AlAt = (Get-Date).AddMinutes(2) }
}
function Vuelta {
  if (((Get-Date) - $script:PintaAt).TotalMilliseconds -lt 350) { return }   # no estorbar mientras se mueve
  try {
    $cr = [Diagnostics.Stopwatch]::StartNew(); $t = @()
    if (-not $Vend) { BuscaVentas }; BuscaAvisos; if (-not $Vend) { Avisa; CorteVuelta; try { EnergiaVe } catch { Log "energia: $($_.Exception.Message)" }; try { AltoVe } catch { Log "alto: $($_.Exception.Message)"; $script:AlAt = (Get-Date).AddMinutes(10) } }; PendVuelta; $t += $cr.ElapsedMilliseconds; RevisaFondo; $t += $cr.ElapsedMilliseconds
    foreach ($v in @($script:Ventas)) { Trabaja $v }; $t += $cr.ElapsedMilliseconds
    Turno; BurbujaVe; if (-not $Vend) { try { PgVe } catch { Log "guia: $($_.Exception.Message) (linea $($_.InvocationInfo.ScriptLineNumber))"; $script:PgAt = (Get-Date).AddSeconds(20) } }; AsisVe; ConsejoVe; try { PlatVe } catch { Log "platicas: $($_.Exception.Message)"; $script:PlAt = (Get-Date).AddMinutes(5) }; try { MsVe } catch { $m = "$($_.Exception.Message) (linea $($_.InvocationInfo.ScriptLineNumber))"; if ($m -ne $script:ChErr) { $script:ChErr = $m; Log "ERROR: chat: $m" } }; try { WatsVe } catch { Log "wats: $($_.Exception.Message)" }; if ($cr.ElapsedMilliseconds -gt 200) { Log "vuelta lenta: $($t -join '/')/$($cr.ElapsedMilliseconds) ms" }
    # el agente no actualiza mientras hay una venta en curso
    $oc = Join-Path $Aqui 'ocupado.txt'
    if (@($script:Ventas | Where-Object { $_.paso -notlike 'pend*' }).Count) { if (((Get-Date) - $script:OcupadoAt).TotalSeconds -gt 15) { $script:OcupadoAt = Get-Date; [IO.File]::WriteAllText($oc, (Get-Date).ToString('s')) } } else { $script:OcupadoAt = [datetime]::MinValue; if (Test-Path $oc) { Remove-Item $oc -Force } }
  } catch { Log ("ERROR: $($_.Exception.Message) (linea $($_.InvocationInfo.ScriptLineNumber))") }
}

if (-not $SoloFunciones) {
  $mx = New-Object Threading.Mutex($false, ('Local\Ventanas-' + (Split-Path -Leaf $Base)))
  try { if (-not $mx.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }
  Log "arranca (sucursal $Suc$(if ($Cfg.prueba) { ', prueba' })$(if ($Vend) { ', vendedor' }))"
  $app = New-Object Windows.Application; $app.ShutdownMode = 'OnExplicitShutdown'; $script:ErN = @()
  $app.add_DispatcherUnhandledException({ param($s, $e) $a = Get-Date; $script:ErN = @($script:ErN | Where-Object { ($a - $_).TotalSeconds -lt 60 }) + $a; Log "ERROR suelto: $($e.Exception.GetBaseException().Message)"; if ($script:ErN.Count -le 20) { $e.Handled = $true } })   # un boton o el chat que falla no se lleva los cuadros de venta; si es a cada rato, que se apague y lo vuelva a prender el agente
  try { Ventana } catch { Log "NO PUDO ABRIR LA VENTANA: $($_.Exception.Message)"; exit 4 }
  try { Calienta } catch { Log "calienta: $($_.Exception.Message)" }
  if (-not $Vend) { try { PgCalienta } catch { Log "guia: calienta: $($_.Exception.Message)" } }
  try { VtaAntes } catch {}; Retoma; Log 'listo para ventas'; $VerM = [string](LeeJson (Join-Path $Aqui 'version.json')).version; $LisF = Join-Path $Aqui 'cuadros.txt'; try { [IO.File]::WriteAllText($LisF, $VerM) } catch {}   # el agente sabe que esta version si sirve aqui
  $script:Ancla = Test-Path (Join-Path $Base 'anclado.txt')   # ya hay un icono fijo del CRM en la barra: el nuestro sobra
  if (-not $script:Ancla) { try { Barra } catch { Log "barra: $($_.Exception.Message)" }; }; try { Burbuja } catch { Log "burbuja: $($_.Exception.Message)" }; try { IconoCrm } catch { Log "icono: $($_.Exception.Message)" }; if ($PlOk) { try { IconoPlat } catch { Log "platicas: $($_.Exception.Message)" } }
  $tb = New-Object Windows.Threading.DispatcherTimer; $tb.Interval = [TimeSpan]::FromSeconds(3); $tb.add_Tick({ try { if ((Get-Date) -gt $script:BarraAt) { BarraVe } } catch {}; try { CrmVive } catch { Log "CRM: $($_.Exception.Message)" } }); $script:BarraAt = (Get-Date).AddSeconds(3); $tb.Start()
  $ta = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background); $ta.Interval = [TimeSpan]::FromSeconds(2); $ta.add_Tick({ try { ActMide (Get-Date) } catch { if (-not $script:ActE) { $script:ActE = 1; Log "actividad: $($_.Exception.Message)" } }; try { SiMira (Get-Date) } catch { if (-not $script:SiE) { $script:SiE = 1; Log "sicar mira: $($_.Exception.Message)" } } }); $ta.Start(); if ($SiOn) { Log "sicar mira: prendido" }
  if ($Cfg.prueba) { Remove-Item (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Probar compra.lnk') -Force -ErrorAction SilentlyContinue; Remove-Item (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Probar venta.lnk') -Force -ErrorAction SilentlyContinue }   # ya sale solo al facturar
  if (-not $Cfg.prueba -and -not $Vend -and $Cfg.tok) { try { [Microsoft.Win32.SystemEvents]::add_PowerModeChanged({ param($s, $e) if ([string]$e.Mode -eq 'Suspend') { Adios 'dormir' } }); [Microsoft.Win32.SystemEvents]::add_SessionEnding({ param($s, $e) Adios $(if ([string]$e.Reason -eq 'SystemShutdown') { 'apagar' } else { 'salir' }) }) } catch { Log "adios: $($_.Exception.Message)" } }
  $tg = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background); $tg.Interval = [TimeSpan]::FromSeconds($(if ($env:NM_SALUD) { 8 } else { 60 })); $tg.add_Tick({ try { [IO.File]::WriteAllText($LisF, $VerM) } catch {}; try { AgenteVive } catch {} }); $tg.Start()
  $tm = New-Object Windows.Threading.DispatcherTimer; $tm.Interval = [TimeSpan]::FromMilliseconds(500)
  $tm.add_Tick({ Vuelta }); $tm.Start()
  $tl = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Normal); $tl.Interval = [TimeSpan]::FromMilliseconds(100); $tl.add_Tick({ try { Latido } catch { Log "latido: $($_.Exception.Message)" } }); $script:Tl = $tl   # solo late con un cuadro abierto
  $script:W.add_IsVisibleChanged({ $script:Late = $null; if ($script:W.IsVisible) { $script:Tl.Start() } else { $script:Tl.Stop() } })
  [void]$app.Run()
}
