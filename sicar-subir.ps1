# sicar-subir.ps1 - Novamotos
# Lee SICAR en SOLO LECTURA y sube el ventas.json al CRM (op sic_subir). Corre una vez y termina.
# - No usa la contrasena de SICAR: copia los archivos de las tablas y los lee con OTRA instancia del
#   mismo MySQL 5.6 que trae SICAR (datos aparte, puerto 33307, solo 127.0.0.1). No baja nada.
#   Nunca escribe en la carpeta de SICAR.
# - Rapido en corridas seguidas: el MySQL de prueba se queda prendido entre corridas, solo copia las tablas
#   que cambiaron, y si nada cambio desde la ultima subida termina sin subir.
# - Si la compu no tiene SICAR, sale en silencio (vuelve a buscar una vez al dia).
# - Si no encuentra el MySQL de SICAR, no reintenta hasta 6 horas despues.
# - Lee cfg.json de su carpeta: {tok, suc}. Opcionales: url, dias, sicar (carpeta db\sicar).
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Aqui   = Split-Path -Parent $MyInvocation.MyCommand.Path
$Inv    = [Globalization.CultureInfo]::InvariantCulture
$Utf8   = New-Object Text.UTF8Encoding $false
$Log    = Join-Path $Aqui 'sicar-subir.log'
$Trabajo = Join-Path $Aqui 'sicar-trabajo'
$Puerto = 33307
$TABLAS = 'venta detallev ticket cliente caja movimiento tipopago notacredito detallen facturacfdi facturacfdiven xmlcfdi articulo categoria'.Split(' ')
$T0 = Get-Date

function L($t) {
  $l = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $t
  try {
    if ((Test-Path $Log) -and (Get-Item $Log).Length -gt 1MB) { Move-Item $Log "$Log.1" -Force }
    [IO.File]::AppendAllText($Log, $l + "`r`n", $Utf8)
  } catch {}
  Write-Host $l
}
function Reciente($f, $horas) { (Test-Path $f) -and ((Get-Date) - (Get-Item $f).LastWriteTime).TotalHours -lt $horas }
function Marca($f, $t) { New-Item -ItemType Directory -Force -Path (Split-Path $f) | Out-Null; [IO.File]::WriteAllText($f, $t, $Utf8) }

New-Item -ItemType Directory -Force -Path $Trabajo | Out-Null
$SinSicar = Join-Path $Trabajo 'sin-sicar.txt'
$FalloMaria = Join-Path $Trabajo 'mysql-fallo.txt'
# salidas rapidas y silenciosas
if (Reciente $SinSicar 24) { exit 0 }
if (Reciente $FalloMaria 6) { exit 0 }

# ---- una sola corrida a la vez ----
$mtx = New-Object Threading.Mutex($false, 'Global\NovamotosSicarSubir')
if (-not $mtx.WaitOne(0)) { exit 0 }
try {
  $cfg = Get-Content -Raw -Encoding UTF8 (Join-Path $Aqui 'cfg.json') | ConvertFrom-Json
  if (-not $cfg.tok -and -not $cfg.prueba) { throw 'cfg.json sin tok' }
  $Url  = if ($cfg.url) { $cfg.url } else { 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec' }
  $Dias = if ($cfg.dias) { [int]$cfg.dias } else { 45 }

  # ---- 1) encontrar la base de SICAR ----
  $cache = Join-Path $Trabajo 'sicar-ruta.txt'
  $Src = $cfg.sicar
  if ((-not $Src) -and (Test-Path $cache)) { $Src = (Get-Content -Raw $cache).Trim() }
  if (-not $Src -or -not (Test-Path (Join-Path $Src 'venta.ibd'))) {
    $raices = @(${env:ProgramFiles(x86)}, $env:ProgramFiles, 'C:\') | Where-Object { $_ -and (Test-Path $_) }
    $hall = foreach ($r in $raices) {
      Get-ChildItem -Path $r -Directory -Filter '*SICAR*' -ErrorAction SilentlyContinue | ForEach-Object {
        Get-ChildItem -Path $_.FullName -Recurse -Depth 4 -Filter 'venta.ibd' -ErrorAction SilentlyContinue
      }
    }
    $v = $hall | Where-Object { Test-Path (Join-Path $_.DirectoryName 'venta.frm') } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $v) { Marca $SinSicar 'sin SICAR'; L 'Esta compu no tiene SICAR; vuelvo a buscar en 24 h.'; exit 0 }
    $Src = $v.DirectoryName
    Marca $cache $Src
    L "Base SICAR: $Src"
  }

  # ---- 2) firma de las tablas: si nada cambio desde la ultima subida, termino ----
  $firmas = [ordered]@{}
  foreach ($t in $TABLAS) {
    $f = Get-Item (Join-Path $Src "$t.ibd")
    $firmas[$t] = '{0}|{1}' -f $f.LastWriteTimeUtc.Ticks, $f.Length
  }
  $firmaTodo = ($firmas.Values -join ';') + ";$Dias;" + (Get-Date).ToString('yyyy-MM-dd')
  $UltSubida = Join-Path $Trabajo 'ultima-subida.txt'
  if (-not $cfg.prueba -and (Test-Path $UltSubida) -and ((Get-Content -Raw $UltSubida).Trim() -eq $firmaTodo)) { exit 0 }

  # ---- 3) el MySQL 5.6 que trae el propio SICAR (no se baja nada) ----
  $SicarDir = Split-Path (Split-Path $Src -Parent) -Parent
  $MyBase = Get-ChildItem -Path $SicarDir -Directory -Recurse -Depth 2 -Filter 'MySQL Server*' -ErrorAction SilentlyContinue |
            Where-Object { Test-Path (Join-Path $_.FullName 'bin\mysqld.exe') } | Select-Object -First 1
  if (-not $MyBase) { Marca $FalloMaria 'sin mysql'; throw "No encontre el MySQL de SICAR en $SicarDir; reintento en 6 h" }
  $MyBase = $MyBase.FullName
  $Bin = Join-Path $MyBase 'bin\mysqld.exe'
  $Cli = Join-Path $MyBase 'bin\mysql.exe'

  # el modo -B escapa \n \t \\ y \0; aqui se regresan a su valor
  function U([string]$x) {
    if ($x -eq 'NULL') { return $null }
    [regex]::Replace($x, '\\(.)', { param($m) switch ($m.Groups[1].Value) { 'n' { "`n" } 't' { "`t" } '0' { [string][char]0 } default { $m.Groups[1].Value } } })
  }
  function Q([string]$sql, [string]$db = '') {
    $p = New-Object Diagnostics.ProcessStartInfo
    $p.FileName = $Cli
    $a = "-uroot -h127.0.0.1 -P$Puerto -N -B --default-character-set=utf8"
    if ($db) { $a += " $db" }
    $p.Arguments = $a
    $p.UseShellExecute = $false; $p.CreateNoWindow = $true
    $p.RedirectStandardInput = $true; $p.RedirectStandardOutput = $true; $p.RedirectStandardError = $true
    $p.StandardOutputEncoding = [Text.Encoding]::UTF8; $p.StandardErrorEncoding = [Text.Encoding]::UTF8
    $pr = [Diagnostics.Process]::Start($p)
    $sw = New-Object IO.StreamWriter($pr.StandardInput.BaseStream, $Utf8)
    $sw.Write($sql); $sw.Close()
    $o = $pr.StandardOutput.ReadToEndAsync(); $e = $pr.StandardError.ReadToEnd(); $pr.WaitForExit()
    if ($pr.ExitCode -ne 0) { throw "SQL: $e" }
    $filas = New-Object Collections.Generic.List[object]
    foreach ($ln in ($o.Result -split "`r?`n")) {
      if ($ln -eq '') { continue }
      $cs = $ln.Split("`t"); $fila = New-Object object[] $cs.Length
      for ($j = 0; $j -lt $cs.Length; $j++) { $fila[$j] = U $cs[$j] }
      $filas.Add($fila)
    }
    return , $filas
  }

  # ---- 4) MySQL propio (copia de la plantilla vacia de SICAR, puerto 33307, solo esta compu); se queda prendido ----
  $Data = Join-Path $Trabajo 'data'
  $arriba = $false
  try { Q 'select 1' | Out-Null; $arriba = $true } catch {}
  if ($arriba) {
    # si el que contesta en el puerto es de OTRA carpeta (por ejemplo una prueba), se apaga y se usa el propio
    $dd = [string](Q 'select @@datadir')[0][0]
    if ($dd.TrimEnd('\','/') -ne $Data.TrimEnd('\','/')) {
      L "El MySQL del puerto $Puerto es de otra carpeta ($dd); lo apago"
      try { & (Join-Path $MyBase 'bin\mysqladmin.exe') '-uroot' '-h127.0.0.1' "-P$Puerto" 'shutdown' 2>$null | Out-Null } catch {}
      Start-Sleep -Seconds 5; $arriba = $false
    }
  }
  if (-not $arriba) {
    if (-not (Test-Path (Join-Path $Data 'mysql'))) {
      if (Test-Path $Data) { Remove-Item $Data -Recurse -Force }
      Copy-Item (Join-Path $MyBase 'data') $Data -Recurse   # plantilla limpia que trae SICAR (no su base real)
    }
    $srvArgs = @('--no-defaults', "--basedir=`"$MyBase`"", "--datadir=`"$Data`"", "--port=$Puerto", '--bind-address=127.0.0.1',
                 '--skip-grant-tables', '--innodb-file-per-table=1', '--character-set-server=latin1',
                 '--innodb-buffer-pool-size=96M', '--skip-log-bin', '--console')
    Start-Process -FilePath $Bin -ArgumentList $srvArgs -WindowStyle Hidden `
      -RedirectStandardError (Join-Path $Trabajo 'mysql-err.log') -RedirectStandardOutput (Join-Path $Trabajo 'mysql-out.log') | Out-Null
    for ($i = 0; $i -lt 60 -and -not $arriba; $i++) {
      Start-Sleep -Milliseconds 750
      try { Q 'select 1' | Out-Null; $arriba = $true } catch {}
    }
    if (-not $arriba) { throw 'El MySQL de prueba no arranco (ver sicar-trabajo\mysql-err.log)' }
  }

  # ---- 5) copiar e importar SOLO las tablas que cambiaron (lectura compartida; SICAR no se toca) ----
  Q 'create database if not exists s; create database if not exists frm;' | Out-Null
  $EstadoF = Join-Path $Trabajo 'estado-tablas.json'
  $estado = @{}
  if (Test-Path $EstadoF) { (Get-Content -Raw $EstadoF | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $estado[$_.Name] = $_.Value } }
  $hay = @{}
  foreach ($r in (Q "select table_name from information_schema.tables where table_schema='s'")) { $hay[[string]$r[0]] = 1 }
  $Copia = Join-Path $Trabajo 'copia'
  New-Item -ItemType Directory -Force -Path $Copia | Out-Null
  function Copiar($de, $a) {
    $in = [IO.File]::Open($de, 'Open', 'Read', 'ReadWrite')
    try { $out = [IO.File]::Create($a); try { $in.CopyTo($out) } finally { $out.Close() } } finally { $in.Close() }
  }
  $cambiadas = @($TABLAS | Where-Object { -not $hay.ContainsKey($_) -or $estado[$_] -ne $firmas[$_] })
  foreach ($t in $cambiadas) {
    if (-not $hay.ContainsKey($t)) {
      # primera vez: la estructura sale del .frm haciendolo pasar por tabla MEMORY
      Copiar (Join-Path $Src "$t.frm") (Join-Path $Copia "$t.frm")
      $b = [IO.File]::ReadAllBytes((Join-Path $Copia "$t.frm"))
      $b[3] = 6
      $k = [Text.Encoding]::ASCII.GetString($b).IndexOf('InnoDB')
      if ($k -gt 0) { [Text.Encoding]::ASCII.GetBytes('MEMORY').CopyTo($b, $k) }
      [IO.File]::WriteAllBytes((Join-Path $Data "frm\$t.frm"), $b)
      Q 'flush tables' | Out-Null
      $ddl = (Q "show create table frm.``$t``")[0][1]
      $ddl = $ddl -replace 'ENGINE=MEMORY', 'ENGINE=InnoDB ROW_FORMAT=COMPACT'
      Q $ddl 's' | Out-Null
    }
    Copiar (Join-Path $Src "$t.ibd") (Join-Path $Copia "$t.ibd")
    Q "alter table ``$t`` discard tablespace" 's' | Out-Null
    Copy-Item (Join-Path $Copia "$t.ibd") (Join-Path $Data "s\$t.ibd") -Force
    try { Q "alter table ``$t`` import tablespace" 's' | Out-Null; $estado[$t] = $firmas[$t] }
    catch { L "Aviso import ${t}: $($_.Exception.Message)"; $estado.Remove($t) }
  }
  [IO.File]::WriteAllText($EstadoF, ($estado | ConvertTo-Json -Compress), $Utf8)

  # ---- 6) ventas.json (mismo formato que ventas_facturadas.py) ----
  function N($x) { if ($null -eq $x -or $x -eq '') { return 0.0 }; [math]::Round([double]::Parse($x, $Inv), 2) }
  $VIN = New-Object Text.RegularExpressions.Regex '(?<![A-Z0-9])[A-HJ-NPR-Z0-9]{17}(?![A-Z0-9])'

  $ventas = Q @"
select v.ven_id, v.tic_id, v.fecha, v.total, c.nombre, c.celular, c.telefono, c.rfc
  from venta v left join ticket t on t.tic_id=v.tic_id left join cliente c on c.cli_id=t.cli_id
  where v.status=1 and v.tic_id is not null and v.fecha >= now() - interval $Dias day order by v.ven_id
"@ 's'
  $ids = if ($ventas.Count) { ($ventas | ForEach-Object { $_[0] }) -join ',' } else { '0' }

  $items = @{}
  foreach ($r in (Q "select ven_id, cantidad, clave, descripcion, importeCon from detallev where ven_id in ($ids) order by ven_id, orden" 's')) {
    if (-not $items.ContainsKey($r[0])) { $items[$r[0]] = New-Object Collections.Generic.List[object] }
    $items[$r[0]].Add([ordered]@{ cantidad = (N $r[1]); clave = $r[2]; descripcion = $r[3]; importe = (N $r[4]) })
  }
  $cobros = @{}
  foreach ($r in (Q "select m.ven_id, tp.nombre, tp.abr, sum(m.total) from movimiento m left join tipopago tp on tp.tpa_id=m.tpa_id where m.status=1 and m.ven_id in ($ids) group by m.ven_id, tp.tpa_id" 's')) {
    if (-not $cobros.ContainsKey($r[0])) { $cobros[$r[0]] = New-Object Collections.Generic.List[object] }
    $cobros[$r[0]].Add([ordered]@{ forma = $r[1]; abr = $r[2]; monto = (N $r[3]) })
  }
  $facturas = @{}
  $sqlF = "select x.ven_id, f.serieFolio, f.uuid, f.fecha, f.total, replace(replace(replace(c.cfdi, char(13), ' '), char(10), ' '), char(9), ' ') " +
          "from facturacfdiven x join facturacfdi f on f.fcf_id=x.fcf_id left join xmlcfdi c on c.xcf_id=f.xcf_id " +
          "where x.ven_id in ($ids) and f.status=1 order by f.fcf_id"
  foreach ($r in (Q $sqlF 's')) {
    $facturas[$r[0]] = [ordered]@{ serie_folio = $r[1]; uuid = $r[2]; fecha = $r[3]; total = (N $r[4]); xml = $r[5] }
  }

  # arreglo plano (JSON siempre como lista, aunque traiga 1 elemento)
  function A($x) { $r = New-Object Collections.ArrayList; if ($null -ne $x) { foreach ($i in $x) { [void]$r.Add($i) } }; return , $r.ToArray() }
  $lista = New-Object Collections.Generic.List[object]
  foreach ($v in $ventas) {
    $ven = $v[0]
    $its = if ($items.ContainsKey($ven)) { $items[$ven] } else { New-Object Collections.Generic.List[object] }
    $cob = if ($cobros.ContainsKey($ven)) { $cobros[$ven] } else { New-Object Collections.Generic.List[object] }
    $fac = if ($facturas.ContainsKey($ven)) { $facturas[$ven] } else { $null }
    $serie = $null
    $textos = @($its | ForEach-Object { [string]$_.clave }) + @($its | ForEach-Object { [string]$_.descripcion }) + @([string]$(if ($fac) { $fac.xml }))
    foreach ($tx in $textos) { if (-not $tx) { continue }; $m = $VIN.Match(([string]$tx).ToUpper()); if ($m.Success) { $serie = $m.Value; break } }
    $suma = { param($p) [math]::Round((($cob | Where-Object { ([string]$_.forma).ToLower().Contains($p) } | ForEach-Object { $_.monto }) | Measure-Object -Sum).Sum, 2) }
    $otros = New-Object Collections.Generic.List[object]
    foreach ($c in $cob) { $f = ([string]$c.forma).ToLower(); if (-not ($f.Contains('efectivo') -or $f.Contains('transfer') -or $f.Contains('vale'))) { $otros.Add($c) } }
    $aIts = A $its; $aCob = A $cob; $aOtros = A $otros
    $lista.Add([ordered]@{
      ticket = [int]$v[1]; fecha = $v[2]; total = (N $v[3])
      es_moto = [bool](@($its | Where-Object { $_.importe -ge 10000 }).Count)
      cliente = [ordered]@{ nombre = $v[4]; celular = $(if ($v[5]) { $v[5] } else { $null }); telefono = $(if ($v[6]) { $v[6] } else { $null }); rfc = $v[7] }
      articulos = $aIts; serie_vin = $serie; cobros = $aCob
      sugerido = [ordered]@{
        enganche = (& $suma 'efectivo'); financiera = (& $suma 'transfer'); nota_credito_vales = (& $suma 'vale')
        otros_cobros = $aOtros; revisar = @('enganche', 'financiera')
        regla = 'Enganche = efectivo; financiera = transferencia; vales = nota de crédito. Siempre revisar (no siempre es así).'
      }
      factura = $fac
    })
  }
  # ---- 6b) inventario: articulos activos con existencia (motos = una por unidad, con datos de Caracteristicas) ----
  function Campo([string]$txt, [string]$pat) { $m = [regex]::Match($txt, "(?im)^\s*(?:$pat)\s*:\s*(.+?)\s*$"); if ($m.Success) { $m.Groups[1].Value.Trim() } else { $null } }
  $invLista = New-Object Collections.Generic.List[object]
  $sqlI = "select a.clave, a.descripcion, a.existencia, a.precio1, ifnull(c.nombre,''), " +
          "replace(replace(ifnull(a.caracteristicas,''), char(13), ''), char(9), ' ') " +
          "from articulo a left join categoria c on c.cat_id=a.cat_id where a.status=1 and a.servicio=0 and a.existencia>0 order by a.descripcion, a.clave"
  foreach ($r in (Q $sqlI 's')) {
    $car = U ([string]$r[5])
    $vinInv = $null; $m = $VIN.Match((([string]$r[0]) + ' ' + $car).ToUpper()); if ($m.Success) { $vinInv = $m.Value }
    $esMoto = [bool]($vinInv -or $car -match '(?i)UNIDAD NUEVA|N.MERO DE (CHASIS|SERIE)')
    $invLista.Add([ordered]@{
      clave = $r[0]; descripcion = $r[1]; existencia = (N $r[2]); precio_sin_iva = (N $r[3]); precio_con_iva = [math]::Round((N $r[3]) * 1.16, 2)
      categoria = $r[4]; es_moto = $esMoto; serie_vin = $vinInv
      marca = (Campo $car 'MARCA'); modelo = (Campo $car 'MODELO'); color = (Campo $car 'COLOR'); anio = (Campo $car 'A.O')
    })
  }
  $doc = [ordered]@{ sucursal = $cfg.suc; generado = (Get-Date).ToString('yyyy-MM-dd HH:mm'); dias = $Dias; ventas = (A $lista); inventario = (A $invLista) }
  $json = $doc | ConvertTo-Json -Depth 10 -Compress
  $nFact = @($lista | Where-Object { $_.factura }).Count
  L "Ventas: $($lista.Count) en $Dias dias, $nFact facturadas; inventario: $($invLista.Count) articulos ($(@($invLista | Where-Object { $_.es_moto }).Count) motos)"


  if ($cfg.prueba) {
    [IO.File]::WriteAllText((Join-Path $Trabajo 'ventas-prueba.json'), $json, $Utf8)
    L ("PRUEBA: ventas-prueba.json guardado, sin subir ({0} tablas nuevas, {1:N1} s)" -f $cambiadas.Count, ((Get-Date) - $T0).TotalSeconds)
    exit 0
  }
  # ---- 7) subir al CRM ----
  $req = [ordered]@{ crm = 1; req = [ordered]@{ op = 'sic_subir'; impr = $cfg.tok; b64 = [Convert]::ToBase64String($Utf8.GetBytes($json)) } }
  $body = $Utf8.GetBytes(($req | ConvertTo-Json -Depth 4 -Compress))
  # (CRM) sin Invoke-RestMethod: no depende de Internet Explorer y sigue a mano la redireccion de Google
  $q = [Net.WebRequest]::Create($Url); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 120000; $q.ContentLength = $body.Length
  $st = $q.GetRequestStream(); $st.Write($body, 0, $body.Length); $st.Close()
  $rp = $q.GetResponse(); $cod = [int]$rp.StatusCode; $loc = $rp.Headers['Location']
  if ($cod -ge 300 -and $cod -lt 400 -and $loc) { $rp.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = 120000; $rp = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($rp.GetResponseStream(), [Text.Encoding]::UTF8); $txtResp = $rd.ReadToEnd(); $rd.Close(); $rp.Close()
  L ('CRM: ' + $txtResp + (" ({0} tablas nuevas, {1:N1} s)" -f $cambiadas.Count, ((Get-Date) - $T0).TotalSeconds))
  if ($txtResp -match '"err"') { exit 2 }
  Marca $UltSubida $firmaTodo
}
catch {
  L ("ERROR: {0} (linea {1}: {2})" -f $_.Exception.Message, $_.InvocationInfo.ScriptLineNumber, $_.InvocationInfo.Line.Trim())
  exit 1
}
finally {
  $mtx.ReleaseMutex()
}
