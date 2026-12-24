# financieras.ps1 - Novamotos: anota de que financiera es cada venta (Maxikash, Galgo, Atrato)
# Mira SOLO la ventana del navegador que esta al frente y SOLO si es la pagina de una financiera. No instala nada en el navegador.
# De ahi anota: financiera, ID de la solicitud, nombre, telefono, moto, precio, enganche y etapa. Nunca lee contrasenas, NIP, CURP, RFC, ingresos ni cuentas.
# Lo manda al CRM con la llave de esta compu; con eso el reporte de ventas lleva «MAXIKASH ID 123456».
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Net.ServicePointManager]::DefaultConnectionLimit = 24   # una respuesta con error deja la conexion tomada un rato; con el limite normal (2) lo demas se quedaba esperando
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui
$Utf8 = New-Object Text.UTF8Encoding $false
function Log($t) { try { $f = Join-Path $Aqui 'financieras.log'; if ((Test-Path $f) -and (Get-Item $f).Length -gt 1MB) { Move-Item $f "$f.1" -Force }; [IO.File]::AppendAllText($f, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $t + "`r`n", $Utf8) } catch {} }
$Cfg = New-Object psobject; $fc = Join-Path $Base 'cfg.json'; if (Test-Path $fc) { try { $Cfg = [IO.File]::ReadAllText($fc, $Utf8) | ConvertFrom-Json } catch {} }
$SITIOS = [ordered]@{ MAXIKASH = '(^|\.)maxikash-app\.com$'; GALGO = '(^|\.)galgo\.com$'; ATRATO = '(^|\.)atratopago\.com$' }

function Llano($s) { $x = ([string]$s).Normalize([Text.NormalizationForm]::FormD); return ([regex]::Replace($x, '\p{Mn}', '')).ToLower() }
function Tel($v) { $s = [string]$v; if ($s -match '[A-Za-z@$.]') { return '' }; $n = $s -replace '\D', ''; if ($n.Length -eq 13 -and $n.StartsWith('521')) { $n = $n.Substring(3) } elseif ($n.Length -eq 12 -and $n.StartsWith('52')) { $n = $n.Substring(2) }; if ($n.Length -eq 10 -and $n[0] -ne '0' -and $n -notmatch '^(\d)\1+$') { return $n }; return '' }
function Dinero($v) {   # 36,000.00 o 36.000,00 (Edge a veces traduce la pagina y cambia los puntos por comas)
  $m = [regex]::Match([string]$v, '\d[\d.,]*'); if (-not $m.Success) { return '' }; $n = $m.Value.TrimEnd('.', ',')
  $d = [regex]::Match($n, '[.,](\d{1,2})$'); $e = $n; $c = ''; if ($d.Success) { $e = $n.Substring(0, $d.Index); $c = $d.Groups[1].Value.PadRight(2, '0') }
  $e = $e -replace '[.,]', ''; if ($c) { return "$e.$c" }; return $e
}

# ---------- leer el texto de la pagina: renglon por renglon, una tarjeta por solicitud ----------
$ETQ = 'Etapa|ID|Folio|Cliente|Nombre del cliente|Nombre completo|Nombre|Titular|Tel[eé]fono|Celular|Fecha(?: de [A-Za-zÁÉÍÓÚáéíóúñ]+)?|Precio(?: de (?:la )?moto)?|Enganche|Plazo|Sucursal|Moto|Modelo|Marca|Estatus|Estado|Pago(?: semanal)?|Monto(?: [a-z]+)?|Solicitud|N[uú]mero de [a-z]+|Cr[eé]dito|Orden|Pedido|Vendedor|Asesor|Correo'
function Campo($b, $et) {
  $m = [regex]::Match($b, "(?im)(?:^|\s)(?:$et)\s*(?:#|No\.?)?\s*:?\s*#?\s*(?<v>[^\r\n]*?)\s*(?=$|[\r\n]|\s(?:$ETQ)\s*:)"); if (-not $m.Success) { return '' }
  $v = $m.Groups['v'].Value.Trim()
  if (-not $v) { $r = $b.Substring($m.Index + $m.Length) -split "\r?\n" | Where-Object { $_.Trim() } | Select-Object -First 1; if ($r -and $r -notmatch "^\s*(?:$ETQ)\s*:") { $v = $r.Trim() } }   # el dato viene en el renglon de abajo
  return $v
}
function LimpiaNombre($n) { $n = (([string]$n) -replace '\s+', ' ').Trim(); if ($n -match '\d|@|:' -or ($n -split ' ').Count -lt 2 -or $n.Length -gt 70) { return '' }; return $n.ToUpper() }
function Tarjetas($fin, $texto, $url) {
  $L = @(); $t = ([string]$texto) -replace "`r", ''
  if ($fin -eq 'MAXIKASH') {
    $i = $t.IndexOf('Etapa:'); if ($i -lt 0) { return , $L }
    $tit = [string](($t.Substring(0, $i) -split "\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Last 1)); if ($tit.Length -gt 60) { $tit = '' }
    foreach ($b in [regex]::Split($t.Substring($i), '(?=Etapa:)')) {
      $id = [regex]::Match($b, '\bID:?\s*(\d{4,})').Groups[1].Value; $n = LimpiaNombre (Campo $b 'Cliente'); if (-not $id -or -not $n) { continue }
      $et = Campo $b 'Etapa'; if ($tit) { $et = ("$tit $et").Trim() }
      $L += @{ fin = $fin; id = $id; nombre = $n; tel = (Tel (Campo $b 'Tel[eé]fono|Celular')); precio = (Dinero (Campo $b 'Precio de la moto|Precio')); enganche = (Dinero (Campo $b 'Enganche')); etapa = $et.Substring(0, [math]::Min(50, $et.Length)) }
    }
    return , $L
  }
  if ($fin -eq 'GALGO') {   # ficha abierta en el tablero: «Id: 68919697300 / Aprobado / Informacion del cliente / (Cliente) / NOMBRE / Telefono / +52...»
    $m = [regex]::Match($t, '(?m)^\s*Id:\s*(\d{6,15})\s*$'); if (-not $m.Success) { $m = [regex]::Match($t, '\bId:\s*(\d{6,15})\b') }; if (-not $m.Success) { return , $L }
    $r = $t.Substring($m.Index + $m.Length); $k = $r.IndexOf('Tus tareas'); if ($k -gt 0) { $r = $r.Substring(0, $k) }
    $et = [string](($r -split "\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -First 1)); if ($et -match 'nformaci' -or $et.Length -gt 30) { $et = '' }
    $n = LimpiaNombre ([regex]::Match($r, 'nformaci[o\u00f3]n del cliente\s*\n(?:\s*Cliente\s*\n)?\s*([^\n]+)').Groups[1].Value); if (-not $n) { return , $L }
    $mo = [regex]::Match($r, 'Moto (?:y oferta|seleccionada)\s*\n(?:\s*Moto seleccionada\s*\n)?\s*([^\n$]+)').Groups[1].Value -replace '\W*Precio.*$', '' -replace '\s*\u2022\s*', ' '
    $pr = [regex]::Match($r, '(?:Precio\s*)?(\$\s*[\d.,]+)').Groups[1].Value
    $L += @{ fin = $fin; id = $m.Groups[1].Value; nombre = $n; tel = (Tel ([regex]::Match($r, 'Tel[e\u00e9]fono\s*\n?\s*(\+?[\d ]{10,18})').Groups[1].Value)); precio = (Dinero $pr); enganche = (Dinero ([regex]::Match($r, 'Enganche:?\s*(\$?\s*[\d.,]+)').Groups[1].Value)); etapa = $et; moto = $mo.Trim() }
    return , $L
  }
  # Atrato: una solicitud abierta (nombre + numero en la pagina o en la direccion)
  $id = ''; foreach ($p in 'ID', 'Folio', 'Solicitud', 'N[uú]mero de (?:solicitud|cr[eé]dito|orden|pedido|folio)', 'Cr[eé]dito', 'Orden', 'Pedido') { $m = [regex]::Match($t, "(?im)(?:^|\s)(?:$p)\s*(?:#|No\.?|:)+\s*#?\s*(?<v>[A-Z0-9][A-Z0-9\-]{3,35})\b"); if ($m.Success -and $m.Groups['v'].Value -match '\d.*\d.*\d') { $id = $m.Groups['v'].Value; break } }
  if (-not $id) { $m = [regex]::Matches([string]$url, '(?<=[/=])(\d{4,12}|[0-9a-f]{8}-[0-9a-f\-]{20,30}|[0-9a-f]{24})(?=$|[/?#&])'); if ($m.Count) { $id = $m[$m.Count - 1].Value } }
  $n = LimpiaNombre (Campo $t 'Nombre del cliente|Nombre completo|Cliente|Titular'); if (-not $n) { $n = LimpiaNombre (Campo $t 'Nombre') }
  if ($id -and $n) { $L += @{ fin = $fin; id = $id; nombre = $n; tel = (Tel (Campo $t 'Tel[eé]fono(?: celular)?|Celular')); precio = (Dinero (Campo $t 'Precio de la moto|Precio|Monto de compra')); enganche = (Dinero (Campo $t 'Enganche')); etapa = (Campo $t 'Etapa|Estatus|Estado de la solicitud') } }
  return , $L
}
# ---------- lo que se escribe en el formulario: celular, nombre, moto, precio y enganche ----------
$PROHIBIDO = '\b(nip|contrasena|password|pass|usuario|curp|rfc|clabe|cuenta|tarjeta|ingresos?|sueldo|salario|codigo|token|otp|cp|serie|vin|ocr|cic|clave)\b'
$REFER = '\b(ref|referencias?|familiar(es)?|aval|conocidos?|amigos?|emergencias?|recados?|trabajo|empresa|laboral|empleo)\b'
function Formulario($fin, $campos) {
  $d = @{ fin = $fin; id = ''; tel = ''; nombre = ''; moto = ''; precio = ''; enganche = ''; etapa = '' }; $p = @{}
  foreach ($c in $campos) {
    $e = ([regex]::Replace((Llano $c.n), '[^a-z0-9]+', ' ')).Trim(); $v = ([string]$c.v).Trim(); if (-not $e -or -not $v -or $v.Length -gt 80 -or $e -match $PROHIBIDO -or $e -match $REFER) { continue }
    if ($e -match '\b(tel|telefono|cel|celular|movil|whatsapp|phone)\b') { $x = Tel $v; if ($x) { $d.tel = $x } }
    elseif ($e -match '\bmaterno\b') { $p.z = $v } elseif ($e -match '\b(paterno|apellidos?)\b') { $p.y = $v }
    elseif ($e -match '\bnombres?\b' -and $e -notmatch 'busca|escribe|calle|colonia') { if ($e -match 'segundo') { $p.x = $v } else { $p.a = $v } }
    elseif ($e -match '\bprecio\b|\bmonto de compra\b') { $d.precio = Dinero $v } elseif ($e -match '\benganche\b') { $d.enganche = Dinero $v }
    elseif ($e -match '\b(modelo|marca|moto|motocicleta)\b') { $d.moto = ("$($d.moto) $v").Trim() }
  }
  $n = (@('a', 'x', 'y', 'z') | ForEach-Object { $p[$_] } | Where-Object { $_ }) -join ' '; if ($n -notmatch '\d') { $d.nombre = $n.ToUpper() }
  if ($d.tel) { return $d }; return $null
}
# muestra SIN datos personales de una pagina que todavia no se sabe leer: solo quedan las palabras de esta lista, lo demas se tapa
$SABIDAS = 'id folio solicitud solicitudes cliente clientes nombre completo titular telefono celular correo enganche precio monto compra plazo semanas meses estatus estado etapa fecha moto modelo marca credito orden pedido numero entregada entregado aprobada aprobado rechazada pendiente firmada activa cancelada venta ventas sucursal vendedor asesor pago semanal total de del la el y en a no detalle ver nueva lista buscar'.Split(' ')
function Tapada($t) { return [regex]::Replace([string]$t, '[\p{L}\p{N}]+', { param($m) $w = $m.Value; if ($SABIDAS -contains (Llano $w)) { $w } elseif ($w -match '^\d+$') { '9' * $w.Length } else { ([regex]::Replace(([regex]::Replace($w, '\d', '9')), '\p{L}', 'x')) } }) }

# ---------- navegador ----------
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, WindowsBase
if (-not ('NmF' -as [type])) { Add-Type -TypeDefinition 'using System;using System.Text;using System.Runtime.InteropServices;public static class NmF{[DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetClassName(IntPtr h,StringBuilder s,int n);public static string T(IntPtr h){var s=new StringBuilder(500);GetWindowText(h,s,500);return s.ToString();}public static string C(IntPtr h){var s=new StringBuilder(100);GetClassName(h,s,100);return s.ToString();}}' }
$AE = [Windows.Automation.AutomationElement]; $CT = [Windows.Automation.ControlType]; $VP = [Windows.Automation.ValuePattern]
function Con($tipo) { return (New-Object Windows.Automation.PropertyCondition ($AE::ControlTypeProperty, $tipo)) }
function Documento($h) {   # la pagina de la pestana al frente y su direccion
  $w = $AE::FromHandle($h); $d = $w.FindFirst([Windows.Automation.TreeScope]::Descendants, (Con $CT::Document)); if (-not $d) { return $null }
  $u = ''; try { $u = [string]$d.GetCurrentPattern($VP::Pattern).Current.Value } catch {}
  return @{ d = $d; url = $u }
}
function Que($url) { $h = ''; try { $h = ([Uri]$url).Host.ToLower() } catch { return '' }; foreach ($k in $SITIOS.Keys) { if ($h -match $SITIOS[$k]) { return $k } }; return '' }
function Junta($doc, $tipo, $conValor) {   # todos los textos o campos de una vez (rapido)
  $cr = New-Object Windows.Automation.CacheRequest; $cr.Add($AE::NameProperty); if ($conValor) { $cr.Add($VP::ValueProperty); $cr.Add($AE::IsPasswordProperty) }
  $a = $cr.Activate(); try { $r = $doc.FindAll([Windows.Automation.TreeScope]::Descendants, (Con $tipo)) } finally { $a.Dispose() }
  return , $r
}
function Texto($doc) { $sb = New-Object Text.StringBuilder; foreach ($e in (Junta $doc $CT::Text $false)) { $n = $e.Cached.Name; if ($n) { [void]$sb.AppendLine($n.Trim()) }; if ($sb.Length -gt 120000) { break } }; return $sb.ToString() }
$MixTx = New-Object Windows.Automation.OrCondition ([Windows.Automation.Condition[]]@((Con $CT::Text), (Con $CT::Edit), (Con $CT::ComboBox)))
function Campos($doc, $fin) {   # si el cuadro no trae nombre se usa el id de la pagina o el letrero de arriba
  $cr = New-Object Windows.Automation.CacheRequest; foreach ($k in $AE::NameProperty, $AE::HelpTextProperty, $AE::AutomationIdProperty, $AE::ControlTypeProperty, $AE::IsPasswordProperty, $VP::ValueProperty) { $cr.Add($k) }
  $a = $cr.Activate(); try { $r = $doc.FindAll([Windows.Automation.TreeScope]::Descendants, $MixTx) } finally { $a.Dispose() }; $o = @(); $ult = ''
  foreach ($e in $r) {
    $n = ([string]$e.Cached.Name).Trim(); if ($e.Cached.ControlType -eq $CT::Text) { if ($n.Length -gt 2 -and $n -match '[A-Za-z]{2}') { $ult = $n }; continue }
    $l = $ult; $ult = ''; if ($e.Cached.IsPassword) { continue }; $v = ''; try { $v = [string]$e.GetCachedPropertyValue($VP::ValueProperty) } catch {}; if (-not $v) { continue }
    $id = [string]$e.Cached.AutomationId; if ($id -match 'Alterno') { continue }; if ($id -eq 'formularioSolicitudTelefonoCelular') { $n = 'Celular' } elseif (-not $n) { $n = ([string]$e.Cached.HelpText).Trim(); if (-not $n -and $fin -ne 'MAXIKASH' -and $l.Length -lt 60) { $n = $l } }
    if ($n) { $o += @{ n = $n; v = $v } }
  }
  return , $o
}
function UneRenglones($t) {   # «Cliente:» y el nombre llegan como dos textos: se vuelven a juntar
  $o = New-Object Collections.Generic.List[string]
  foreach ($l in ($t -split "\r?\n")) { $l = $l.Trim(); if (-not $l) { continue }; if ($o.Count -and $o[$o.Count - 1] -match ':\s*$' -and $l -notmatch "^(?:$ETQ)\s*:") { $o[$o.Count - 1] += ' ' + $l } else { $o.Add($l) } }
  return ($o -join "`n")
}

# ---------- mandar ----------
$Url = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'; if ($Cfg.url) { $Url = [string]$Cfg.url }
$Llave = $(if ($Cfg.tok) { [string]$Cfg.tok } else { [string]$Cfg.tokp })   # la de gerentes o la de vendedores
function Crm($req) {
  $req.impr = $Llave; $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $req } | ConvertTo-Json -Compress -Depth 6))
  $q = [Net.WebRequest]::Create($Url); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 60000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close(); $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Timeout = 60000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close(); return ($t | ConvertFrom-Json)
}
$script:Vistos = @{}; $script:Cola = New-Object Collections.ArrayList; $script:ColaAt = [datetime]::MinValue
function Anota($x) {
  $k = if ($x.id) { "$($x.fin)|$($x.id)" } else { "$($x.fin)|t$($x.tel)" }; $h = "$($x.nombre)|$($x.tel)|$($x.precio)|$($x.enganche)|$($x.etapa)|$($x.moto)"
  if ($script:Vistos[$k] -eq $h) { return }; $script:Vistos[$k] = $h
  foreach ($y in @($script:Cola)) { if ($y._k -eq $k) { $script:Cola.Remove($y) } }; $x._k = $k; [void]$script:Cola.Add($x)
}
function Manda {
  if (-not $script:Cola.Count -or (Get-Date) -lt $script:ColaAt) { return }
  $l = @($script:Cola | Select-Object -First 60); $script:ColaAt = (Get-Date).AddSeconds(20)
  if ($Cfg.prueba -or -not $Llave) { foreach ($x in $l) { [IO.File]::AppendAllText((Join-Path $Aqui 'financieras-prueba.txt'), "$($x.fin)|$($x.id)|$($x.nombre)|$($x.tel)|$($x.precio)|$($x.enganche)|$($x.etapa)`r`n", $Utf8); $script:Cola.Remove($x) }; return }
  try {
    $r = Crm @{ op = 'vta_fin'; l = @($l | ForEach-Object { @{ fin = $_.fin; id = $_.id; nombre = $_.nombre; tel = $_.tel; precio = $_.precio; enganche = $_.enganche; etapa = $_.etapa; moto = $_.moto } }) }
    if ($r.ok) { foreach ($x in $l) { $script:Cola.Remove($x) }; Log "$($l.Count) solicitudes al CRM ($($r.n) nuevas o cambiadas)"; if ($script:Cola.Count) { $script:ColaAt = Get-Date } } else { Log "el CRM no las acepto: $($r.err)"; $script:ColaAt = (Get-Date).AddMinutes(5) }
  } catch { Log ('no se mando: ' + $_.Exception.Message); $script:ColaAt = (Get-Date).AddMinutes(1) }
}
$script:Muestras = @{}
function Muestra($fin, $url, $t) {   # una por pagina y por dia, tapada: con esto Claude aprende a leer las paginas nuevas
  $ru = ''; try { $ru = ([Uri]$url).AbsolutePath -replace '[0-9a-f\-]{8,}|\d+', '9' } catch {}; $k = "$fin $ru"; if ($script:Muestras[$k] -eq (Get-Date).Date -or $t.Length -lt 80) { return }; $script:Muestras[$k] = (Get-Date).Date
  $j = @{ fin = $fin; ruta = $ru; texto = (Tapada $t).Substring(0, [math]::Min(12000, (Tapada $t).Length)) } | ConvertTo-Json -Compress
  if ($Cfg.prueba -or -not $Cfg.tok) { [IO.File]::WriteAllText((Join-Path $Aqui 'muestra-prueba.json'), $j, $Utf8); return }
  try { [void](Crm @{ op = 'sic_subir'; tipo = 'archivo'; reemplazar = 1; nombre = ((Get-Date).ToString('yyyy-MM-dd') + " muestra $($fin.ToLower()) " + [math]::Abs($k.GetHashCode()) + '.json'); b64 = [Convert]::ToBase64String($Utf8.GetBytes($j)) }) } catch {}
}
$TITULO = 'galgo|maxi ?web|maxi ?kash|atrato'; $script:VistaAt = Get-Date
$script:Tit = ''; $script:TitAt = [datetime]::MinValue; $script:Es = ''; $script:Hue = ''
function Mira {
  $h = [NmF]::GetForegroundWindow(); if ([NmF]::C($h) -ne 'Chrome_WidgetWin_1') { return }   # Chrome y Edge
  if ([NmF]::T($h) -notmatch $TITULO) { return }; $script:VistaAt = Get-Date   # por el titulo de la ventana: las demas paginas ni se tocan (leerlas hacia lento el navegador)
  $t = "$h|" + [NmF]::T($h); if ($t -eq $script:Tit -and -not $script:Es -and (Get-Date) -lt $script:TitAt) { return }   # misma pestana que no es financiera: se vuelve a ver cada 12 s (pudo cambiar de pagina)
  $d = Documento $h; if (-not $d -or -not $d.url) { return }
  $fin = Que $d.url; $script:Tit = $t; $script:TitAt = (Get-Date).AddSeconds(12); $script:Es = $fin; if (-not $fin) { return }
  $x = UneRenglones (Texto $d.d); $c = Campos $d.d $fin; $hu = "$fin|$($d.url)|$($x.GetHashCode())|" + (($c | ForEach-Object { $_.v }) -join '|').GetHashCode(); if ($hu -eq $script:Hue) { return }; $script:Hue = $hu
  $L = Tarjetas $fin $x $d.url; foreach ($y in $L) { Anota $y }
  $f = Formulario $fin $c; if ($f) { Anota $f }
  if (-not $L.Count -and -not $f) { Muestra $fin $d.url $x }
}
if (-not $SoloFunciones) {
  $mx = New-Object Threading.Mutex($false, ('Local\Financieras-' + (Split-Path -Leaf $Base))); try { if (-not $mx.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }
  Log 'arranca'; $err = ''; try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch {}   # nunca le quita velocidad a los cuadros
  while ($true) {
    $ms = 3000; if (((Get-Date) - $script:VistaAt).TotalMinutes -gt 3 -and -not $script:Cola.Count) { Log 'ya no hay financieras a la vista: se apaga'; exit 0 }
    try { $sw = [Diagnostics.Stopwatch]::StartNew(); Mira; Manda; if ($sw.ElapsedMilliseconds -gt 800) { $ms = [math]::Min(20000, $sw.ElapsedMilliseconds * 8) } }   # pagina pesada: se mira menos seguido
    catch { $m = $_.Exception.Message; if ($m -ne $err) { $err = $m; Log "aviso: $m (linea $($_.InvocationInfo.ScriptLineNumber))" }; $ms = 5000 }
    Start-Sleep -Milliseconds $ms
  }
}
