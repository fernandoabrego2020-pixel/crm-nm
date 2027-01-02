# agente.ps1 - Novamotos: programa base de la compu (uno solo por compu)
# - Prende y cuida los modulos de la carpeta «programa» (ventanas y los que se agreguen despues).
# - Se actualiza solo: cada 5 min mira version.json en la pagina del CRM. Si algo sale mal, regresa a la version anterior.
# - En las agencias imprime lo que manda el CRM y corre sicar-subir.ps1, igual que siempre.
param([switch]$Relevo)
$ErrorActionPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Net.ServicePointManager]::DefaultConnectionLimit = 24   # una respuesta con error deja la conexion tomada un rato; con el limite normal (2) lo demas se quedaba esperando
$D = Split-Path -Parent $MyInvocation.MyCommand.Path
$Prog = Join-Path $D 'programa'
$Utf8 = New-Object Text.UTF8Encoding $false
# la prueba vive en otra carpeta y no estorba al programa de la agencia
$mx = New-Object Threading.Mutex($false, ('Local\' + (Split-Path -Leaf $D)))
$mio = $false; try { $mio = $mx.WaitOne($(if ($Relevo) { 20000 } else { 0 })) } catch [Threading.AbandonedMutexException] { $mio = $true }
if (-not $mio) {
  $vv = Join-Path $D 'vivo.txt'; if ($Relevo -or -not (Test-Path $vv) -or ((Get-Date) - (Get-Item $vv).LastWriteTime).TotalMinutes -lt 12) { exit }   # ya hay uno trabajando
  foreach ($x in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.ProcessId -ne $PID -and ([string]$_.CommandLine).Contains((Join-Path $D 'agente.ps1')) })) { Stop-Process -Id $x.ProcessId -Force }   # se trabo: entra este en su lugar
  try { $mio = $mx.WaitOne(15000) } catch [Threading.AbandonedMutexException] { $mio = $true }; if (-not $mio) { exit }; $Trabado = $true
}
# si esta version del agente no se sostiene (4 arranques sin durar un minuto), regresa solo todo a la version anterior. Va aqui arriba y sin usar nada de abajo, para que sirva aunque lo de abajo este mal
$AgB = Join-Path $D 'agente-bueno.txt'; $AgN = Join-Path $D 'agente-veces.txt'; $AgA = Join-Path $D 'agente.ps1.antes'; $AgV = 0; $AgH = ''
try {
  $h = [Security.Cryptography.SHA256]::Create(); $AgH = [BitConverter]::ToString($h.ComputeHash([IO.File]::ReadAllBytes((Join-Path $D 'agente.ps1')))); $x = ''; if ([IO.File]::Exists($AgB)) { $x = [IO.File]::ReadAllText($AgB) }
  if ($x -ne $AgH -and [IO.File]::Exists($AgA)) {
    $n = 1; if ([IO.File]::Exists($AgN)) { $q = [IO.File]::ReadAllText($AgN) -split '\|'; if ($q[0] -eq $AgH) { $n = 1 + [int]$q[1] } }; [IO.File]::WriteAllText($AgN, "$AgH|$n")
    if ($n -gt 4) {
      $an = Join-Path $D 'programa-anterior'; $vm = ''; try { $vm = [string]([IO.File]::ReadAllText((Join-Path $Prog 'version.json')) | ConvertFrom-Json).version } catch {}
      [IO.File]::AppendAllText((Join-Path $D 'registro.txt'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " REGRESO: el agente de la $vm no se sostiene`r`n")
      foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.ProcessId -ne $PID -and ([string]$_.CommandLine).Contains($Prog + '\') })) { Stop-Process -Id $p.ProcessId -Force }
      if (Test-Path (Join-Path $an 'version.json')) { if ($vm) { [IO.File]::WriteAllText((Join-Path $D 'version-mala.txt'), $vm) }; Get-ChildItem $an -Recurse -File | ForEach-Object { $z = Join-Path $Prog $_.FullName.Substring($an.Length + 1); New-Item -ItemType Directory -Force -Path (Split-Path $z) | Out-Null; Copy-Item $_.FullName $z -Force }; Remove-Item $an -Recurse -Force }
      Copy-Item $AgA (Join-Path $D 'agente.ps1') -Force; Remove-Item $AgA, $AgN -Force; $mx.ReleaseMutex()
      Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $D 'agente.ps1') + '"'), '-Relevo') -WindowStyle Hidden; exit
    }
  }
} catch {}
function Log($t) {
  $f = Join-Path $D 'registro.txt'; if ((Test-Path $f) -and (Get-Item $f).Length -gt 2MB) { Move-Item $f "$f.1" -Force }
  Add-Content -Path $f -Value ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $t)
}
$cfg = Get-Content (Join-Path $D 'cfg.json') -Raw | ConvertFrom-Json
$U = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'
$Pag = 'https://fernandoabrego2020-pixel.github.io/crm-nm/'
if ($cfg.pagina) { $Pag = [string]$cfg.pagina }; if ($cfg.url) { $U = [string]$cfg.url }
$Vend = ([string]$cfg.rol -eq 'vendedor')   # compu de vendedor: solo el CRM como app, Pendientes y financieras; sin SICAR, impresora ni compra
function NoVa($n) { return ($Vend -and $n -match '^compra\.ps1$|^extension/') }
function Ver { $f = Join-Path $Prog 'version.json'; if (Test-Path $f) { try { return ([IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json) } catch {} }; return $null }
$script:V = Ver

# ---------- impresora ----------
function ImpHojas {
  $n = @(Get-CimInstance Win32_Printer | Select-Object -ExpandProperty Name)
  $x = ''; $fi = Join-Path $D 'impresora.txt'
  if (Test-Path $fi) { $x = ([IO.File]::ReadAllText($fi)).Trim() }
  if (-not ($x -and ($n -contains $x))) { $x = $n | Where-Object { $_ -match 'Brother|LaserJet|EPSON L|EcoTank|DCP-|MFC-' -and $_ -notmatch 'PDF|XPS|OneNote|Fax|SICAR|tick|POS|TM-' } | Select-Object -First 1 }
  if (-not $x) { $x = (Get-CimInstance Win32_Printer -Filter 'Default=TRUE' | Select-Object -First 1).Name }
  return [string]$x
}
function Api($o) {
  if (-not $o.impr) { $o.impr = $cfg.tok }; if (-not $Vend) { $o.impresora = ImpHojas }; $o.prog = [string]$script:V.version
  $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5))
  $q = [Net.WebRequest]::Create($U); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 120000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close()
  $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = 120000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close()
  try { return ($t | ConvertFrom-Json) } catch {
    Add-Type -AssemblyName System.Web.Extensions; $js = New-Object Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue
    return $js.DeserializeObject($t)
  }
}

# ---------- papeles armados en esta compu (papeles.ps1): que nunca salgan dos juegos ----------
$PapF = Join-Path $D 'papeles\impresos.txt'; $script:PapE = @(); $script:PapM = New-Object Threading.Mutex($false, 'Local\NovamotosPapeles')
function PapModo { if ($script:PapV -ne $script:V.version) { $script:PapV = $script:V.version; $script:PapQ = ''; try { $script:PapQ = [string](([IO.File]::ReadAllText((Join-Path $Prog 'datos.json'), $Utf8) | ConvertFrom-Json).papeles.([string]$cfg.suc)) } catch {} }; return $script:PapQ }
function PapEstado($fo, $k) { $r = ''; if (Test-Path $PapF) { foreach ($l in [IO.File]::ReadAllLines($PapF)) { $x = $l.Split("`t"); if ($x.Count -ge 3 -and $x[0] -eq $fo -and $x[1] -eq $k) { $r = $x[2] } } }; return $r }
function PapMira($r, $f) {   # '' = imprimir normal
  $m = PapModo; if (-not $m) { return '' }; $fo = [string]$r.fol; $k = ([string]$r.dk -split '\|')[0..1] -join '|'
  if ($m -ne 'si') { $d1 = Join-Path $D "papeles\$fo"; if (Test-Path $d1) { Copy-Item $f (Join-Path $d1 'servidor.parte') -Force; Move-Item (Join-Path $d1 'servidor.parte') (Join-Path $d1 'servidor.pdf') -Force }; return '' }
  $t = $false; try { try { $t = $script:PapM.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $t = $true }
    $e = PapEstado $fo $k; if (-not $e -or $e -eq 'mal' -or $e -eq 'srv') { New-Item -ItemType Directory -Force (Split-Path $PapF) | Out-Null; [IO.File]::AppendAllText($PapF, "$fo`t$k`tsrv`t$((Get-Date).ToString('s'))`r`n", $Utf8); return '' }
  } finally { if ($t) { $script:PapM.ReleaseMutex() } }
  $script:PapE = @($script:PapE | Where-Object { $_.j -ne [string]$r.j }) + @{ j = [string]$r.j; fo = $fo; k = $k; f = $f; t = Get-Date }; return 'espera'
}
function PapVe {
  $sig = @(); foreach ($z in $script:PapE) {
    $e = PapEstado $z.fo $z.k; $s = ((Get-Date) - $z.t).TotalSeconds
    if ($e -eq 'va' -and $s -lt 270) { $sig += $z; continue }
    if ($e -eq 'mal' -or $e -eq 'srv' -or -not $e) {
      $im = ImpHojas; $p = Start-Process -FilePath (Join-Path $D 'SumatraPDF.exe') -ArgumentList @('-print-to', ('"' + $im + '"'), '-silent', ('"' + $z.f + '"')) -Wait -PassThru -WindowStyle Hidden; Log "trabajo $($z.j): lo de aqui no salio, va lo del servidor -> $($p.ExitCode)"
      if ($p.ExitCode -eq 0 -and $script:Gu) { ImpSigue $z.j $im } else { try { [void](Api @{ op = 'imp_hecho'; j = $z.j; ok = ($p.ExitCode -eq 0); msg = '' }) } catch {} }; Remove-Item $z.f -Force; continue
    }
    try { $r = Api @{ op = 'imp_hecho'; j = $z.j; ok = $true; at = $(if ($e -eq 'ok') { 0 } else { 1 }); msg = $(if ($e -eq 'ok') { 'salio armada en la compu' } else { 'se quedo a medias en la compu' }) }; if (-not $r.ok) { throw 'x' }; Remove-Item $z.f -Force; Log "trabajo $($z.j): $($z.fo) ya salio de aqui, no se repite" } catch { $sig += $z }
  }; $script:PapE = $sig
}

# ---------- SICAR (igual que antes) ----------
$script:sicUlt = [datetime]::MinValue; $script:sicAct = [datetime]::MinValue
function SicCorre([switch]$Corte) {
  $script:sicUlt = Get-Date; $sp = Join-Path $D 'sicar-subir.ps1'
  $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $sp + '"')); if ($Corte) { $a += '-Corte' }
  if (Test-Path $sp) { try { Start-Process -FilePath 'powershell.exe' -ArgumentList $a -WindowStyle Hidden } catch { Log ('sicar: ' + $_.Exception.Message) } }
}
# ---------- firma (Fer 27-dic: que nadie pueda meter otro programa a las compus aunque entre a GitHub) ----------
# Lo que se baja de la pagina solo se usa si viene firmado con nuestra llave. Aqui va nada mas la parte publica; la que firma NO esta en GitHub.
$FIRMAS = @('<RSAKeyValue><Modulus>0pf06yOHUjmmYbhT2/5D4eDkNXQXq9GpIwe9JpJjVHrir0oX09atDp5yAOAhyR87kd2hkAmO0ZlK2YsF+jSu74D09Z9Ieo4ZQP51+LQ5d02aclfIl/Mn77H9wWa740MTSd6vKI7We6W88odxcYp7q5O+mckPuoBLYEKRow81AzHRlaXZDHkDaoeDYP2YZ0lgyxX03INpXXSvdFeo3EnaDhOcvNcgZUYsxmitIawGZeFsnLKijpmmdxvy36GfokNivMWfOUiB1qtbD6JuD7+7md/PMYGADgzrYybYF6CucxERVtAyNAgaRY2jdz/9/owwGqP7FYEcVuXST7tMmJVoOoRHA8nO49YR/54MxEOeGVCk9Nny4BYqtW933S/v7D0PaAeuEAXQ8gH3UL7sSh9J74hPApQcFU3trP+1CCGccPeSdgjrkZJuNOFzj06/t0GglN6d9BGP6E5CARNFPtWk0aKQqU0hpxY4tltjWF7AS62z9ZRNGCyLkAaSrUPBDvVv</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'); $FirmaT = 'ETY6iSSYBitp1ctwqSRfvEuTOtLghATfQdfXfmjcMa1nhPpxjKl3/E1w7ldDsPvMuXs/qSTU5hZ95YQicBzpDGp6t0Ah8YCbD2ej81xtmDyd17p8BOmJK8GM1IRCZgLF1q7LqMOI/jw92wkEqdBpGLt/6Hmyq8T2HcjO691ReXI+Wl3PUyemXKH9b9qD7LGP18/Ipy8z/5B/pxju1vdtzi04iTFDU7cKGJNkF1AbHGwJbyHKdQUTL5ksUzH0qCYbMCMd0P53reDNc/UetQtpsUmkvytcw51EdnvtT3kdBQNAy0VXWMGL+qZHOI520ZGqvciJ3F0sESwUIqU1l50Q/U4Mejbw2SwFLF149gQ5x7LqqB80b39iQki0qOw8GEc1F8lYz0mHIanhFVOGMMyXi7G6kdBiWGGtStJZYbHRAoKFe5eXZBDx6iyiK9aygK5EyBJxIVN4RsdybKNkKIBCyY1EPQ8ucQ3lk5MdbX28wB0JAdViqlYaP9Gu74WttIcv'
function Firmada($b, $f) {
  if (-not $b -or -not $f) { return $false }; try { $x = [Convert]::FromBase64String(([string]$f).Trim()) } catch { return $false }
  foreach ($k in $FIRMAS) { $c = New-Object Security.Cryptography.RSACryptoServiceProvider; try { $c.PersistKeyInCsp = $false; $c.FromXmlString($k); if ($c.VerifyData([byte[]]$b, 'SHA256', $x)) { return $true } } catch {} finally { $c.Dispose() } }
  return $false
}
$FirmaPide = -not $cfg.prueba -or $cfg.firma   # la compu de prueba baja versiones sin firmar, a menos que se este probando la firma
$FirmaOk = Firmada ($Utf8.GetBytes('novamotos')) $FirmaT; $script:FirmaDicho = ''
function ConFirma($b, $de, $que) {   # $de = donde esta su firma
  if (-not $FirmaPide) { return $true }; $f = ''; try { $f = (New-Object Net.WebClient).DownloadString($de + '?t=' + (Get-Date).Ticks) } catch {}
  $script:FirmaUlt = $f; if (Firmada $b $f) { return $true }; if ($script:FirmaDicho -ne $que) { $script:FirmaDicho = $que; Log "SIN FIRMA: $que no trae nuestra firma, no se instala" }; return $false
}
function SicActualiza {
  try {
    $n = (New-Object Net.WebClient).DownloadData($Pag + 'sicar-subir.ps1?t=' + (Get-Date).Ticks); $sp = Join-Path $D 'sicar-subir.ps1'
    if ($n.Length -gt 5000 -and ([Text.Encoding]::UTF8.GetString($n)).Contains('sic_subir')) {
      $v = ''; if (Test-Path $sp) { $v = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sp)) }
      if ($v -ne [Convert]::ToBase64String($n) -and (ConFirma $n ($Pag + 'sicar-subir.firma') 'sicar-subir')) { [IO.File]::WriteAllBytes($sp, $n); Log 'sicar: script actualizado' }
    }
  } catch { Log ('sicar: no se pudo actualizar: ' + $_.Exception.Message) }
}

# ---------- modulos ----------
$script:Mods = @{}
function Lanza($m) {
  $f = Join-Path $Prog $m.archivo; if (-not (Test-Path $f)) { return $null }
  if ($m.id -eq 'compra' -and $script:Sn -and $script:SnMo -ne 'no' -and (SnListo)) {   # con el permiso dado, las compras y facturas corren como administrador: si no, no podrian escribirle a Claude
    try { if ([string](Get-ScheduledTask -TaskName $SnTc).State -eq 'Running') { $script:CoN = 0; return $null }; if ([int]$script:CoN -lt 3) { $script:CoN = 1 + [int]$script:CoN; Start-ScheduledTask -TaskName $SnTc; return $null } } catch { Log "compra: la tarea no prende ($($_.Exception.Message))" }; $script:CoN = 0
  }
  return (Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $f + '"')) -WindowStyle Hidden -PassThru)
}
$script:LanzaAt = [datetime]::MinValue
function VentanasLista {   # los demas prenden de uno en uno, ya con los cuadros listos y nunca a media venta
  if (((Get-Date) - $script:LanzaAt).TotalSeconds -lt 8) { return $false }
  $oc = Join-Path $Prog 'ocupado.txt'; if ((Test-Path $oc) -and ((Get-Date) - (Get-Item $oc).LastWriteTime).TotalMinutes -lt 2) { return $false }
  $e = $script:Mods['ventanas']; return (-not $e -or -not $e.p -or $e.p.HasExited -or ((Get-Date) - $e.p.StartTime).TotalSeconds -gt 25)
}
$BuenaF = Join-Path $D 'version-buena.txt'; $SaluS = $(if ($env:NM_SALUD) { [int]$env:NM_SALUD } else { 240 })
function Trabada($e) {   # los cuadros avisan en cuadros.txt cuando ya estan listos y luego cada minuto. Si la version es nueva y no llega a estar lista, se regresa a la anterior; si ya habia servido, solo se vuelven a prender
  $f = Join-Path $Prog 'cuadros.txt'; $u = $(if ([IO.File]::Exists($f)) { [IO.File]::GetLastWriteTime($f) } else { [datetime]::MinValue }); $v = [string]$script:V.version; $lista = $u -gt $e.p.StartTime
  if ($lista -and $script:BuenaV -ne $v) { $script:BuenaV = $v; [IO.File]::WriteAllText($BuenaF, $v) }
  $tope = $(if ($lista) { $SaluS * 4 } else { $SaluS }); $s = ((Get-Date) - $(if ($lista) { $u } else { $e.p.StartTime })).TotalSeconds
  if ($s -lt $tope) { $e.mu = 0; return $false }; $e.mu = 1 + [int]$e.mu; if ($e.mu -lt [math]::Min(50, $SaluS / 5)) { return $false }   # contado en vueltas de este programa: si la compu estaba dormida no cuenta
  $e.mu = 0; $ya = $(if ([IO.File]::Exists($BuenaF)) { ([IO.File]::ReadAllText($BuenaF)).Trim() } else { '' }); Log "modulo ventanas: no contesta, se apaga$(if ($ya -ne $v) { ' (nunca quedo lista)' })"
  Stop-Process -Id $e.p.Id -Force; [void]$e.p.WaitForExit(5000); $e.p = $null; $e.ult = [datetime]::MinValue; if ($ya -ne $v) { [void](Revierte 'los cuadros no quedaron listos') }; return $true
}
$script:BuenaV = ''
function Adopta($m) {   # si el agente se apago y los cuadros siguieron prendidos, son los mismos: se cuidan esos y no se prende otro. Antes prendia otro, que se cerraba solo por estar repetido, y a las tres veces creia que la version no servia
  $f = '"' + (Join-Path $Prog $m.archivo) + '"'; foreach ($x in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.ProcessId -ne $PID -and ([string]$_.CommandLine).Contains($f) })) { $p = Get-Process -Id $x.ProcessId; if ($p) { [void]$p.Handle; return $p } }; return $null
}
function Modulos {
  if (-not $script:V) { return }
  foreach ($m in @($script:V.modulos)) {
    if (-not $m.id) { continue }
    $aqui = (@($m.sucs) -contains '*') -or (@($m.sucs) -contains [string]$cfg.suc) -or ($cfg.prueba -and @($m.sucs) -contains 'prueba')
    if ($Vend -and @('ventanas', 'financieras', 'asistente', 'cuenta') -notcontains $m.id) { continue }
    $e = $script:Mods[$m.id]; if (-not $e) { $e = @{ p = $null; ult = [datetime]::MinValue; caidas = @() }; $script:Mods[$m.id] = $e }
    if (-not $aqui) { if ($e.p -and -not $e.p.HasExited) { Stop-Process -Id $e.p.Id -Force; $e.p = $null }; continue }
    if ($m.id -eq 'asistente' -and (Test-Path (Join-Path $Prog 'asistente-apagado.txt'))) { if ($e.p -and -not $e.p.HasExited) { Stop-Process -Id $e.p.Id -Force }; $e.p = $null; continue }   # lo apagaron en esta compu
    if ($m.tipo -eq 'pedido') {   # solo prende cuando se ocupa y se apaga solo: en compus de poca memoria no debe estar de mas
      if ($e.p -and $e.p.HasExited) { if ($e.p.ExitCode) { Log "modulo $($m.id): se cerro (codigo $($e.p.ExitCode))"; $e.ult = (Get-Date).AddMinutes(3) }; $e.p = $null }
      if ($e.p -or (Get-Date) -lt $e.ult) { continue }
      $va = $false; foreach ($f in @($m.si)) { if ($f -and (Test-Path (Join-Path $Prog $f))) { $va = $true } }
      if (-not $va -and $m.titulo) { $va = [NmT]::Frente() -match $m.titulo }
      if ($va) { $e.ult = (Get-Date).AddSeconds(15); $e.p = Lanza $m; if ($m.id -ne 'cuenta' -and ($e.p -or $script:CoN -eq 1)) { Log "modulo $($m.id): se ocupa, prende" } }
      continue
    }
    if ($m.tipo -eq 'cada') {
      if (((Get-Date) - $e.ult).TotalMinutes -ge [double]$m.minutos -and (-not $e.p -or $e.p.HasExited)) { $e.ult = Get-Date; $e.p = Lanza $m }
      continue
    }
    if (-not $e.p -and -not $e.ad) { $e.ad = 1; $e.p = Adopta $m; if ($e.p) { Log "modulo $($m.id): ya estaba prendido" } }
    if ($e.p -and -not $e.p.HasExited) { if ($m.id -eq 'ventanas' -and $script:V.salud -and (Trabada $e)) { return }; continue }
    if ($e.p) {
      $e.caidas = @($e.caidas | Where-Object { ((Get-Date) - $_).TotalMinutes -lt 5 }) + (Get-Date)
      Log ("modulo $($m.id): se cerro (codigo $($e.p.ExitCode))"); $e.p = $null
      if ($e.caidas.Count -ge 3) { $e.caidas = @(); if (Revierte "el modulo $($m.id) se cerro 3 veces") { return }; $e.ult = (Get-Date).AddMinutes(5) }
    }
    if ($m.id -ne 'ventanas' -and -not ($m.id -eq 'papeles' -and ((Get-Date) - $script:LanzaAt).TotalSeconds -ge 4 -and $script:Mods['ventanas'].p -and ((Get-Date) - $script:Mods['ventanas'].p.StartTime).TotalSeconds -gt 6) -and -not (VentanasLista)) { continue }   # (Fer 26-dic, VALL-301) los papeles si prenden a media venta: esperar los 2 min los dejo sin armar aqui y salieron a los 135 s. Lo demas:   # primero los cuadros de venta; lo demas prende despues, para no trabarlos
    if ((Get-Date) -ge $e.ult) { $e.p = Lanza $m; if ($m.id -ne 'ventanas') { $script:LanzaAt = Get-Date }; if ($e.p) { Log "modulo $($m.id): prendido" } }
  }
}
function ParaModulos { foreach ($k in @($script:Mods.Keys)) { $e = $script:Mods[$k]; if ($e.p -and -not $e.p.HasExited) { Stop-Process -Id $e.p.Id -Force; [void]$e.p.WaitForExit(5000) }; $e.p = $null; $e.ult = [datetime]::MinValue } }

# ---------- actualizacion a distancia ----------
$script:actUlt = [datetime]::MinValue
$Ant = Join-Path $D 'programa-anterior'; $Nue = Join-Path $D 'programa-nuevo'; $MalaF = Join-Path $D 'version-mala.txt'
function Sha($b) { $h = [Security.Cryptography.SHA256]::Create(); return ([BitConverter]::ToString($h.ComputeHash($b)) -replace '-', '').ToLower() }
function Pon($de, $a) {   # copia sin tocar lo que es de esta compu (ventas en curso, registros)
  Get-ChildItem $de -Recurse -File | ForEach-Object { $r = $_.FullName.Substring($de.Length + 1); $x = Join-Path $a $r; New-Item -ItemType Directory -Force -Path (Split-Path $x) | Out-Null; Copy-Item $_.FullName $x -Force }
}
function Actualiza {
  try {
    $wc = New-Object Net.WebClient; $cr = 'programa/'; $b = $null   # Oficinas tiene su propia carpeta cuando hay algo solo para ellas; asi no se mueve a las agencias a media venta
    if (Test-Path $OfF) { try { $b = $wc.DownloadData($Pag + 'programa-oficina/version.json?t=' + (Get-Date).Ticks); $cr = 'programa-oficina/' } catch { $b = $null } }
    if (-not $b) { $cr = 'programa/'; $b = $wc.DownloadData($Pag + 'programa/version.json?t=' + (Get-Date).Ticks) }
    $n = $Utf8.GetString($b).TrimStart([char]0xFEFF) | ConvertFrom-Json
    if (-not $n.version -or -not $n.archivos) { return }
    if ($script:V -and [string]$n.version -eq [string]$script:V.version) { return }
    if ((Test-Path $MalaF) -and ([IO.File]::ReadAllText($MalaF)).Trim() -eq [string]$n.version) { return }
    if (-not (ConFirma $b ($Pag + $cr + 'version.firma') "la version $($n.version)")) { return }
    if ($FirmaPide -and $script:V -and ([string]$n.version -as [version]) -and ([string]$n.version -as [version]) -lt ([string]$script:V.version -as [version])) { if ($script:FirmaDicho -ne "v$($n.version)") { $script:FirmaDicho = "v$($n.version)"; Log "la version $($n.version) es mas vieja que la de aqui: no se instala" }; return }   # firmada pero vieja: tampoco
    if (Test-Path $Nue) { Remove-Item $Nue -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $Nue | Out-Null
    foreach ($a in $n.archivos.PSObject.Properties) {
      if ($a.Name -match '\.\.|:|^[\\/]') { throw "nombre raro: $($a.Name)" }; if (NoVa $a.Name) { continue }
      $x = $wc.DownloadData($Pag + $cr + $a.Name + '?v=' + $n.version + '&t=' + (Get-Date).Ticks)
      if ((Sha $x) -ne [string]$a.Value) { throw "$($a.Name) llego incompleto" }   # se intenta otra vez en 5 min
      $f = Join-Path $Nue ($a.Name -replace '/', '\'); New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null; [IO.File]::WriteAllBytes($f, $x)
      if ($f -like '*.ps1') { $er = $null; [void][Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$er); if ($er.Count) { throw "$($a.Name) tiene un error: $($er[0].Message)" } }
    }
    [IO.File]::WriteAllBytes((Join-Path $Nue 'version.json'), $b); if ($script:FirmaUlt) { [IO.File]::WriteAllText((Join-Path $Nue 'version.firma'), $script:FirmaUlt) }
  } catch { Log ('actualizar: ' + $_.Exception.Message); if (Test-Path $Nue) { Remove-Item $Nue -Recurse -Force } }
}
function Aplica {
  if (-not (Test-Path (Join-Path $Nue 'version.json'))) { return }
  if (-not $cfg.prueba) { foreach ($q in 'sicar-trabajo\cobro-moto.txt', 'sicar-trabajo\motos-locales.json') { $qf = Join-Path $D $q; if ((Test-Path $qf) -and ((Get-Date) - (Get-Item $qf).LastWriteTime).TotalMinutes -lt 10) { return } } }   # (Fer 26-dic, VALL-301) acaban de cobrar o facturar una moto: primero la venta, luego la version nueva
  $oc = Join-Path $Prog 'ocupado.txt'
  if ((Test-Path $oc) -and ((Get-Date) - (Get-Item $oc).LastWriteTime).TotalMinutes -lt 2) { return }   # hay una venta en curso: se espera
  ParaModulos
  if (Test-Path $Ant) { Remove-Item $Ant -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $Ant | Out-Null
  if ($script:V) { foreach ($a in $script:V.archivos.PSObject.Properties) { $f = Join-Path $Prog ($a.Name -replace '/', '\'); if (Test-Path $f) { $x = Join-Path $Ant ($a.Name -replace '/', '\'); New-Item -ItemType Directory -Force -Path (Split-Path $x) | Out-Null; Copy-Item $f $x -Force } }; Copy-Item (Join-Path $Prog 'version.json') $Ant -Force }
  $antes = [string]$script:V.version; Pon $Nue $Prog; Remove-Item $Nue -Recurse -Force; $script:V = Ver
  Log "actualizado: $antes -> $($script:V.version)"
  CambiaAgente
}
$script:AccV = ''
function Accesos {   # los iconos de la barra tambien se corrigen a distancia (una vez por version)
  $n = [string]$script:V.version; if (-not $n -or $script:AccV -eq $n) { return }; $script:AccV = $n; $y = Join-Path $D 'accesos.txt'
  if ((Test-Path $y) -and ([IO.File]::ReadAllText($y)).Trim() -eq $n) { return }
  $pn = Join-Path ([Environment]::GetFolderPath('Programs')) 'Novamotos'; if (-not @('Maxikash', 'Galgo', 'Atrato', 'Azteca' | Where-Object { Test-Path (Join-Path $pn "$_.lnk") }).Count -or -not (Test-Path (Join-Path $Prog 'equipo.ps1'))) { return }
  Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $Prog 'equipo.ps1') + '"'), '-Accesos') -WindowStyle Hidden; [IO.File]::WriteAllText($y, $n)
}
# (Fer 24-dic) cada compu, tambien las de vendedores, le confirma al CRM que version trae: cada vez que se actualiza; el dia de la instalacion, cada 5 min
$script:AqAt = [datetime]::MinValue; $AqF = Join-Path $D 'version-avisada.txt'
function UsoLee {   # lo que usaron en los ultimos 3 dias: «2026-12-24:fin=3@17:05,pen=1@16:20;...» (totales del dia: si llega dos veces no se cuenta doble)
  $o = @(); for ($d = 2; $d -ge 0; $d--) {
    $h = (Get-Date).AddDays(-$d).ToString('yyyy-MM-dd'); $f = Join-Path $Prog "uso-$h.txt"; if (-not (Test-Path $f)) { continue }; $c = @{}; $u = @{}
    foreach ($x in [IO.File]::ReadAllLines($f)) { if ($x -match '^(\d\d:\d\d)\|([a-z]{3})$') { $c[$matches[2]] = 1 + [int]$c[$matches[2]]; $u[$matches[2]] = $matches[1] } }
    if ($c.Count) { $o += $h + ':' + (@($c.Keys | Sort-Object | ForEach-Object { "$_=$($c[$_])@$($u[$_])" }) -join ',') }
  }
  Get-ChildItem $Prog -Filter '*-20*.txt' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(uso|detalle)-20' -and $_.LastWriteTime -lt (Get-Date).AddDays(-8) } | Remove-Item -Force -ErrorAction SilentlyContinue
  return ($o -join ';')
}
$UsF = Join-Path $D 'uso-enviado.txt'
# (Fer 24-dic) medir que programas se usan: se prende y se apaga desde su CRM (el servidor lo dice cada 15 min); aqui solo se mandan los totales del dia
$script:AcAt = [datetime]::MinValue; $script:AmAt = (Get-Date).AddMinutes($(if ($env:GITHUB_ACTIONS) { 0 } else { 4 })); $ActF = Join-Path $Prog 'actividad-on.txt'; $ActE = Join-Path $D 'act-enviado.txt'
function ActSwitch($v) { if ($null -eq $v) { return }; if ([int]$v) { if (-not (Test-Path $ActF)) { [IO.File]::WriteAllText($ActF, (Get-Date).ToString('s')); Log 'actividad: a medir' } } elseif (Test-Path $ActF) { Remove-Item $ActF -Force; Log 'actividad: apagada' } }
function ActManda {
  if ((Get-Date) -lt $script:AmAt) { return }; $tk = [string]$(if ($Vend) { $cfg.tokp } else { $cfg.tok }); if ($cfg.prueba) { $tk = $(if (Test-Path $OfF) { ([IO.File]::ReadAllText($OfF)).Trim() } else { '' }) }; if (-not $tk) { return }; $script:AmAt = (Get-Date).AddMinutes(1)   # las de oficina mandan con su propia llave
  $L = @(Get-ChildItem $Prog -Filter 'act-20*.json' -ErrorAction SilentlyContinue); if (-not $L.Count) { return }; $script:AmAt = (Get-Date).AddMinutes(20); $ya = @{}; if (Test-Path $ActE) { foreach ($x in [IO.File]::ReadAllLines($ActE)) { $q = $x -split '\|', 2; $ya[$q[0]] = $q[1] } }; $c = $false
  foreach ($f in ($L | Sort-Object Name)) {
    if ($f.LastWriteTime -lt (Get-Date).AddDays(-16)) { Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue; [void]$ya.Remove($f.Name); $c = $true; continue }; if ($f.LastWriteTime -lt (Get-Date).AddDays(-6)) { continue }
    $t = [IO.File]::ReadAllText($f.FullName, $Utf8); $h = Sha ($Utf8.GetBytes($t)); if ($ya[$f.Name] -eq $h) { continue }
    try { $r = Api @{ op = 'pnd_act'; impr = $tk; pc = $env:COMPUTERNAME; dia = $f.BaseName.Substring(4); j = $t }; if ($r.ok) { $ya[$f.Name] = $h; $c = $true } else { Log "actividad: $($r.err)" } } catch { Log "actividad: $($_.Exception.Message)"; break }
  }
  if ($c) { [IO.File]::WriteAllLines($ActE, [string[]]@($ya.Keys | Sort-Object | ForEach-Object { "$_|$($ya[$_])" })) }
}
function Aviso {
  $n = [string]$script:V.version; $tk = [string]$(if ($Vend) { $cfg.tokp } else { $cfg.tok }); if ($cfg.prueba -or -not $n -or -not $tk -or (Get-Date) -lt $script:AqAt) { return }
  $hoy = (Get-Date).ToString('yyyy-MM-dd') -eq '2026-12-24'; $ya = ''; if (Test-Path $AqF) { $ya = ([IO.File]::ReadAllText($AqF)).Trim() }
  $apa = [int](Test-Path (Join-Path $Prog 'asistente-apagado.txt')); $us = ''; try { $us = UsoLee } catch { Log "uso: $($_.Exception.Message)" }; $sg = "$n|$apa|$us"; $sa = ''; if (Test-Path $UsF) { $sa = [IO.File]::ReadAllText($UsF) }
  if ($ya -eq $n -and -not $hoy -and $sa -eq $sg -and (Get-Date) -lt $script:AcAt) { $script:AqAt = (Get-Date).AddMinutes(5); return }
  $script:AqAt = (Get-Date).AddMinutes(5)   # si no lo recibio el CRM, se intenta otra vez
  try { $r = Api @{ op = 'pnd_aqui'; impr = $tk; pc = $env:COMPUTERNAME; v = $n; uso = $us; apa = $apa; bu = (Burbu); wa = [int](Test-Path (Join-Path $env:LOCALAPPDATA 'Packages\5319275A.WhatsAppDesktop_cv1g1gvanyjgm')) }; if ($r.ok) { [IO.File]::WriteAllText($AqF, $n); [IO.File]::WriteAllText($UsF, $sg); $script:AcAt = (Get-Date).AddMinutes(15); ActSwitch $r.act; if ($ya -ne $n) { Log "el CRM ya sabe que esta compu trae la $n" } } else { Log "aviso de version: $($r.err)" } } catch { Log "aviso de version: $($_.Exception.Message)" }
}
# (Fer 31-dic) corregir a distancia de quien fue una venta, por el mismo camino de los cuadros: datos.json «corrige»: {agencia: ["FOLIO|Vendedor|Origen"]}. Una sola vez cada renglon; el CRM rehace solo el RepVentas
$CoF = Join-Path $D 'corrige-ya.txt'; $script:CoAt = [datetime]::MinValue
function Corrige {
  if ($Vend -or $cfg.prueba -or -not $cfg.tok -or (Get-Date) -lt $script:CoAt) { return }; $script:CoAt = (Get-Date).AddMinutes(3)
  $l = @(); try { $l = @(([IO.File]::ReadAllText((Join-Path $Prog 'datos.json'), $Utf8) | ConvertFrom-Json).corrige.([string]$cfg.suc) | Where-Object { $_ }) } catch {}; if (-not $l.Count) { return }
  $ya = @(); if (Test-Path $CoF) { $ya = @([IO.File]::ReadAllLines($CoF, $Utf8)) }
  foreach ($x in $l) { if ($ya -contains $x) { continue }; $q = ([string]$x).Split('|'); if ($q.Count -ne 3) { continue }
    try { $r = Api @{ op = 'vta_quien'; impr = [string]$cfg.tok; folio = $q[0]; vendedor = $q[1]; origen = $q[2] }; if ($r.ok) { [IO.File]::AppendAllText($CoF, "$x`r`n", $Utf8) }; Log "corrige: $($q[0]): $(if ($r.ok) { 'el CRM ya lo tiene' } else { $r.err })" } catch { Log "corrige: $($_.Exception.Message)" } }
}
# ---------- oficinas y chat (Fer 26-dic: «agregas aqui oficinas»): las compus donde se eligio 0. Piden conectarse solas, Fer pica de quien es en Impresoras, y reciben mensajes de Ana ----------
$OfF = Join-Path $D 'oficina.txt'; $OfP = Join-Path $D 'oficina-pide.txt'; $OfM = Join-Path $Prog 'chat.json'; $script:OfCh = [datetime]::MinValue; $script:OfAt = (Get-Date).AddSeconds(15); $script:OfV = [datetime]::MinValue; $script:OfE = ''; $script:OfPe = 0
$CtF = Join-Path $Prog 'cuenta.json'; $CtP = Join-Path $Prog 'cuenta-pide.txt'; $script:CtAt = (Get-Date).AddSeconds($(if ($env:NM_SALUD) { 5 } else { 60 })); $script:CtPe = [datetime]::MinValue
function Cuenta {   # @(cuenta del CRM que se vio en esta compu, hace cuantos segundos). Lo de otro dia ya no vale
  try { if ([IO.File]::Exists($CtF)) { $s = ((Get-Date) - [IO.File]::GetLastWriteTime($CtF)).TotalSeconds; if ($s -lt 43200) { return @([string]([IO.File]::ReadAllText($CtF, $Utf8) | ConvertFrom-Json).c, $s) } } } catch {}; return @('', 1e9)
}
function CuentaPide($cada) { if (((Get-Date) - $script:CtPe).TotalSeconds -lt $cada) { return }; $script:CtPe = Get-Date; try { [IO.File]::WriteAllText($CtP, '') } catch {} }   # la mira cuenta.ps1, aparte
function Burbu { $f = Join-Path $Prog 'chat-lugar.txt'; if (-not (Test-Path $f)) { return 'sin burbuja' }; return ([IO.File]::ReadAllText($f) + ' hace ' + [int]((Get-Date) - (Get-Item $f).LastWriteTime).TotalSeconds) }   # donde quedo el circulo de Ana y hace cuantos segundos se vio
function Oficina {
  $ka = [string]$(if ($Vend) { $cfg.tokp } else { $cfg.tok }); $ag = -not $cfg.prueba -and $ka; if ($env:GITHUB_ACTIONS -and -not $cfg.url) { return }   # las dos compus de la agencia entran al mismo chat, cada una con su llave (Fer 26-dic: «en las dos compus»)
  if ($ag) { $h = (Get-Date).Hour; if ((($h -lt 8 -or $h -ge 21) -and -not $env:GITHUB_ACTIONS) -or (Test-Path $YaH) -or $script:PapE.Count) { return }; $oc = Join-Path $Prog 'ocupado.txt'; if ((Test-Path $oc) -and ((Get-Date) - (Get-Item $oc).LastWriteTime).TotalMinutes -lt 2) { return } }   # la venta y sus hojas van primero
  elseif (-not $cfg.prueba) { return }
  $tk = $(if ($ag) { $ka } else { '' }); if (-not $ag -and (Test-Path $OfF)) { $tk = ([IO.File]::ReadAllText($OfF)).Trim() }
  try {
    if ($tk) { foreach ($f in @(Get-ChildItem $Prog -Filter 'mensaje-va-*.json' -ErrorAction SilentlyContinue | Sort-Object Name)) {   # lo que vieron o contestaron: sale enseguida, y si no hay internet se intenta otra vez
      $j = [IO.File]::ReadAllText($f.FullName, $Utf8) | ConvertFrom-Json; $r = Api @{ op = [string]$j.op; impr = $tk; id = [string]$j.id; x = [string]$j.x; pc = $env:COMPUTERNAME; cta = $(if ($null -ne $j.PSObject.Properties['c']) { [string]$j.c } else { [string](Cuenta)[0] }) }; if ($r.ok -or @('datos', 'op', 'tel', 'perm') -contains $r.err) { Remove-Item $f.FullName -Force; if ($j.op -eq 'pnd_ofi_dice') { $script:OfAt = (Get-Date).AddSeconds(3); $script:OfCh = Get-Date } } else { break } } }
    if ((Get-Date) -lt $script:OfAt) { return }; $script:OfAt = (Get-Date).AddSeconds($(if (-not $tk) { 60 } elseif (((Get-Date) - $script:OfCh).TotalMinutes -lt 10) { 12 } elseif ($ag) { 60 } else { 30 }))   # platicando: cada 12 s
    if (-not $tk) {
      $id = ''; if (Test-Path $OfP) { $id = ([IO.File]::ReadAllText($OfP)).Trim() }
      if ($id) { $r = Api @{ op = 'pnd_aprobado'; id = $id }; if ($r.tok) { [IO.File]::WriteAllText($OfF, [string]$r.tok); Remove-Item $OfP -Force -ErrorAction SilentlyContinue; $script:OfAt = Get-Date; Log 'oficina: ya la aprobaron'; return }; if (-not $r.err) { return } }
      $r = Api @{ op = 'pnd_pide'; suc = 'oficinas'; pc = $env:COMPUTERNAME; us = $env:USERNAME }; if ($r.ok) { [IO.File]::WriteAllText($OfP, [string]$r.id); Log 'oficina: pide conectarse' } else { $script:OfAt = (Get-Date).AddMinutes(30) }; return
    }
    if (-not $ag -and (Get-Date) -ge $script:OfV) { $r = Api @{ op = 'pnd_aqui'; impr = $tk; pc = $env:COMPUTERNAME; v = [string]$script:V.version; uso = (UsoLee); bu = (Burbu) }; if ($r.err -eq 'auth') { Remove-Item $OfF -Force; Log 'oficina: la llave ya no sirve, la pide otra vez'; return }; if ($r.ok) { $script:OfV = (Get-Date).AddMinutes(10); ActSwitch $r.act } }
    if ($ag -and (Get-Date) -ge $script:CtAt) { $re = [IO.File]::Exists($OfM) -and ((Get-Date) - [IO.File]::GetLastWriteTime($OfM)).TotalHours -lt 24; $script:CtAt = (Get-Date).AddMinutes($(if ($script:OfPe) { 3 } elseif ($re) { 10 } else { 60 })); CuentaPide 0 }
    $ct = Cuenta; $pv = @{ op = 'pnd_ofi_ve'; impr = $tk; chat = 1; pc = $env:COMPUTERNAME; cta = [string]$ct[0] }; $vp = Join-Path $Prog 'vigila-pedida.json'; $vo = Join-Path $Prog 'vigila-ocupado.txt'
    if (-not $ag -and -not (Test-Path $vp) -and -not ((Test-Path $vo) -and ((Get-Date) - (Get-Item $vo).LastWriteTime).TotalMinutes -lt 12) -and ((Test-Path 'Registry::HKEY_CLASSES_ROOT\claude') -or [bool](Get-AppxPackage -Name '*Claude*'))) { $pv.vig = 1 }   # esta compu sabe abrir Claude para vigilar
    $r = Api $pv; if ($pv.vig -and $r.vgl) { Log "vigila $($r.vgl.id): $($r.vgl.q)"; [IO.File]::WriteAllText($vp, ($r.vgl | ConvertTo-Json -Compress), $Utf8) }
    if ($ag -and $r.pn) { CuentaPide 180 }   # hay algo para una persona de esta agencia: a ver si es quien esta aqui
    if ($ag -and -not $r.ok) { $script:OfAt = (Get-Date).AddMinutes(10) }
    if ($r.ok) { $c = $(if ($r.PSObject.Properties['c']) { @($r.c) } elseif ($r.m) { @(@{ id = [string]$r.m.id; x = [string]$r.m.x; t = 0 }) } else { @() })
      $ya = ''; if (Test-Path $OfM) { $ya = [IO.File]::ReadAllText($OfM, $Utf8) }; $script:OfPe = @($c | Where-Object { $_.pe }).Count
      if ($script:OfPe -and $ct[1] -gt 120) { $n0 = @($c).Count; $c = @($c | Where-Object { -not $_.pe -or $ya.Contains('"' + $_.id + '"') }); if ($c.Count -lt $n0) { CuentaPide 20; $script:OfAt = (Get-Date).AddSeconds(6) } }   # lo de una persona no se ensena hasta confirmar que es quien tiene abierto el CRM ahorita
      $o = [ordered]@{ c = @($c) }; if ($r.ti) { $o.ti = [string]$r.ti; $o.cta = [string]$r.cta }; $t = ConvertTo-Json -InputObject $o -Compress -Depth 4
      if ($t -ne $ya) { [IO.File]::WriteAllText($OfM, $t, $Utf8); if ($ya) { $script:OfCh = Get-Date }; Log 'oficina: cambio el chat' } }
  } catch { $m = $_.Exception.Message; if ($m -ne $script:OfE) { $script:OfE = $m; Log "oficina: $m" } }
}
# ---------- archivos del chat (Fer 26-dic): se suben y se bajan aparte, uno por uno. Si no hay internet se quedan guardados y se intenta otra vez; el numero lo pone la compu, asi nunca quedan dos ----------
$AdD = Join-Path $D 'adjuntos'; $script:AdP = $null; $AdRe = '\.(jpe?g|png|webp|pdf|xlsx|xls|docx|csv|txt)$'
$AdTrab = {
  param($a, $sh)
  function Pide($req, $b) {   # el archivo va por pedazos para que el internet lento no lo corte
    $h = '{"crm":1,"req":' + ($req | ConvertTo-Json -Compress); $h = $h.Substring(0, $h.Length - 1) + $(if ($b) { ',"b64":"' } else { '' }); $u = New-Object Text.UTF8Encoding $false; $h = $u.GetBytes($h); $f = $u.GetBytes($(if ($b) { '"}}' } else { '}}' })); [byte[]]$d = New-Object byte[] 0; if ($b) { $d = [Text.Encoding]::ASCII.GetBytes([Convert]::ToBase64String($b)) }   # sin $(): lo volvia una lista y cada pedazo tardaba un segundo
    $q = [Net.WebRequest]::Create($a.url); $q.ConnectionGroupName = 'adj'; $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 240000; $q.ContentLength = $h.Length + $d.Length + $f.Length
    $w = $q.GetRequestStream(); $w.Write($h, 0, $h.Length); for ($i = 0; $i -lt $d.Length; $i += 65536) { if ($sh.para) { $q.Abort(); throw 'primero la venta' }; $w.Write($d, $i, [math]::Min(65536, $d.Length - $i)) }; $w.Write($f, 0, $f.Length); $w.Close()
    $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']; if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.ConnectionGroupName = 'adj'; $q.Method = 'GET'; $q.Timeout = 240000; $p = $q.GetResponse() }
    $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $sb = New-Object Text.StringBuilder; $cb = New-Object char[] 65536; while (($k = $rd.Read($cb, 0, 65536)) -gt 0) { if ($sh.para) { $q.Abort(); throw 'primero la venta' }; [void]$sb.Append($cb, 0, $k) }; $t = $sb.ToString(); $rd.Close(); $p.Close(); Add-Type -AssemblyName System.Web.Extensions; $js = New-Object Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue; return $js.DeserializeObject($t)
  }
  function Achica($b, $n) {   # fotos grandes: 2600 puntos por lado (una hoja se sigue leyendo) y derechas. Si no queda mas ligera, se manda la original
    Add-Type -AssemblyName System.Drawing; $im = [Drawing.Image]::FromStream((New-Object IO.MemoryStream (, $b)), $false, $false)
    try { $m = [math]::Max($im.Width, $im.Height); if ($m -le 2600 -and $b.Length -le 2097152) { return @{ b = $b; n = $n } }; $e = [math]::Min(1.0, 2600 / $m); $w = [int]($im.Width * $e); $h = [int]($im.Height * $e)
      $g0 = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format24bppRgb); $g = [Drawing.Graphics]::FromImage($g0); $g.Clear([Drawing.Color]::White); $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'; $g.DrawImage($im, 0, 0, $w, $h); $g.Dispose()
      if (@($im.PropertyIdList) -contains 274) { $g0.RotateFlip([Drawing.RotateFlipType](@(0, 0, 4, 2, 6, 5, 1, 7, 3)[[math]::Min(8, [int]$im.GetPropertyItem(274).Value[0])])) }
      $o = New-Object IO.MemoryStream; $ep = New-Object Drawing.Imaging.EncoderParameters 1; $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]87); $g0.Save($o, ([Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }), $ep); $g0.Dispose(); $r = $o.ToArray()
      if ($r.Length -ge $b.Length) { return @{ b = $b; n = $n } }; return @{ b = $r; n = ($n -replace '\.\w+$', '.jpg') }
    } finally { $im.Dispose() }
  }
  try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    if ($a.baja) {
      $r = Pide ([ordered]@{ op = 'pnd_ofi_baja'; impr = $a.tk; id = $a.id; pc = $a.pc; cta = $a.cta; prog = $a.prog }); if (-not $r.ok) { return @{ err = [string]$r.err } }
      $n = ([string]$r.n) -replace '[\\/:*?"<>|\x00-\x1f\u200e\u200f\u202a-\u202e\u2066-\u2069]', ' '; if ($n -notmatch $a.re) { return @{ err = 'tipo' } }; $b = [Convert]::FromBase64String([string]$r.b64); if (-not $b.Length) { return @{ err = 'vacio' } }
      $nb = [IO.Path]::GetFileNameWithoutExtension($n); $x = [IO.Path]::GetExtension($n); $p = Join-Path $a.de $n; for ($i = 2; [IO.File]::Exists($p) -and $i -lt 99; $i++) { $p = Join-Path $a.de "$nb ($i)$x" }; [IO.File]::WriteAllBytes($p, $b); return @{ ok = 1; p = $p }
    }
    $b = [IO.File]::ReadAllBytes($a.f); $n = $a.n; if ($n -match '\.(jpe?g|png)$') { try { $z = Achica $b $n; $b = $z.b; $n = $z.n } catch {} }; if ($b.Length -gt 10485760) { return @{ err = 'grande' } }
    $r = Pide ([ordered]@{ op = 'pnd_ofi_sube'; impr = $a.tk; id = $a.id; n = $n; pc = $a.pc; cta = $a.cta; prog = $a.prog }) $b; if ($r.ok) { return @{ ok = 1 } }; return @{ err = [string]$r.err }
  } catch { return @{ err = 'red'; m = $_.Exception.GetBaseException().Message } }
}
function AdLim($m) { return ([string]$m -replace "[`"'][^`"']*\\[^`"']*[`"']", 'el archivo') }   # el registro sube al CRM: sin rutas ni nombres de archivos
function AdBorra($k) { foreach ($x in [IO.Directory]::GetFiles($AdD, "$k.*")) { if ($x -notlike '*.ok') { try { [IO.File]::Delete($x) } catch {} } } }
function AdMal($k, $x) { [IO.File]::WriteAllText((Join-Path $AdD "$k.mal"), $x); foreach ($z in [IO.Directory]::GetFiles($AdD, "$k.*")) { if ($z -notlike '*.mal') { try { [IO.File]::Delete($z) } catch {} } } }   # ya no se va a mandar: se borra la copia, pero el cuadro nunca dice «Listo»
function Adjuntos {
  if (-not [IO.Directory]::Exists($AdD)) { return }; $oc = Join-Path $Prog 'ocupado.txt'; $ve = [IO.File]::Exists($oc) -and ((Get-Date) - [IO.File]::GetLastWriteTime($oc)).TotalMinutes -lt 2
  try {
    if ($script:AdP) { $p = $script:AdP; $k = $p.k
      if (-not $p.h.IsCompleted) { if ($ve) { $p.sh.para = 1 }; return }   # llego una venta: el internet es para ella; el archivo se manda despues
      $script:AdP = $null; $r = $null; try { $r = $p.ps.EndInvoke($p.h) | Select-Object -Last 1 } catch {}; $p.ps.Dispose(); if (-not $r) { $r = @{ err = 'red' } }
      if ($r.ok) { if ($r.p) { [IO.File]::WriteAllText((Join-Path $AdD "$k.ok"), [string]$r.p, $Utf8) }; AdBorra $k; $script:OfAt = Get-Date; $script:OfCh = Get-Date; Log "chat: archivo $(if ($r.p) { 'en Descargas' } else { 'arriba' })" }
      elseif (-not $p.sh.para) { $no = @('tipo', 'grande', 'vacio', 'datos', 'falta') -contains $r.err; $script:AdN[$k] = 1 + $script:AdN[$k]; [IO.File]::WriteAllText((Join-Path $AdD "$k.mal"), $(if ($no) { "no $($r.err)" } else { "red $($script:AdN[$k])" })); Log "chat: un archivo no paso ($($r.err)$(if ($r.m) { ': ' + (AdLim $r.m) }))" } }
    if ($ve) { $script:AdOc = Get-Date }; if (((Get-Date) - $script:AdOc).TotalSeconds -lt 30 -or $script:PapE.Count) { return }   # al terminar la venta, primero salen sus hojas
    $fs = @([IO.Directory]::GetFiles($AdD, 'baja-m*.json')) + @([IO.Directory]::GetFiles($AdD, 's*.json') | Sort-Object); if (-not $fs.Count) { return }
    $tk = $(if (-not $cfg.prueba) { [string]$(if ($Vend) { $cfg.tokp } else { $cfg.tok }) } elseif ([IO.File]::Exists($OfF)) { ([IO.File]::ReadAllText($OfF)).Trim() } else { '' }); if (-not $tk) { return }
    foreach ($f in $fs) { $k = [IO.Path]::GetFileNameWithoutExtension($f); $m = Join-Path $AdD "$k.mal"
      if ([IO.File]::Exists($m)) { $x = [IO.File]::ReadAllText($m); $ho = ((Get-Date) - [IO.File]::GetLastWriteTime($m)).TotalSeconds; if ($x -like 'no*') { if ($ho -gt 172800) { if ($k -like 'baja-*') { AdBorra $k } else { AdMal $k $x } }; continue }; if ($ho -lt [math]::Min(300, 20 * [int]($x -replace '\D', ''))) { continue }; [IO.File]::Delete($m) }
      $j = $null; try { $j = [IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json } catch {}; $b = $k -like 'baja-*'; if (-not $j.id -or (-not $b -and -not [IO.File]::Exists((Join-Path $AdD ([string]$j.f))))) { AdMal $k 'no perdido'; continue }
      $a = @{ url = $U; tk = $tk; pc = $env:COMPUTERNAME; cta = $(if ($null -ne $j.PSObject.Properties['c']) { [string]$j.c } else { [string](Cuenta)[0] }); prog = [string]$script:V.version; id = [string]$j.id; n = [string]$j.n; baja = $b; re = $AdRe; f = $(if ($b) { '' } else { Join-Path $AdD ([string]$j.f) }); de = $(if ($b) { Descargas } else { '' }) }; $sh = [hashtable]::Synchronized(@{})
      $ps = [PowerShell]::Create(); [void]$ps.AddScript($AdTrab.ToString()).AddArgument($a).AddArgument($sh); $script:AdP = @{ ps = $ps; k = $k; sh = $sh; h = $ps.BeginInvoke() }; return }
  } catch { $m = AdLim $_.Exception.Message; if ($m -ne $script:AdE) { $script:AdE = $m; Log "chat: archivos: $m" } }
}
$script:AdN = @{}; $script:AdOc = [datetime]::MinValue; $script:AdE = ''
$script:ApAt = (Get-Date).AddMinutes(3)   # primero que terminen de prender los cuadros
function AutoPrueba {   # revision silenciosa pedida a distancia (campo «autoprueba» de version.json): una vez por clave
  $k = [string]$script:V.autoprueba; $f = Join-Path $D 'autoprueba.txt'; $s = Join-Path $Prog 'autoprueba.ps1'
  if (-not $k -or $Vend -or $cfg.prueba -or (Get-Date) -lt $script:ApAt -or -not (Test-Path $s)) { return }; $script:ApAt = (Get-Date).AddMinutes(1)
  if ((Test-Path $f) -and ([IO.File]::ReadAllText($f)).Trim() -eq $k) { return }; if (Test-Path (Join-Path $Prog 'ocupado.txt')) { return }   # nunca a media venta
  [IO.File]::WriteAllText($f, $k); Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $s + '"')) -WindowStyle Hidden
}
function Revierte($por) {
  if (-not (Test-Path (Join-Path $Ant 'version.json'))) { return $false }
  $mala = [string]$script:V.version; [IO.File]::WriteAllText($MalaF, $mala); ParaModulos; Pon $Ant $Prog; Remove-Item $Ant -Recurse -Force; $script:V = Ver
  Log "REGRESO a $($script:V.version): $por (la $mala no sirvio)"; CambiaAgente; return $true   # tambien el agente regresa al de esa version
}
function CambiaAgente {   # el agente tambien se actualiza; si el nuevo no da senales en 60 s, se queda el de antes
  $n = Join-Path $Prog 'agente.ps1'; $y = Join-Path $D 'agente.ps1'
  $otro = $script:Sn -and $SnHu -and (Test-Path $SnP) -and (Sha ([IO.File]::ReadAllBytes($SnP))) -ne $SnHu; if (-not (Test-Path $n) -or (-not $otro -and (Sha ([IO.File]::ReadAllBytes($n))) -eq (Sha ([IO.File]::ReadAllBytes($y))))) { return }
  Copy-Item $y "$y.antes" -Force; Copy-Item $n $y -Force; $vivo = Join-Path $D 'vivo.txt'; if (Test-Path $vivo) { Remove-Item $vivo -Force }
  $mx.ReleaseMutex(); if ($script:Oye) { try { $script:Oye.Stop() } catch {}; $script:Oye = $null }
  $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $y + '"'), '-Relevo') -WindowStyle Hidden -PassThru
  for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Seconds 1; if (Test-Path $vivo) { exit } }
  if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force }
  Copy-Item "$y.antes" $y -Force; try { [void]$mx.WaitOne(5000) } catch [Threading.AbandonedMutexException] { }
  Log 'el agente nuevo no arranco: se queda el de antes'; [void](Revierte 'el agente nuevo no arranco')
}

if ($FirmaPide -and -not $FirmaOk) { Log 'esta compu no sabe revisar la firma'; if ($Relevo) { exit 1 } }   # al estrenarse aqui se sale: se queda el agente de antes y la compu no se queda sin poder actualizarse
Log "arranca (programa $($script:V.version)$(if ($cfg.prueba) { ', prueba' }))"
# ---------- la «placa» de esta compu ----------
# http://127.0.0.1:47321/ solo abre desde esta misma compu y muestra su codigo: asi Claude sabe cual de los navegadores conectados es el de aqui (y lo guarda en /soy/<codigo>/<deviceId>)
if (-not ('NmT' -as [type])) { Add-Type -TypeDefinition 'using System;using System.Text;using System.Runtime.InteropServices;public static class NmT{[DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);[DllImport("psapi.dll")]static extern bool EmptyWorkingSet(IntPtr h);public static string Frente(){var s=new StringBuilder(400);GetWindowText(GetForegroundWindow(),s,400);return s.ToString();}public static void Suelta(){GC.Collect();EmptyWorkingSet(System.Diagnostics.Process.GetCurrentProcess().Handle);}}' }
$PUERTO = $(if ($cfg.puerto) { [int]$cfg.puerto } elseif ($cfg.prueba) { 47322 } else { 47321 })
$FId = Join-Path $D 'compu-id.json'
function Placa { $j = $null; if (Test-Path $FId) { try { $j = [IO.File]::ReadAllText($FId, $Utf8) | ConvertFrom-Json } catch {} }
  if (-not $j -or [string]$j.cod -notmatch '^[A-Z0-9]{6}$') { $b = New-Object byte[] 6; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); $l = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; $j = [pscustomobject]@{ cod = -join ($b | ForEach-Object { $l[$_ % 32] }); chrome = '' }; Escribe $j }; return $j }
function Escribe($j) { [IO.File]::WriteAllText($FId, (@{ cod = $j.cod; chrome = $j.chrome; puerto = $PUERTO } | ConvertTo-Json -Compress), $Utf8) }
function Responde($linea, $host_) {   # da @( codigo http, titulo, texto )
  $j = Placa; $n = $(if ($cfg.prueba) { 'prueba (Fer)' } else { [string]$cfg.suc })
  if ($host_ -notmatch "^(127\.0\.0\.1|localhost):$PUERTO$") { return @(403, 'No', 'No') }
  if ($linea -match '^GET / HTTP') { return @(200, "Compu $n - $($j.cod)", "Compu de Novamotos: $n. Nombre en Windows: $env:COMPUTERNAME. CODIGO $($j.cod). Chrome guardado: $(if ($j.chrome) { $j.chrome } else { 'ninguno' })") }
  if ($linea -match '^GET /soy/([A-Z0-9]{6})/([0-9a-f]{8}-[0-9a-f\-]{27}) HTTP' -and $matches[1] -eq $j.cod) {
    $c = $matches[2]; if ($j.chrome -ne $c) { $j.chrome = $c; Escribe $j; $script:Avisa = $true; Log 'navegador de esta compu guardado' }
    return @(200, 'Guardado', "Guardado: el Chrome de esta compu ($n) es $c")
  }
  return @(404, 'No', 'No')
}
$script:Oye = $null; $script:Avisa = $false; $script:AvAt = [datetime]::MinValue
if (-not $Vend) { try { $j = Placa; $script:Avisa = [bool]$j.chrome; $script:Oye = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), $PUERTO; $script:Oye.Start() } catch { $script:Oye = $null; Log "placa: $($_.Exception.Message)" } }
function Contesta {
  if (-not $script:Oye) { return }
  while ($script:Oye.Pending()) {
    $c = $script:Oye.AcceptTcpClient(); $c.ReceiveTimeout = 1500; $c.SendTimeout = 1500
    try {
      $st = $c.GetStream(); $rd = New-Object IO.StreamReader $st; $l1 = [string]$rd.ReadLine(); $ho = ''; for ($k = 0; $k -lt 60; $k++) { $l = $rd.ReadLine(); if (-not $l) { break }; if ($l -match '^Host:\s*(\S+)') { $ho = $matches[1] } }
      if ($l1) { $x = Responde $l1 $ho; $b = $Utf8.GetBytes("<!doctype html><meta charset=utf-8><title>$($x[1])</title><body style='font:22px sans-serif;padding:40px'>$($x[2])</body>"); $h = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $($x[0]) OK`r`nContent-Type: text/html; charset=utf-8`r`nContent-Length: $($b.Length)`r`nX-Frame-Options: DENY`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"); $st.Write($h, 0, $h.Length); $st.Write($b, 0, $b.Length); $st.Flush() }
    } catch {} finally { $c.Close() }
  }
}
function Aqui($id) { foreach ($m in @($script:V.modulos)) { if ($m.id -eq $id) { return (@($m.sucs) -contains '*') -or (@($m.sucs) -contains [string]$cfg.suc) } }; return $false }
# ---------- (Fer 24-dic) la factura y su XML quedan solos en Descargas al facturar, con el mismo nombre que da el boton de Tramitar venta ----------
# sicar-subir.ps1 arma el PDF real de SICAR en sicar-trabajo\pdf; aqui solo se copia, una vez por archivo (si lo borran o lo mueven, no regresa)
$FacDir = Join-Path $D 'sicar-trabajo\pdf'; $FacYaF = Join-Path $D 'descargas-ya.txt'; $script:FacAt = [datetime]::MinValue; $script:FacPend = $true
function Descargas {
  try { $k = [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'; if ($k) { $k = [Environment]::ExpandEnvironmentVariables($k); if (Test-Path $k) { return $k } } } catch {}
  $k = Join-Path $env:USERPROFILE 'Downloads'; if (Test-Path $k) { return $k }; return [Environment]::GetFolderPath('MyDocuments')
}
function FacturasADescargas {
  if (-not [IO.Directory]::Exists($FacDir)) { return }
  $t = [IO.Directory]::GetLastWriteTimeUtc($FacDir); if (-not $script:FacPend -and $t -eq $script:FacAt) { return }
  $script:FacAt = $t; $script:FacPend = $false; $n = Get-Date
  $ya = @{}; if (Test-Path $FacYaF) { foreach ($x in [IO.File]::ReadAllLines($FacYaF)) { $ya[$x] = 1 } }
  foreach ($f in (New-Object IO.DirectoryInfo $FacDir).GetFiles('* factura.*')) {
    if ($f.Extension -notmatch '^\.(pdf|xml)$' -or $ya[$f.Name] -or ($n - $f.LastWriteTime).TotalHours -gt 12) { continue }
    try {
      if (($n - $f.LastWriteTime).TotalSeconds -lt 2) { throw 'se esta escribiendo' }
      $h = [IO.File]::Open($f.FullName, 'Open', 'Read', 'None'); $h.Close(); $b = [IO.File]::ReadAllBytes($f.FullName)
      if ($b.Length -lt 200 -or ($f.Extension -eq '.pdf' -and [Text.Encoding]::ASCII.GetString($b, 0, 4) -ne '%PDF')) { throw 'incompleto' }
      $de = Descargas; $a = Join-Path $de $f.Name; for ($i = 2; (Test-Path $a) -and $i -lt 20; $i++) { $a = Join-Path $de ('{0} ({1}){2}' -f $f.BaseName, $i, $f.Extension) }
      [IO.File]::WriteAllBytes($a, $b); [IO.File]::AppendAllText($FacYaF, $f.Name + "`r`n"); Log "a Descargas: $($f.Name)"
    } catch { $script:FacPend = $true }
  }
}
$script:SueltaAt = (Get-Date).AddMinutes(1)
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class NmF{struct L{public uint s,t;}[DllImport("user32.dll")]static extern bool GetLastInputInfo(ref L l);public static double Quieto(){var l=new L{s=8};GetLastInputInfo(ref l);return unchecked((uint)Environment.TickCount-l.t)/1000.0;}}'
# ---------- cambio de llave a distancia (Fer 26-dic: «Okey»): la llave nueva nace en esta compu y nunca pasa por el chat, el repo ni una pagina. Solo cuando Fer abre el cambio para esta sucursal y esta compu ----------
$NuF = Join-Path $D 'cfg-nueva.json'; $CfF = Join-Path $D 'cfg.json'; $script:VieK = ''; $script:VieAt = [datetime]::MinValue
function EnVenta {
  foreach ($q in 'sicar-trabajo\cobro-moto.txt', 'sicar-trabajo\motos-locales.json') { $qf = Join-Path $D $q; if ((Test-Path $qf) -and ((Get-Date) - (Get-Item $qf).LastWriteTime).TotalMinutes -lt 10) { return $true } }
  $oc = Join-Path $Prog 'ocupado.txt'; return ((Test-Path $oc) -and ((Get-Date) - (Get-Item $oc).LastWriteTime).TotalMinutes -lt 2)
}
function RotaUsa {   # el CRM ya tiene la nueva: se guarda aqui y todo se vuelve a prender con ella
  $x = [IO.File]::ReadAllText($NuF, $Utf8) | ConvertFrom-Json; if ([string]$x.tok -notmatch '^[0-9a-f]{64}$') { return }
  $vk = [string]$script:cfg.tok; $ba = Join-Path $D 'cfg-antes.json'; [IO.File]::Replace($NuF, $CfF, $ba); [IO.File]::Delete($ba)
  $script:cfg = $x; ParaModulos; $script:VieK = $vk; $script:VieAt = (Get-Date).AddSeconds(45); Log 'llave cambiada: ya se usa la nueva'
}
function Rota($n) {
  if ($Vend -or [string]$n -notmatch '^[0-9a-f\-]{36}$' -or (EnVenta) -or (CompraOcupada) -or $script:PapE.Count) { return }   # a media venta no: el CRM lo vuelve a pedir
  $b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); $t = ([BitConverter]::ToString($b) -replace '-', '').ToLower()
  $x = [ordered]@{}; foreach ($p in $cfg.PSObject.Properties) { $x[$p.Name] = $p.Value }; $x.tok = $t; [IO.File]::WriteAllText($NuF, ($x | ConvertTo-Json -Compress -Depth 5), $Utf8)
  Log 'cambio de llave: pedido desde el CRM'; $r = Api @{ op = 'imp_rota'; n = [string]$n; nuevo = $t; pc = $env:COMPUTERNAME }   # si aqui se va el internet, la nueva queda en cfg-nueva.json y RotaVe la prueba
  if ($r.ok) { RotaUsa } elseif ($r.err) { [IO.File]::Delete($NuF); Log "cambio de llave: no se hizo ($($r.err))" }
}
function RotaVe($r) {
  if ($r.err -eq 'auth' -and (Test-Path $NuF)) { $x = [IO.File]::ReadAllText($NuF, $Utf8) | ConvertFrom-Json; $y = Api @{ op = 'imp_hecho'; impr = [string]$x.tok; j = 'x' }; if ($y.ok) { RotaUsa; return $true } }
  if ($r.ok -and (Test-Path $NuF)) { [IO.File]::Delete($NuF) }   # la de siempre sigue sirviendo: esa nueva no llego
  if ($script:VieK -and (Get-Date) -ge $script:VieAt) { $y = Api @{ op = 'imp_hecho'; impr = $script:VieK; j = 'x' }; $m = [string]$y.err -eq 'auth'; if ($m -or $y.ok) { Log "la llave vieja ya no entra: $(if ($m) { 'si' } else { 'NO, todavia entra' })"; [void](Api @{ op = 'imp_rota_di'; v = [int]$m }); if ($m) { $script:VieK = '' } else { $script:VieAt = (Get-Date).AddMinutes(2) } } }
  return $false
}
function HayAlguien { return ([NmF]::Quieto() -lt 300) -and ((Test-Path 'Registry::HKEY_CLASSES_ROOT\claude') -or [bool](Get-Process claude -ErrorAction SilentlyContinue)) }   # movieron el raton o el teclado en los ultimos 5 min, y la app de Claude esta instalada
function CompraOcupada { foreach ($f in 'compra-estado.json', 'factura-estado.json', 'factura-pedida.json') { $x = Join-Path $Prog $f; if (-not (Test-Path $x)) { continue }; if ($f -eq 'factura-pedida.json') { return $true }; try { $j = [IO.File]::ReadAllText($x) | ConvertFrom-Json; if (@('abriendo', 'mandando', 'enviado', 'guia') -contains $j.st -and ((Get-Date) - [datetime]$j.t).TotalMinutes -lt 95) { return $true } } catch {} }; return $false }   # un Claude a la vez usando esta compu
if ($Trabado) { Log 'el programa estaba trabado: se volvio a prender solo' }
$GuF = Join-Path $Prog 'guardia.ps1'; $script:Gu = $false; if (-not $Vend -and -not $cfg.prueba -and $cfg.tok -and (Test-Path $GuF)) { try { . $GuF; $script:Gu = $true } catch { Log "guardia: $($_.Exception.Message)" } }   # antes de escribir vivo.txt: ahi esta la ultima vez que estuvo prendida
$SnP = Join-Path $Prog 'sicar-nivel.ps1'; $script:Sn = $false; $SnHu = ''; try { $SnHu = Sha ([IO.File]::ReadAllBytes($SnP)) } catch {}   # si cambia al actualizarse, el agente se vuelve a prender para usar el nuevo (28-dic)
 if (-not $Vend -and -not (Test-Path $OfF) -and (Test-Path $SnP)) { try { . $SnP; $script:Sn = $true } catch { Log "sicar nivel: $($_.Exception.Message)" } }
$script:FlAt = [datetime]::MinValue
function FirmaAqui {   # alto.ps1 solo corre lo que trae firma: se guarda junto al programa
  if ($script:FlYa -or (Get-Date) -lt $script:FlAt) { return }; $script:FlAt = (Get-Date).AddMinutes(10); $b = [IO.File]::ReadAllBytes((Join-Path $Prog 'version.json')); $fl = Join-Path $Prog 'version.firma'
  if ((Test-Path $fl) -and (Firmada $b ([IO.File]::ReadAllText($fl)))) { $script:FlYa = 1; return }
  $f = (New-Object Net.WebClient).DownloadString($Pag + 'programa/version.firma?t=' + (Get-Date).Ticks); if (Firmada $b $f) { [IO.File]::WriteAllText($fl, $f); $script:FlYa = 1 }
}
$colaUlt = [datetime]::MinValue; $espera = 10; $YaH = Join-Path $Prog 'hojas-ya.txt'
while ($true) {
  if ($AgV -ge 0 -and ++$AgV -gt 15) { $AgV = -1; try { [IO.File]::WriteAllText($AgB, $AgH); [IO.File]::Delete($AgN) } catch {} }   # ya dio quince vueltas: este agente sirve
  [IO.File]::WriteAllText((Join-Path $D 'vivo.txt'), "$($script:V.version)|" + (Get-Date).ToString('s'))
  if ($script:Gu) { Guardia; ImpVe }
  $ya = Join-Path $D 'actualizar.txt'
  if ((Test-Path $ya) -or ((Get-Date) - $script:actUlt).TotalMinutes -ge 5) { if (Test-Path $ya) { Remove-Item $ya -Force }; $script:actUlt = Get-Date; Actualiza }
  Aplica
  Accesos
  Modulos
  Aviso
  ActManda
  AutoPrueba
  Oficina; Adjuntos; Corrige
  if ($script:Sn) { try { FirmaAqui } catch {}; try { SnVuelta } catch { if ($script:SnErr -ne $_.Exception.Message) { $script:SnErr = $_.Exception.Message; Log "sicar nivel: $($_.Exception.Message)" } } }
  if (-not $Vend) { FacturasADescargas }
  $h = (Get-Date).Hour
  if (-not $cfg.prueba -and $cfg.tok -and -not $Vend) {
    if (((Get-Date) - $script:sicAct).TotalHours -ge 3) { $script:sicAct = Get-Date; SicActualiza }
    if ($h -ge 10 -and $h -lt 20 -and ((Get-Date) - $script:sicUlt).TotalMinutes -ge 5) { SicCorre }
    if ($h -ge 7 -and $h -lt 22 -and (((Get-Date) - $colaUlt).TotalSeconds -ge $espera -or (Test-Path $YaH))) {
      if (Test-Path $YaH) { Remove-Item $YaH -Force -ErrorAction SilentlyContinue }   # acaban de confirmar una venta: las hojas ya estan listas en el CRM
      $colaUlt = Get-Date; $espera = 10
      try {
        $pc = @{ op = 'imp_cola'; rot = 1 }; if (Aqui 'compra') { $pc.cmp = 1 }; if (((Aqui 'compra') -or (Aqui 'facturas')) -and (HayAlguien) -and -not (CompraOcupada)) { $pc.fac = 2 }   # este programa ya sabe abrir Claude para las compras; un ticket solo se pide si hay a quien preguntarle
        $r = Api $pc; if ($script:Gu) { NetBien }
        if (RotaVe $r) { $espera = 0; continue }; if ($r.rota) { Rota $r.rota; continue }
        if ($r.cmp) { Log "compra $($r.cmp.id): pedida desde el CRM"; [IO.File]::WriteAllText((Join-Path $Prog 'compra-pedida.json'), ($r.cmp | ConvertTo-Json -Compress)) }
        if ($r.fac) { Log "factura $($r.fac.id): el robot no pudo, $(if ($r.fac.g) { 'la hace una persona con el cuadro' } else { 'la ve Claude aqui' })"; [IO.File]::WriteAllText((Join-Path $Prog 'factura-pedida.json'), ($r.fac | ConvertTo-Json -Compress -Depth 6)) }
        if ($r.sic -and ($r.corte -or ((Get-Date) - $script:sicUlt).TotalSeconds -ge 45)) { Log 'sicar: pedido desde el CRM'; if ($r.corte) { SicCorre -Corte } else { SicCorre } }
        if ($r.err -eq 'auth') { Log 'la llave ya no sirve: vuelve a correr el instalador'; $espera = 600 }
        if ($r.j) {
          $f = Join-Path $D ('trabajo_' + $r.j + '.pdf'); [IO.File]::WriteAllBytes($f, [Convert]::FromBase64String($r.b64)); $pk = $(if ($r.fol) { PapMira $r $f } else { '' })
          if ($pk) { $espera = 0; continue }   # esas hojas ya salieron (o estan saliendo) armadas aqui
          $im = ImpHojas; $p = Start-Process -FilePath (Join-Path $D 'SumatraPDF.exe') -ArgumentList @('-print-to', ('"' + $im + '"'), '-silent', ('"' + $f + '"')) -Wait -PassThru -WindowStyle Hidden
          $ok = ($p.ExitCode -eq 0); Log ('trabajo ' + $r.j + ' hoja ' + $r.n + ' -> ' + $p.ExitCode)
          if ($ok -and $script:Gu) { ImpSigue $r.j $im } else { Api @{ op = 'imp_hecho'; j = $r.j; ok = $ok; msg = $(if ($ok) { '' } else { 'la impresora no lo acepto (codigo ' + $p.ExitCode + ')' }) } | Out-Null }
          Remove-Item $f -Force; $espera = 0
        }
      } catch { Log ('error: ' + $_.Exception.Message); if ($script:Gu -and $_.Exception.GetBaseException() -is [Net.WebException]) { NetMal } }
    }
  }
  if ($script:Avisa -and -not $cfg.prueba -and $cfg.tok -and (Get-Date) -ge $script:AvAt) { $script:AvAt = (Get-Date).AddMinutes(30); try { $j = Placa; $r = Api @{ op = 'vta_pc'; chrome = $j.chrome; pc = $env:COMPUTERNAME; cod = $j.cod }; if ($r.ok) { $script:Avisa = $false; Log 'el CRM ya sabe cual navegador es el de aqui' } } catch {} }
  if ($script:PapE.Count) { PapVe }
  if ((Get-Date) -ge $script:SueltaAt) { $script:SueltaAt = (Get-Date).AddMinutes(10); try { [NmT]::Suelta() } catch {} }   # regresa a Windows la memoria que ya no usa
  for ($i = 0; $i -lt 6 -and -not (Test-Path $YaH); $i++) { Start-Sleep -Milliseconds 500; Contesta }
}
