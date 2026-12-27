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
$FRASE = '\b(por|este|esta|conducto|autoriz\w*|acept\w*|expresamente|declar\w*|consult\w*|t[eé]rminos|privacidad|aviso|que|para|con|tu|tus|su|sus|c[oó]digo|solicitud|cr[eé]dito|contrato|informaci[oó]n|datos|continuar|selecciona)\b'   # Atrato: el texto legal «Por este conducto autorizo...» se tomaba como nombre
function LimpiaNombre($n) { $n = (([string]$n) -replace '\s+', ' ').Trim(); if ($n -match '\d|@|:' -or $n -match $FRASE -or ($n -split ' ').Count -lt 2 -or $n.Length -gt 70) { return '' }; return $n.ToUpper() }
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
  $x = Ficha $fin $t $url; if ($x.id -and $x.nombre) { $L += $x }
  return , $L
}
# una sola solicitud abierta (Galgo o Atrato); lo que no se ve queda en ''
$CORTA = '^(?:Cliente|Nombre|Tel|Cel|Correo|Email|Identificaci|CURP|RFC|Moto|Oferta|Gesti|Tus tareas|Direcci|Domicilio|Fecha|Estado|Estatus|Etapa|Ver\b|Editar|Copiar|Enviar|Descargar|Aprobad|Rechazad|Pendiente|Validaci|Precio|Enganche|Vendedor|Sucursal|Ocupaci|Ingres|Informaci)'
function NombreTras($r, $et) {   # el nombre despues de su letrero, aunque venga en pedazos («PEDRO» / «SOLIS MEJIA»)
  $m = [regex]::Match($r, "(?im)^[ \t]*(?:$et)[ \t]*:?[ \t]*(?=\n|$)"); if (-not $m.Success) { return '' }; $o = ''; $n = 0
  foreach ($l in ($r.Substring($m.Index + $m.Length) -split "\n")) { $l = $l.Trim(); if (-not $l -or (-not $o -and $l -match '^(?:Cliente|Nombre(?: completo)?)\s*:?$')) { continue }; if ($l -match '[\d@:$]' -or $l -match $CORTA) { break }; $o = "$o $l".Trim(); $n++; if (($o -split ' ').Count -ge 3 -or $n -ge 5) { break } }
  return (LimpiaNombre $o)
}
function Ficha($fin, $texto, $url) {
  $t = ([string]$texto) -replace "`r", ''; $x = @{ fin = $fin; id = ''; nombre = ''; tel = ''; precio = ''; enganche = ''; etapa = ''; moto = '' }
  if ($fin -eq 'GALGO') {   # ficha abierta en el tablero: «Id: 68919697300 / Aprobado / Informacion del cliente / (Cliente) / NOMBRE / Telefono / +52...»
    $t = [regex]::Replace($t, '[ \t]*(Informaci[o\u00f3]n del cliente|Moto y oferta|Moto seleccionada|Oferta seleccionada|Gesti[o\u00f3]n de venta|Tus tareas)[ \t]*', "`n`$1`n")   # los letreros son botones: su nombre trae todo junto en un renglon
    $m = [regex]::Match($t, '(?m)^\s*Id\s*[:#]?\s*(\d{9,15})\s*$'); if (-not $m.Success) { $m = [regex]::Match($t, '\bId:\s*(\d{6,15})\b') }
    if ($m.Success) { $x.id = $m.Groups[1].Value; $r = $t.Substring($m.Index + $m.Length) } else { $q = [regex]::Match([string]$url, '(?i)[?&]deal_?id=(\d{9,15})(?=$|[&#])|/checkout-dealer/(\d{9,15})(?=$|[/?#])'); if (-not $q.Success) { return $x }; $x.id = $q.Groups[1].Value + $q.Groups[2].Value; $k = [regex]::Match($t, 'Informaci[o\u00f3]n del cliente'); if (-not $k.Success) { return $x }; $r = $t.Substring($k.Index) }
    $k = $r.IndexOf('Tus tareas'); if ($k -gt 0) { $r = $r.Substring(0, $k) }
    $et = [string](($r -split "\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -First 1)); if ($et -notmatch 'nformaci' -and $et.Length -le 30) { $x.etapa = $et }
    $x.nombre = NombreTras $r 'Informaci[o\u00f3]n del cliente'; if (-not $x.nombre) { $x.nombre = NombreTras $r 'Cliente|Nombre del cliente|Nombre completo' }
    $mo = [regex]::Match($r, 'Moto (?:y oferta|seleccionada)\s*\n(?:\s*Moto seleccionada\s*\n)?\s*([^\n$]+)').Groups[1].Value -replace '\W*Precio.*$', '' -replace '\s*\u2022\s*', ' '; $x.moto = $mo.Trim()
    $x.precio = Dinero ([regex]::Match($r, '(?:Precio\s*)?(\$\s*[\d.,]+)').Groups[1].Value); $x.enganche = Dinero ([regex]::Match($r, 'Enganche:?\s*(\$?\s*[\d.,]+)').Groups[1].Value)
    $x.tel = Tel ([regex]::Match($r, 'Tel[e\u00e9]fono\s*\n?\s*(\+?[\d ]{10,18})').Groups[1].Value); return $x
  }
  # Atrato: el numero es de 7 digitos y sale en la pagina o en la direccion (nunca el del comercio, la sucursal o el asesor)
  if ([string]$url -match '^https?://comercios\.' -and @([regex]::Matches($t, '(?<![\d.,$])\d{7}(?![\d.,])') | ForEach-Object { $_.Value } | Select-Object -Unique).Count -gt 1) { return $x }   # lista con varios clientes: no se adivina
  foreach ($p in 'ID', 'Folio', 'Solicitud', 'N[uú]mero de (?:solicitud|cr[eé]dito|orden|pedido|folio)', 'Cr[eé]dito', 'Orden', 'Pedido') { $m = [regex]::Match($t, "(?im)(?:^|\s)(?:$p)[ \t]*(?:(?:#|No\.?|:)+\s*#?|\n[ \t]*#?)[ \t]*(\d{6,9})(?![\d.,\-])"); if ($m.Success) { $x.id = $m.Groups[1].Value; break } }
  if (-not $x.id) { $m = [regex]::Matches([string]$url, '(?i)(?:(?<=/)|[?&](?!(?:com|suc|adv|ase|tel|phone|cel|code|cod|otp|nip|cp|t|ts|time)\w*=)\w+=)(\d{6,9})(?=$|[/?#&])'); if ($m.Count) { $x.id = $m[$m.Count - 1].Groups[1].Value } }
  $n = LimpiaNombre (Campo $t 'Nombre del cliente|Nombre completo|Cliente|Titular'); if (-not $n) { $n = LimpiaNombre (Campo $t 'Nombre') }
  $x.nombre = $n; $x.tel = Tel (Campo $t 'Tel[eé]fono(?: celular)?|Celular'); $x.precio = Dinero (Campo $t 'Precio de la moto|Precio|Monto de compra'); $x.enganche = Dinero (Campo $t 'Enganche'); $x.etapa = Campo $t 'Etapa|Estatus|Estado de la solicitud'; if ($x.etapa.Length -gt 40) { $x.etapa = '' }
  return $x
}
# ---------- lo que se escribe en el formulario: celular, nombre, moto, precio y enganche ----------
$PROHIBIDO = '\b(nip|contrasena|password|pass|usuario|curp|rfc|clabe|cuenta|tarjeta|ingresos?|sueldo|salario|codigo|token|otp|cp|serie|vin|ocr|cic|clave)\b'
$REFER = '\b(ref|referencias?|familiar(es)?|aval|conocidos?|amigos?|emergencias?|recados?|trabajo|empresa|laboral|empleo)\b'
function Formulario($fin, $campos, [switch]$SinTel) {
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
  if ($d.tel -or ($SinTel -and ($d.nombre -or $d.precio))) { return $d }; return $null
}
# ---------- juntar lo de varias paginas de LA MISMA solicitud ----------
# Atrato pide el celular en una pagina, el nombre en otra y el numero sale en otra; en Galgo cada captura trae su propia direccion. Se junta mientras sea el mismo cliente; si hay duda, se empieza de nuevo
$script:Ses = @{}
function Parecido($a, $b) { $p = @((Llano $a) -split ' ' | Where-Object { $_ }); $q = @((Llano $b) -split ' ' | Where-Object { $_ }); if ($p.Count -gt $q.Count) { $p, $q = $q, $p }; foreach ($w in $p) { if (-not @($q | Where-Object { $_.StartsWith($w) -or $w.StartsWith($_) }).Count) { return $false } }; return $true }   # el mismo a medio escribir; un solo apellido igual NO basta
function Liga($fin, $url, $x, $f) {   # $x = lo que dice la pagina, $f = lo escrito en sus cuadros
  $h = ''; $ru = ''; try { $z = [Uri]$url; $h = $z.Host.ToLower(); $ru = $z.AbsolutePath } catch {}
  if ($fin -eq 'GALGO') { $m = [regex]::Match($ru, '/checkout-dealer/([^/]+)'); if ($m.Success) { $k = 'G|' + $m.Groups[1].Value } elseif ($x.id) { $k = 'G|' + $x.id } else { $k = '' } }
  elseif ($h -match '^comercios\.') { $k = '' } else { $k = 'A' }   # en el portal del comercio salen muchos clientes: ahi no se junta nada
  $o = @{}; foreach ($c in $x.Keys) { $o[$c] = $x[$c] }; if ($f) { foreach ($c in 'nombre', 'tel', 'precio', 'enganche', 'moto') { if (-not $o[$c] -and $f[$c]) { $o[$c] = $f[$c] } } }
  if (-not $k) { return $o }
  $s = $script:Ses[$k]; $ent = $k -eq 'A' -and $ru -match '(?i)/(register|login|sign-?in|registro)\b'   # en Atrato cada cliente entra con su cuenta: otra entrada = otro cliente
  if ($s -and (((Get-Date) - $s.at).TotalMinutes -gt 45 -or ($ent -and -not $s.ent) -or ($s.id -and $o.nombre -and $s.nombre -and -not (Parecido $o.nombre $s.nombre)) -or ($s.id -and $o.tel -and $s.tel -and $o.tel -ne $s.tel))) { $s = $null }
  if (-not $s) { $s = @{}; if ($script:Ses.Count -gt 60) { $script:Ses = @{} } }
  if ($s.id -and $o.id -and $s.id -ne $o.id) { $s.precio = ''; $s.enganche = ''; $s.etapa = '' }
  foreach ($c in 'id', 'nombre', 'tel', 'precio', 'enganche', 'moto', 'etapa') { if ($o[$c]) { $s[$c] = $o[$c] } else { $o[$c] = [string]$s[$c] } }; $s.at = Get-Date; $s.ent = $ent; $script:Ses[$k] = $s
  return $o
}
# muestra SIN datos personales de una pagina que todavia no se sabe leer: solo quedan las palabras de esta lista, lo demas se tapa
$SABIDAS = 'id folio solicitud solicitudes cliente clientes nombre completo titular telefono celular correo enganche precio monto compra plazo semanas meses estatus estado etapa fecha moto modelo marca credito orden pedido numero entregada entregado aprobada aprobado rechazada pendiente firmada activa cancelada venta ventas sucursal vendedor asesor pago semanal total de del la el y en a no detalle ver nueva lista buscar informacion oferta seleccionada gestion tareas validaciones propuesta comercial negocio negocios crear contrato contratos imprimir firma firmar firmado documentos felicidades autoriza codigo continuar enviar subir factura desembolso dispersado titulo'.Split(' ')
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
$TxBt = New-Object Windows.Automation.OrCondition ([Windows.Automation.Condition[]]@((Con $CT::Text), (Con $CT::Button), (Con $CT::Hyperlink)))
function TextoB($doc) {   # Galgo y Atrato: los letreros que se despliegan son botones y el navegador NO da sus letras como texto (por eso nunca se leia una ficha de Galgo)
  $cr = New-Object Windows.Automation.CacheRequest; $cr.Add($AE::NameProperty); $cr.Add($AE::ControlTypeProperty); $a = $cr.Activate(); try { $r = $doc.FindAll([Windows.Automation.TreeScope]::Descendants, $TxBt) } finally { $a.Dispose() }
  $sb = New-Object Text.StringBuilder; $ub = ''
  foreach ($e in $r) { $n = ([string]$e.Cached.Name).Trim(); if (-not $n) { continue }; if ($e.Cached.ControlType -eq $CT::Text) { if ($ub -and $ub.Contains($n)) { continue }; $ub = '' } else { $ub = $n }; [void]$sb.AppendLine($n); if ($sb.Length -gt 120000) { break } }
  return $sb.ToString()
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
function Crm($req) {   # siempre $script:Url: con $Url a secas, llamado desde Muestra($url), se mandaba a la pagina de la financiera y no al CRM
  $req.impr = $Llave; $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $req } | ConvertTo-Json -Compress -Depth 6))
  $q = [Net.WebRequest]::Create($script:Url); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 60000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close(); $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Timeout = 60000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close(); return ($t | ConvertFrom-Json)
}
$script:Vistos = @{}; $script:Cola = New-Object Collections.ArrayList; $script:ColaAt = [datetime]::MinValue
function Anota($x) {
  if (-not $x.nombre -and -not $x.tel) { return }; $k = if ($x.id) { "$($x.fin)|$($x.id)" } else { "$($x.fin)|t$($x.tel)" }; $h = "$($x.nombre)|$($x.tel)|$($x.precio)|$($x.enganche)|$($x.etapa)|$($x.moto)"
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
function Enlaces($doc) {   # a donde llevan los enlaces de la pagina, sin datos: numeros en 9 y claves en h
  $cr = New-Object Windows.Automation.CacheRequest; $cr.Add($VP::ValueProperty); $a = $cr.Activate(); try { $r = $doc.FindAll([Windows.Automation.TreeScope]::Descendants, (Con $CT::Hyperlink)) } finally { $a.Dispose() }; $o = @{}
  foreach ($e in $r) { $v = ''; try { $v = [string]$e.GetCachedPropertyValue($VP::ValueProperty) } catch {}; if (-not (Que $v)) { continue }; $o[(RutaT $v)] = 1; if ($o.Count -ge 40) { break } }
  return @($o.Keys | Sort-Object)
}
function RutaT($url) {   # /mx/dealer/deals?dealId=99999999999
  try { $z = [Uri]$url } catch { return '' }
  $p = @($z.AbsolutePath -split '/' | ForEach-Object { if ($_ -match '^\d+$') { '9' * $_.Length } elseif ($_ -match '^v\d$') { $_ } elseif ($_ -match '\d|%|@' -or $_.Length -gt 40) { 'h' } else { $_ } }) -join '/'
  $q = @($z.Query.TrimStart('?') -split '&' | Where-Object { $_ } | ForEach-Object { $k, $v = $_ -split '=', 2; ($k -replace '\d', '9') + '=' + $(if ($v -match '^\d+$') { '9' * $v.Length } elseif ($v) { 'h' }) }) -join '&'
  return $p + $(if ($q) { "?$q" })
}
function Muestra($fin, $pag, $t, $doc, $campos, $x) {   # una por tipo de pagina y por dia, tapada: con esto Claude aprende a leer las paginas nuevas
  $rt = RutaT $pag; $ru = ($rt -replace '9+', '9') + $(if ($t -match 'Tus tareas|nformaci.n del cliente|\bId\b|\bFolio\b') { ' ficha' }); $k = "$fin $ru"; if ($script:Muestras[$k] -eq (Get-Date).Date -or $t.Length -lt 80) { return }; $script:Muestras[$k] = (Get-Date).Date
  $ta = Tapada $t; if ($ta.Length -gt 16000) { $ta = $ta.Substring(0, 6000) + "`n...`n" + $ta.Substring($ta.Length - 10000) }   # la ficha se dibuja al final de la pagina
  $en = @(); try { $en = @(Enlaces $doc) } catch {}
  $j = @{ fin = $fin; ruta = $rt; titulo = (Tapada ([NmF]::T([NmF]::GetForegroundWindow()))); letras = $t.Length; vi = $(if ($x) { @('id', 'nombre', 'tel' | Where-Object { $x[$_] }) -join ' ' } else { '' }); cuadros = @($campos | Select-Object -First 40 | ForEach-Object { Tapada $_.n }); enlaces = $en; texto = $ta } | ConvertTo-Json -Compress -Depth 4
  if ($Cfg.prueba -or -not $Llave) { [IO.File]::WriteAllText((Join-Path $Aqui 'muestra-prueba.json'), $j, $Utf8); return }
  try {
    $no = (Get-Date).ToString('yyyy-MM-dd') + " muestra $($fin.ToLower()) " + [math]::Abs([long]$k.GetHashCode()) + '.json'; $b6 = [Convert]::ToBase64String($Utf8.GetBytes($j))
    $r = Crm $(if ($Cfg.tok) { @{ op = 'sic_subir'; tipo = 'archivo'; reemplazar = 1; nombre = $no; b64 = $b6 } } else { @{ op = 'vta_fin'; nombre = $no; mu = $b6; l = @() } })   # las compus de vendedores no suben archivos: va por la puerta de las financieras (servidor v245)
    Log $(if ($r.ok) { "muestra tapada de $ru al CRM" } else { "la muestra no se acepto: $($r.err)" })
  } catch { Log ('la muestra no se mando: ' + $_.Exception.Message) }
}
function Deta($fin, $pag, $x) {   # que vio en cada tipo de pagina, sin ningun dato: sube cada hora con el registro de la compu
  $l = "|leefin|$fin|$((RutaT $pag) -replace '9+', '9')|" + (('id', 'nombre', 'tel' | ForEach-Object { "$_=" + $(if ($x -and $x[$_]) { 'si' } else { 'no' }) }) -join ' '); if ($script:Dije[$l]) { return }; $script:Dije[$l] = 1
  try { $f = Join-Path $Aqui ('detalle-' + (Get-Date).ToString('yyyy-MM-dd') + '.txt'); if ((Test-Path $f) -and [IO.File]::ReadAllText($f, $Utf8).Contains($l)) { return }; [IO.File]::AppendAllText($f, (Get-Date).ToString('HH:mm:ss') + $l + "`r`n", $Utf8) } catch {}
}
$script:Dije = @{}
$TITULO = '^seller\b|galgo|maxi ?web|maxi ?kash|atrato'; $script:VistaAt = Get-Date
$script:Tit = ''; $script:TitAt = [datetime]::MinValue; $script:Es = ''; $script:Hue = ''
function Mira {
  $h = [NmF]::GetForegroundWindow(); if ([NmF]::C($h) -ne 'Chrome_WidgetWin_1') { return }   # Chrome y Edge
  if ([NmF]::T($h) -notmatch $TITULO) { return }; $script:VistaAt = Get-Date   # por el titulo de la ventana: las demas paginas ni se tocan (leerlas hacia lento el navegador)
  $t = "$h|" + [NmF]::T($h); if ($t -eq $script:Tit -and -not $script:Es -and (Get-Date) -lt $script:TitAt) { return }   # misma pestana que no es financiera: se vuelve a ver cada 12 s (pudo cambiar de pagina)
  $d = Documento $h; if (-not $d -or -not $d.url) { return }
  $fin = Que $d.url; $script:Tit = $t; $script:TitAt = (Get-Date).AddSeconds(12); $script:Es = $fin; if (-not $fin) { return }
  $x = UneRenglones $(if ($fin -eq 'MAXIKASH') { Texto $d.d } else { TextoB $d.d }); $c = Campos $d.d $fin; $hu = "$fin|$($d.url)|$($x.GetHashCode())|" + (($c | ForEach-Object { $_.v }) -join '|').GetHashCode(); if ($hu -eq $script:Hue) { return }; $script:Hue = $hu
  if ($fin -eq 'MAXIKASH') {
    $L = Tarjetas $fin $x $d.url; foreach ($y in $L) { Anota $y }
    $f = Formulario $fin $c; if ($f) { Anota $f }
    if (-not $L.Count -and -not $f) { Muestra $fin $d.url $x $d.d $c $null }; return
  }
  $v = Ficha $fin $x $d.url; $y = Liga $fin $d.url $v (Formulario $fin $c -SinTel); if ($y.tel -or ($y.id -and $y.nombre)) { Anota $y }
  Deta $fin $d.url $v; if (-not ($v.id -and $v.nombre)) { Muestra $fin $d.url $x $d.d $c $v }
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
