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
param([switch]$Corte, [switch]$Vigia, [switch]$DelVigia)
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
$Version = '3.7.2'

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
# (Fer 26-dic, ATL-NC-21) el corte sale solo, sin depender de que nadie lo pida ni de la app de Claude: 1) si cambiaron las notas de credito desde el ultimo corte; 2) una vez al dia, 6:35 pm (si la compu estaba apagada, al prenderla).
# corte-hecho.txt = "fecha y hora del ultimo corte bueno|firma de las notas de credito". Regresa el motivo, o '' si no toca.
function TocaCorte($hecho, $firmaNc, $ahora) {
  $p = ([string]$hecho).Trim() -split '\|', 2; $ult = [datetime]::MinValue
  if ($p.Count -lt 2 -or -not [datetime]::TryParseExact($p[0], 'yyyy-MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$ult)) { return 'primera vez' }
  if ($p[1] -ne $firmaNc) { return 'cambiaron las notas de credito' }
  $u = $ahora.Date.AddHours(18).AddMinutes(35); if ($ahora -lt $u) { $u = $u.AddDays(-1) }
  if ($ult -lt $u) { return 'el del dia' }; return ''
}

# Java despierto para el PDF de la factura (ver 9b). arranque.txt = programa, carpeta y argumentos con que se prende; lo deja la corrida normal y asi el vigia lo puede despertar desde el primer movimiento de SICAR
$genDir = Join-Path $Trabajo 'gen'; $VivoF = Join-Path $genDir 'vivo.txt'; $ArrF = Join-Path $genDir 'arranque.txt'
function GenEstado {   # '' = no hay; arranca | listo | nosirve
  if (-not (Test-Path $VivoF)) { return '' }; try { $x = [IO.File]::ReadAllText($VivoF); $s = ((Get-Date) - (Get-Item $VivoF).LastWriteTime).TotalSeconds } catch { return 'arranca' }
  if ($s -gt $(if ($x -eq 'arranca 0') { 25 } else { 6 }) -or $x -like 'adios*') { return '' }; return ($x -split ' ')[0]
}
function GenDespierta {
  if ((GenEstado) -or -not (Test-Path $ArrF) -or (Reciente (Join-Path $genDir 'nosirve.txt') 6)) { return }
  $x = [IO.File]::ReadAllText($ArrF, $Utf8) -split "`n", 3; if ($x.Count -lt 3 -or -not (Test-Path $x[0])) { return }
  $li = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024); if ($li -lt 700) { L "Java despierto: hay $li MB libres, no se prende"; return }
  Get-ChildItem $genDir -Filter '*.txt' | Where-Object { 'arranque.txt', 'nosirve.txt' -notcontains $_.Name } | Remove-Item -Force -ErrorAction SilentlyContinue; [IO.File]::WriteAllText($VivoF, 'arranca 0')
  $env:__COMPAT_LAYER = 'RunAsInvoker'; try { $p = Start-Process -FilePath $x[0] -ArgumentList $x[2] -WorkingDirectory $x[1] -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $genDir 'java.log') -RedirectStandardError (Join-Path $genDir 'java-err.log') } finally { $env:__COMPAT_LAYER = $null }
  try { $p.PriorityClass = 'BelowNormal' } catch { }; L "Java despierto: prende ($li MB libres)"
}
function EsDeVenta($a, $b, $idx) { $x = $a -split ';'; $y = $b -split ';'; foreach ($i in $idx) { if ($i -ge 0 -and $x[$i] -ne $y[$i]) { return $true } }; return $false }

# ---- 00) vigia (Fer 21-dic): un solo proceso que cada segundo mira la fecha de los archivos de SICAR (no los abre, no usa internet).
#       Cuando cambian y ya se quedaron quietos, corre este mismo script normal. Si se cierra, la corrida de cada 5 min lo vuelve a prender.
#       Para apagarlo en una compu: "vigia": false en cfg.json.
if ($Vigia) {
  $mv = New-Object Threading.Mutex($false, 'Global\NovamotosSicarVigia')
  try { if (-not $mv.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }
  try {
    $yo = $MyInvocation.MyCommand.Path; $miFecha = (Get-Item $yo).LastWriteTimeUtc
    $cv = Get-Content -Raw -Encoding UTF8 (Join-Path $Aqui 'cfg.json') | ConvertFrom-Json
    $dir = $cv.sicar; $rutaF = Join-Path $Trabajo 'sicar-ruta.txt'
    if (-not $dir -and (Test-Path $rutaF)) { $dir = (Get-Content -Raw $rutaF).Trim() }
    if (-not $dir -or -not (Test-Path (Join-Path $dir 'venta.ibd'))) { exit 0 }
    $firmaV = { ($TABLAS | ForEach-Object { $f = New-Object IO.FileInfo (Join-Path $dir "$_.ibd"); '{0}|{1}' -f $f.LastWriteTimeUtc.Ticks, $f.Length }) -join ';' }
    $base = & $firmaV; $antes = $base; $ultV = [datetime]::MinValue; $quieto = 0; $deVenta = @('venta', 'movimiento', 'facturacfdi', 'facturacfdiven', 'xmlcfdi', 'cliente' | ForEach-Object { [array]::IndexOf($TABLAS, $_) })
    L 'vigia: arranca'
    while ($true) {
      Start-Sleep -Seconds 1
      $h = (Get-Date).Hour
      if ($h -lt 10 -or $h -ge 20) { break }
      if ((Get-Item $yo).LastWriteTimeUtc -ne $miFecha) { break }   # llego version nueva: la siguiente corrida prende el vigia nuevo
      $ahora = & $firmaV
      if ($ahora -eq $antes) { $quieto++ } else { $quieto = 0; if ($cv.java_vivo -ne $false -and (EsDeVenta $antes $ahora $deVenta)) { try { GenDespierta } catch { L ('Java despierto: ' + $_.Exception.Message) } } }   # primer movimiento de una venta: Java va despertando mientras SICAR acaba de guardar
      # (Fer 26-dic: papeles en menos de 10 s) antes eran 5 a 10 s de espera y 30 entre corridas: la factura que salia pegada al cobro perdia hasta 20 s. Lo que no es de venta (existencias, precios) sigue cada 30
      if ($ahora -ne $base -and $quieto -ge 3 -and ((Get-Date) - $ultV).TotalSeconds -ge $(if (EsDeVenta $base $ahora $deVenta) { 4 } else { 30 })) {
        # si hay una corrida en curso, se espera a que termine para no perder el cambio
        $mt = New-Object Threading.Mutex($false, 'Global\NovamotosSicarSubir'); $libre = $false
        try { $libre = $mt.WaitOne(0) } catch [Threading.AbandonedMutexException] { $libre = $true }
        if ($libre) {
          $mt.ReleaseMutex(); $base = $ahora; $ultV = Get-Date
          Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $yo + '"'), '-DelVigia') -WindowStyle Hidden
        }
        $mt.Dispose()
      }
      $antes = $ahora
    }
  } catch { L ('vigia: ' + $_.Exception.Message) }
  finally { try { $mv.ReleaseMutex() } catch { } }
  exit 0
}

# ---- 0) Claude de escritorio: si alguien lo cerro, se vuelve a abrir (el agente corre esto cada 5 min) ----
# Nunca detiene lo demas; deja una linea en el log solo cuando lo abre o si falla. Se apaga con "abrir_claude": false en cfg.json.
try {
  $cfg0 = $null; try { $cfg0 = Get-Content -Raw (Join-Path $Aqui 'cfg.json') | ConvertFrom-Json } catch {}
  if (-not ($cfg0 -and $cfg0.abrir_claude -eq $false)) {
    if (-not (Get-Process -Name 'claude' -ErrorAction SilentlyContinue)) {
      $exe = $null
      foreach ($c in @((Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe'), (Join-Path $env:LOCALAPPDATA 'Programs\Claude\Claude.exe'), (Join-Path $env:ProgramFiles 'Claude\Claude.exe'))) { if (Test-Path $c) { $exe = $c; break } }
      if ($exe) { Start-Process -FilePath $exe; $script:abriClaude = $true; L 'Claude estaba cerrado: lo abri' }
      else {
        $pk = Get-AppxPackage -Name '*Claude*' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pk) {
          $app = ((Get-AppxPackageManifest $pk).Package.Applications.Application | Select-Object -First 1).Id
          Start-Process -FilePath 'explorer.exe' -ArgumentList ('shell:AppsFolder\' + $pk.PackageFamilyName + '!' + $app)
          $script:abriClaude = $true; L 'Claude estaba cerrado: lo abri'
        }
      }
    }
  }
  # si lo acabo de abrir: lo minimizo para que no estorbe (queda en la barra de tareas)
  if ($script:abriClaude) {
    Add-Type -Namespace NM -Name Win -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int n);'
    for ($i = 0; $i -lt 30; $i++) {
      Start-Sleep -Milliseconds 500
      $w = Get-Process -Name 'claude' -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
      if ($w) { Start-Sleep -Seconds 2; [void][NM.Win]::ShowWindowAsync($w.MainWindowHandle, 6); break }
    }
  }
} catch { L ('No pude abrir Claude: ' + $_.Exception.Message) }

New-Item -ItemType Directory -Force -Path $Trabajo | Out-Null
$SinSicar = Join-Path $Trabajo 'sin-sicar.txt'
$FalloMaria = Join-Path $Trabajo 'mysql-fallo.txt'
# salidas rapidas y silenciosas
if (Reciente $SinSicar 24) { exit 0 }
if (Reciente $FalloMaria 6) { exit 0 }

# ---- una sola corrida a la vez ----
$mtx = New-Object Threading.Mutex($false, 'Global\NovamotosSicarSubir')
$Suelto = $false; $tieneS = $false
if (-not $mtx.WaitOne(0)) { exit 0 }
try {
  $cfg = Get-Content -Raw -Encoding UTF8 (Join-Path $Aqui 'cfg.json') | ConvertFrom-Json
  if (-not $cfg.tok -and -not $cfg.prueba) { throw 'cfg.json sin tok' }
  $Url  = if ($cfg.url) { $cfg.url } else { 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec' }
  $Dias = if ($cfg.dias) { [int]$cfg.dias } else { 45 }

  # ---- 7) subir al CRM (sin Invoke-RestMethod: no depende de Internet Explorer y sigue a mano la redireccion de Google) ----
  $EsperaCrm = 120000
  function Subir($reqIn) {
    $req = [ordered]@{ crm = 1; req = $reqIn }
    $body = $Utf8.GetBytes(($req | ConvertTo-Json -Depth 4 -Compress))
    $q = [Net.WebRequest]::Create($Url); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = $EsperaCrm; $q.ContentLength = $body.Length
    $st = $q.GetRequestStream(); $st.Write($body, 0, $body.Length); $st.Close()
    $rp = $q.GetResponse(); $cod = [int]$rp.StatusCode; $loc = $rp.Headers['Location']
    if ($cod -ge 300 -and $cod -lt 400 -and $loc) { $rp.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = $EsperaCrm; $rp = $q.GetResponse() }
    $rd = New-Object IO.StreamReader($rp.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $rp.Close()
    return $t
  }

  # ---- 0d) (Fer 21-dic) las hojas salen en la impresora de hojas por su nombre, no en la predeterminada de Windows (que a veces es la de tickets o PDF).
  #      Cambia agente.ps1 una sola vez y lo reinicia. Respaldo: agente.ps1.antes-impresora. Solo en las sucursales de la lista; empieza en Tenancingo.
  #      Para fijar otra: escribir el nombre exacto en impresora.txt de esta carpeta. Sin impresora de hojas, usa la predeterminada como antes.
  if (@('tenancingo') -contains [string]$cfg.suc) {
    try {
      $ag = Join-Path $Aqui 'agente.ps1'
      $viejo = "@('-print-to-default', '-silent',"
      if ((Test-Path $ag) -and -not (Test-Path (Join-Path $Aqui 'trabajo_*.pdf'))) {
        $t = [IO.File]::ReadAllText($ag)
        if ($t.Contains($viejo) -and $t.Contains("Log 'arranca'") -and -not $t.Contains('function ImpHojas')) {
          $fn = @'
function ImpHojas {
  $n = @(Get-CimInstance Win32_Printer | Select-Object -ExpandProperty Name)
  $x = ''; $fi = Join-Path $D 'impresora.txt'
  if (Test-Path $fi) { $x = ([IO.File]::ReadAllText($fi)).Trim() }
  if (-not ($x -and ($n -contains $x))) { $x = $n | Where-Object { $_ -match 'Brother|LaserJet|EPSON L|EcoTank|DCP-|MFC-' -and $_ -notmatch 'PDF|XPS|OneNote|Fax|SICAR|tick|POS|TM-' } | Select-Object -First 1 }
  if (-not $x) { $x = (Get-CimInstance Win32_Printer -Filter 'Default=TRUE' | Select-Object -First 1).Name }
  return [string]$x
}
'@
          $t2 = $t.Replace($viejo, "@('-print-to', ('`"' + (ImpHojas) + '`"'), '-silent',")
          $t2 = $t2.Replace("(Get-CimInstance Win32_Printer -Filter 'Default=TRUE' | Select-Object -First 1).Name`r`n  `$b =", "ImpHojas`r`n  `$b =")
          $t2 = $t2.Replace("Log 'arranca'", ($fn -replace "`r?`n", "`r`n") + "`r`nLog ('arranca; hojas en: ' + (ImpHojas))")
          $err = $null; [void][Management.Automation.Language.Parser]::ParseInput($t2, [ref]$null, [ref]$err)
          if ($err.Count) { throw 'el agente nuevo tiene un error de sintaxis; se queda el anterior' }
          Copy-Item $ag "$ag.antes-impresora" -Force
          [IO.File]::WriteAllText($ag, $t2, (New-Object Text.UTF8Encoding $true))
          L 'agente: ahora imprime en la impresora de hojas por su nombre; se reinicia'
          Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*NovamotosImprimir*agente.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
          Start-Sleep -Seconds 2
          Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $ag + '"')) -WindowStyle Hidden
        }
      }
    } catch { L ('agente: no se pudo cambiar la impresora: ' + $_.Exception.Message) }
  }

  # ---- 0e) (Fer 23-dic) programa Novamotos (cuadros de venta, financieras): se instala solo en las sucursales de «instalar» de programa/datos.json. Nadie pica nada.
  #      Usa la misma llave que ya tiene esta compu. Si falla, se intenta otra vez en 1 hora y todo sigue como antes. Para no instalarlo aqui: "programa": false en cfg.json.
  try {
    $marP = Join-Path $Trabajo 'programa-intento.txt'
    if (-not $cfg.prueba -and $cfg.tok -and $cfg.programa -ne $false -and -not (Test-Path (Join-Path $Aqui 'programa\version.json')) -and -not (Reciente $marP 1)) {
      $pag = if ($cfg.pagina) { [string]$cfg.pagina } else { 'https://fernandoabrego2020-pixel.github.io/crm-nm/' }
      $wcP = New-Object Net.WebClient
      $dP = $Utf8.GetString($wcP.DownloadData($pag + 'programa/datos.json?t=' + (Get-Date).Ticks)).TrimStart([char]0xFEFF) | ConvertFrom-Json
      if (@($dP.instalar) -contains [string]$cfg.suc) {
        Marca $marP (Get-Date).ToString('s')
        $ins = Join-Path $Trabajo 'instalar-novamotos.bat'; $wcP.DownloadFile($pag + 'programa/instalar-novamotos.bat?t=' + (Get-Date).Ticks, $ins)
        $env:NM_OPCION = [string]([array]::IndexOf(@('prueba', 'lerma', 'santiago', 'atlacomulco', 'tenancingo', 'valle', 'aodes', 'almoloya'), [string]$cfg.suc)); $env:NM_SINPAUSA = '1'; if ($cfg.pagina) { $env:NM_PAGINA = $pag }
        L 'programa Novamotos: se instala'
        Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('""' + $ins + '" > "' + (Join-Path $Trabajo 'instalar.log') + '" 2>&1"')) -WindowStyle Hidden
      }
    }
  } catch { L ('programa Novamotos: ' + $_.Exception.Message) }

  # ---- 0b) el CRM pide un corte (alguien abrio Tramitar reporte): op sic_corte responde {corte:1} una sola vez por pedido ----
  if (-not $cfg.prueba -and -not $Corte -and -not $DelVigia) {   # el vigia trae una venta: eso no espera a internet, lo ve la corrida de cada 5 min
    try { if ((Subir ([ordered]@{ op = 'sic_corte'; impr = $cfg.tok })) -match '"corte"\s*:\s*1') { $Corte = $true; L 'El CRM pidio un corte' } } catch { }
  }
  # corte pedido a mano: archivo sicar-trabajo\corte-pedido.txt (se borra solo)
  $CortePedido = Join-Path $Trabajo 'corte-pedido.txt'
  if (-not $Corte -and (Test-Path $CortePedido)) { $Corte = $true; Remove-Item $CortePedido -Force -ErrorAction SilentlyContinue; L 'Corte pedido a mano' }
  # ---- 0c) registro del dia para el Checklist (una vez por hora): version, impresora, lo que subio, lo que imprimio y errores ----
  # Sube "FECHA registro.json" a la carpeta de la sucursal (reemplaza). Sin contrasenas ni datos de clientes.
  if (-not $cfg.prueba -and -not $DelVigia) {
    try {
      $RegMarca = Join-Path $Trabajo 'registro-subido.txt'
      $horaK = (Get-Date).ToString('yyyy-MM-dd HH')
      if (-not ((Test-Path $RegMarca) -and ((Get-Content -Raw $RegMarca).Trim() -eq $horaK))) {
        $hoyR = (Get-Date).ToString('yyyy-MM-dd')
        $deHoy = { param($f) if (Test-Path $f) { @(Get-Content -Encoding UTF8 $f | ForEach-Object { [string]$_ } | Where-Object { $_.StartsWith($hoyR) }) } else { @() } }
        $imps = @(); $impDef = ''
        try { $ps = @(Get-CimInstance Win32_Printer); $imps = @($ps | ForEach-Object { [string]$_.Name }); $impDef = [string](($ps | Where-Object { $_.Default } | Select-Object -First 1).Name) } catch { }
        $agente = Join-Path $Aqui 'agente.ps1'
        $reg = [ordered]@{
          fecha = $hoyR; generado = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); version = $Version; compu = $env:COMPUTERNAME
          script_fecha = (Get-Item $MyInvocation.MyCommand.Path).LastWriteTime.ToString('yyyy-MM-dd HH:mm')
          agente_fecha = $(if (Test-Path $agente) { (Get-Item $agente).LastWriteTime.ToString('yyyy-MM-dd HH:mm') } else { '' })
          impresora_predeterminada = $impDef; impresoras = $imps
          sicar_subir_log = @(& $deHoy $Log); agente_registro = @(& $deHoy (Join-Path $Aqui 'registro.txt'))
          detalle = @($(foreach ($dd in 0, 1) { $ff = (Get-Date).AddDays(-$dd).ToString('yyyy-MM-dd'); $fp = Join-Path $Aqui "programa\detalle-$ff.txt"; if (Test-Path $fp) { Get-Content -Encoding UTF8 $fp | Select-Object -Last 150 | ForEach-Object { "$ff $_" } } })); asistente_log = @(@(& $deHoy (Join-Path $Aqui 'programa\asistente.log')) | Select-Object -Last 150); compra_log = @(@(& $deHoy (Join-Path $Aqui 'programa\compra.log')) | Select-Object -Last 100)
        }
        $tr = Subir ([ordered]@{ op = 'sic_subir'; impr = $cfg.tok; tipo = 'archivo'; nombre = "$hoyR registro.json"; reemplazar = 1; b64 = [Convert]::ToBase64String($Utf8.GetBytes(($reg | ConvertTo-Json -Depth 4 -Compress))) })
        if ($tr -match '"ok"\s*:\s*true') { Marca $RegMarca $horaK } else { L ('registro: el CRM no lo acepto: ' + $tr) }
      }
    } catch { L ('registro: ' + $_.Exception.Message) }
  }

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

  # ---- 1b) prender el vigia si no esta prendido (por ahora solo las sucursales de la lista) ----
  if ((@('lerma', 'santiago', 'atlacomulco', 'tenancingo', 'valle', 'aodes', 'almoloya') -contains [string]$cfg.suc) -and -not $cfg.prueba -and $cfg.vigia -ne $false -and (Get-Date).Hour -ge 10 -and (Get-Date).Hour -lt 20) {
    try {
      $mv = New-Object Threading.Mutex($false, 'Global\NovamotosSicarVigia'); $sinVigia = $false
      try { $sinVigia = $mv.WaitOne(0) } catch [Threading.AbandonedMutexException] { $sinVigia = $true }
      if ($sinVigia) { $mv.ReleaseMutex() }
      $mv.Dispose()
      if ($sinVigia) { Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $MyInvocation.MyCommand.Path + '"'), '-Vigia') -WindowStyle Hidden }
    } catch { L ('vigia: no prendio: ' + $_.Exception.Message) }
  }

  # ---- 2) firma de las tablas: si nada cambio desde la ultima subida, termino ----
  $firmas = [ordered]@{}
  foreach ($t in $TABLAS) {
    $f = Get-Item (Join-Path $Src "$t.ibd")
    $firmas[$t] = '{0}|{1}' -f $f.LastWriteTimeUtc.Ticks, $f.Length
  }
  $firmaTodo = ($firmas.Values -join ';') + ";$Dias;" + (Get-Date).ToString('yyyy-MM-dd')
  $UltSubida = Join-Path $Trabajo 'ultima-subida.txt'
  $PdfReintentar = Join-Path $Trabajo 'pdf-reintentar.txt'
  $faltaMotos = (@('lerma', 'santiago', 'atlacomulco', 'tenancingo', 'valle', 'aodes', 'almoloya') -contains [string]$cfg.suc) -and -not (Test-Path (Join-Path $Trabajo 'motos-locales.json'))
  $CorteHecho = Join-Path $Trabajo 'corte-hecho.txt'; $CorteIntento = Join-Path $Trabajo 'corte-intento.txt'; $CorteSolo = ''
  $ocupF = Join-Path $Aqui 'programa\ocupado.txt'
  if (-not $Corte -and -not $cfg.prueba -and -not (Reciente $CorteIntento 0.33) -and -not (Reciente $ocupF 0.05)) {
    $CorteSolo = TocaCorte $(if (Test-Path $CorteHecho) { [IO.File]::ReadAllText($CorteHecho) } else { '' }) $firmas['notacredito'] (Get-Date)
  }
  if (-not $CorteSolo -and -not $Corte -and -not $cfg.prueba -and -not $faltaMotos -and -not (Reciente $PdfReintentar 3) -and (Test-Path $UltSubida) -and ((Get-Content -Raw $UltSubida).Trim() -eq $firmaTodo)) { exit 0 }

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
  function Firma($t) { $f = Get-Item (Join-Path $Src "$t.ibd"); '{0}|{1}' -f $f.LastWriteTimeUtc.Ticks, $f.Length }
  function ImportarTablas($tbls) {
    $cam = @($tbls | Where-Object { Test-Path (Join-Path $Src "$_.ibd") } | Where-Object { -not $hay.ContainsKey($_) -or $estado[$_] -ne (Firma $_) })
    foreach ($t in $cam) {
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
    try { Q "alter table ``$t`` import tablespace" 's' | Out-Null; $estado[$t] = (Firma $t); $hay[$t] = 1 }
    catch { L "Aviso import ${t}: $($_.Exception.Message)"; $estado.Remove($t) }
    }
    [IO.File]::WriteAllText($EstadoF, ($estado | ConvertTo-Json -Compress), $Utf8)
    return , $cam
  }
  $cambiadas = ImportarTablas $TABLAS

  # ---- 6) ventas.json (mismo formato que ventas_facturadas.py) ----
  function N($x) { if ($null -eq $x -or $x -eq '') { return 0.0 }; [math]::Round([double]::Parse($x, $Inv), 2) }
  $VIN = New-Object Text.RegularExpressions.Regex '(?<![A-Z0-9])[A-HJ-NPR-Z0-9]{17}(?![A-Z0-9])'

  $ventas = Q @"
select v.ven_id, v.tic_id, v.fecha, v.total, c.nombre, c.celular, c.telefono, c.rfc
  from venta v left join ticket t on t.tic_id=v.tic_id left join cliente c on c.cli_id=t.cli_id
  where v.status=1 and v.tic_id is not null and v.fecha >= now() - interval $Dias day order by v.ven_id
"@ 's'
  $ids = if ($ventas.Count) { ($ventas | ForEach-Object { $_[0] }) -join ',' } else { '0' }

  # (Fer 21-dic) ficha del cliente para llenar el paquete de venta: CURP, correo y domicilio, solo de ventas de moto facturadas.
  #   Se piden solo las columnas que existan en este SICAR; si algo falla, las ventas suben igual que antes, sin ficha.
  $fichas = @{}
  try {
    $colsC = @{}; foreach ($r in (Q "select lower(column_name) from information_schema.columns where table_schema='s' and table_name='cliente'")) { $colsC[[string]$r[0]] = 1 }
    $CC = { param([string[]]$n) foreach ($x in $n) { if ($colsC.ContainsKey($x.ToLower())) { return "replace(replace(replace(ifnull(c.``$x``,''), char(13), ' '), char(10), ' '), char(9), ' ')" } }; "''" }
    $sqlC = 'select v.ven_id, ' + ((@((& $CC 'curp'), (& $CC 'mail', 'email', 'correo'), (& $CC 'domicilio', 'calle'), (& $CC 'noExt'), (& $CC 'noInt'), (& $CC 'colonia'), (& $CC 'municipio', 'ciudad', 'localidad'))) -join ', ') +
            " from venta v join ticket t on t.tic_id=v.tic_id join cliente c on c.cli_id=t.cli_id where v.ven_id in ($ids)"
    foreach ($r in (Q $sqlC 's')) {
      $x = @($r | ForEach-Object { ([string]$_).Trim() })
      $dom = $x[3]; if ($dom -and $x[4] -and $dom -notmatch ('(^|\W)' + [regex]::Escape($x[4]) + '(\W|$)')) { $dom += ' ' + $x[4] }
      if ($dom -and $x[5]) { $dom += ' INT ' + $x[5] }
      $fichas[$r[0]] = [ordered]@{ curp = $x[1].ToUpper(); correo = $x[2]; domicilio = $dom; colonia = $x[6]; municipio = $x[7] }
    }
  } catch { L ('Ficha del cliente: ' + $_.Exception.Message); $fichas = @{} }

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
  # (23-dic) la serie de la moto casi nunca viene en la venta: sale de las Caracteristicas de su articulo. Si algo falla, todo sigue como antes.
  $vinArt = @{}
  try {
    $cls = @($items.Values | ForEach-Object { $_ } | Where-Object { $_.importe -ge 10000 -and $_.clave } | ForEach-Object { "'" + ([string]$_.clave).Replace('\', '\\').Replace("'", "''") + "'" } | Select-Object -Unique)
    if ($cls.Count) { foreach ($r in (Q ("select clave, replace(replace(replace(ifnull(caracteristicas,''), char(13), ' '), char(10), ' '), char(9), ' ') from articulo where clave in (" + ($cls -join ',') + ")") 's')) { $m = $VIN.Matches(([string]$r[1]).ToUpper()); if ($m.Count -eq 1 -and $m[0].Value -match '[A-Z]' -and ($m[0].Value -replace '\D', '').Length -ge 4) { $vinArt[[string]$r[0]] = $m[0].Value } } }
  } catch { L ('Serie del articulo: ' + $_.Exception.Message); $vinArt = @{} }
  function ConceptosDe($x) { $m = [regex]::Match([string]$x, '(?is)<(?:\w+:)?Conceptos\b.*?</(?:\w+:)?Conceptos>'); if (-not $m.Success) { return '' }; return $m.Value }
  $lista = New-Object Collections.Generic.List[object]
  foreach ($v in $ventas) {
    $ven = $v[0]
    $its = if ($items.ContainsKey($ven)) { $items[$ven] } else { New-Object Collections.Generic.List[object] }
    $cob = if ($cobros.ContainsKey($ven)) { $cobros[$ven] } else { New-Object Collections.Generic.List[object] }
    $fac = if ($facturas.ContainsKey($ven)) { $facturas[$ven] } else { $null }
    $serie = $null
    $textos = @($its | ForEach-Object { [string]$_.clave }) + @($its | ForEach-Object { [string]$_.descripcion }) + @(ConceptosDe $(if ($fac) { $fac.xml }))   # (Fer 26-dic, AODESV-53) solo los conceptos: el sello digital de la factura trae letras al azar y una vez parecieron una serie
    foreach ($tx in $textos) { if (-not $tx) { continue }; $m = @($VIN.Matches(([string]$tx).ToUpper()) | Where-Object { $_.Value -match '\d{4}$' }); if ($m.Count) { $serie = $m[0].Value; break } }   # una serie siempre acaba en 4 numeros
    if (-not $serie) { foreach ($it in $its) { if ($it.importe -ge 10000 -and $vinArt.ContainsKey([string]$it.clave)) { $serie = $vinArt[[string]$it.clave]; break } } }
    $suma = { param($p) [math]::Round((($cob | Where-Object { ([string]$_.forma).ToLower().Contains($p) } | ForEach-Object { $_.monto }) | Measure-Object -Sum).Sum, 2) }
    $otros = New-Object Collections.Generic.List[object]
    foreach ($c in $cob) { $f = ([string]$c.forma).ToLower(); if (-not ($f.Contains('efectivo') -or $f.Contains('transfer') -or $f.Contains('vale'))) { $otros.Add($c) } }
    $aIts = A $its; $aCob = A $cob; $aOtros = A $otros
    $moto = [bool](@($its | Where-Object { $_.importe -ge 10000 }).Count)
    $cliV = [ordered]@{ nombre = $v[4]; celular = $(if ($v[5]) { $v[5] } else { $null }); telefono = $(if ($v[6]) { $v[6] } else { $null }); rfc = $v[7] }
    if ($moto -and $fac -and $fichas.ContainsKey($ven)) { $cliV['ficha'] = $fichas[$ven] }
    $lista.Add([ordered]@{
      ticket = [int]$v[1]; fecha = $v[2]; total = (N $v[3])
      es_moto = $moto
      cliente = $cliV
      articulos = $aIts; serie_vin = $serie; cobros = $aCob
      sugerido = [ordered]@{
        # (Fer 26-dic) con cheque, el cheque es la financiera y lo demas es el enganche (puede ser 0: credito sin enganche). Sin cheque, como siempre
        enganche = $(if ((& $suma 'cheque') -gt 0) { [math]::Round((& $suma 'efectivo') + (& $suma 'tarjeta') + (& $suma 'transfer'), 2) } else { (& $suma 'efectivo') })
        financiera = $(if ((& $suma 'cheque') -gt 0) { (& $suma 'cheque') } else { (& $suma 'transfer') }); cheque = (& $suma 'cheque'); nota_credito_vales = (& $suma 'vale')
        otros_cobros = $aOtros; revisar = @('enganche', 'financiera')
        regla = 'Enganche = efectivo; financiera = transferencia; vales = nota de crédito. Siempre revisar (no siempre es así).'
      }
      factura = $fac
    })
  }
  # ---- 6a) (Fer 23-dic) las motos facturadas de hoy quedan tambien en esta compu: los cuadros de venta se abren sin esperar a internet ----
  if (Test-Path (Join-Path $Aqui 'programa\version.json')) {
    try {
      $hoyL = (Get-Date).ToString('yyyy-MM-dd'); $loc = New-Object Collections.Generic.List[object]
      foreach ($x in $lista) { if ($x.es_moto -and $x.factura -and ([string]$x.factura.fecha).StartsWith($hoyL)) {
          $fl = [ordered]@{ serie_folio = $x.factura.serie_folio; fecha = $x.factura.fecha; total = $x.factura.total }
          $loc.Add([ordered]@{ ticket = $x.ticket; es_moto = $true; serie_vin = $x.serie_vin; total = $x.total; cliente = [ordered]@{ nombre = $x.cliente.nombre; celular = $x.cliente.celular; telefono = $x.cliente.telefono }; articulos = $x.articulos; sugerido = $x.sugerido; factura = $fl }) } }
      $fL = Join-Path $Trabajo 'ventas-locales.json'; $jL = ([ordered]@{ ventas = (A $loc) } | ConvertTo-Json -Depth 8 -Compress)
      if (-not (Test-Path $fL) -or [IO.File]::ReadAllText($fL) -ne $jL) { [IO.File]::WriteAllText("$fL.tmp", $jL, $Utf8); Move-Item "$fL.tmp" $fL -Force }
    } catch { L ('ventas-locales: ' + $_.Exception.Message) }
    # ---- 6a-2) (Fer 25-dic) las motos facturadas en los ultimos 7 dias, completas: con esto papeles.ps1 arma los papeles aqui mismo. Solo queda en esta compu ----
    if (@('lerma', 'santiago', 'atlacomulco', 'tenancingo', 'valle', 'aodes', 'almoloya') -contains [string]$cfg.suc) {
      try {
        $des = (Get-Date).AddDays(-7).ToString('yyyy-MM-dd'); $lm = New-Object Collections.Generic.List[object]
        foreach ($x in $lista) { if ($x.es_moto -and $x.factura -and [string]::CompareOrdinal([string]$x.factura.fecha, $des) -ge 0) {
            $lm.Add([ordered]@{ ticket = $x.ticket; es_moto = $true; serie_vin = $x.serie_vin; total = $x.total; cliente = $x.cliente; cobros = $x.cobros; sugerido = $x.sugerido
              factura = [ordered]@{ serie_folio = $x.factura.serie_folio; uuid = $x.factura.uuid; fecha = $x.factura.fecha; total = $x.factura.total } }) } }
        $fM = Join-Path $Trabajo 'motos-locales.json'; $jM = ([ordered]@{ ventas = (A $lm) } | ConvertTo-Json -Depth 8 -Compress)
        if (-not (Test-Path $fM) -or [IO.File]::ReadAllText($fM) -ne $jM) { [IO.File]::WriteAllText("$fM.tmp", $jM, $Utf8); Move-Item "$fM.tmp" $fM -Force }
        # (Fer 25-dic: «que se fuera armando desde que cobran») moto cobrada hace poco y todavia sin factura: se adelanta lo que se pueda para que al facturar falte menos
        $hoyM = (Get-Date).ToString('yyyy-MM-dd'); $cobrada = $lista | Where-Object { $_.es_moto -and -not $_.factura -and ([string]$_.fecha).StartsWith($hoyM) } | Select-Object -Last 1
        if ($cobrada) { $fC = Join-Path $Trabajo 'cobro-moto.txt'; if (-not (Test-Path $fC) -or ([IO.File]::ReadAllText($fC)) -ne "$hoyM $($cobrada.ticket)") { [IO.File]::WriteAllText($fC, "$hoyM $($cobrada.ticket)"); $script:Adelanta = $true } }
        $script:Fresca = [bool]($lista | Where-Object { $_.es_moto -and $_.factura -and ([string]$_.factura.fecha).StartsWith($hoyM) -and -not (Test-Path (Join-Path $Trabajo "pdf\$($_.factura.serie_folio) factura.pdf")) } | Select-Object -First 1)
      } catch { L ('motos-locales: ' + $_.Exception.Message) }
    }
  }
  # ---- 6b) inventario: articulos activos con existencia (motos = una por unidad, con datos de Caracteristicas) ----
  # ---- 9b) (Fer 26-dic: papeles en menos de 10 s) el mismo motor del PDF, pero despierto: Java tarda unos 13 s en prender y eso era lo que esperaban los papeles.
  #   Se prende en cuanto SICAR se mueve (dan de alta al cliente, cobran) y se apaga solo a los 20 min sin uso. Si no esta o no contesta, el PDF sale como siempre. Para quitarlo en una compu: "java_vivo": false en cfg.json ----
  function JavaArgs($extra) {
    $jars = @(foreach ($sub in 'modulos', 'bundle', 'lib') { Get-ChildItem -Path (Join-Path $SicarDir $sub) -Filter *.jar -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName } })
    return ('-XX:+IgnoreUnrecognizedVMOptions -XX:TieredStopAtLevel=1 -XX:+UseSerialGC {0}-javaagent:"{1}" -Djava.awt.headless=true "-Dsicar.url={2}" -Dsicar.user=root "-Dsicar.pass=" -cp "{3}"' -f $extra, (Join-Path $SicarDir 'lib\eclipselink.jar'), "jdbc:mysql://127.0.0.1:$Puerto/s?useSSL=false&zeroDateTimeBehavior=convertToNull&characterEncoding=latin1", (($jars + $genDir) -join ';'))
  }
  function GenPrende {
    if ($cfg.prueba -or $cfg.java_vivo -eq $false -or (Get-Date).Hour -ge 20) { return }
    try {
      $java = Join-Path $SicarDir 'jre8\bin\java.exe'; $no = Join-Path $genDir 'nosirve.txt'; if (-not (Test-Path $java) -or (Reciente $no 6)) { return }
      $e = GenEstado; if ($e -eq 'nosirve') { Marca $no 'x'; L 'Java despierto: aqui no arranca; el PDF sigue como antes'; return }
      New-Item -ItemType Directory -Force -Path $genDir | Out-Null; $cla = Join-Path $genDir 'GenV.class'; $b = [Convert]::FromBase64String('yv66vgAAADQCHgoAAgADBwAEDAAFAAYBABBqYXZhL2xhbmcvT2JqZWN0AQAGPGluaXQ+AQADKClWCQAIAAkHAAoMAAsADAEABEdlblYBAANkaXIBAA5MamF2YS9pby9GaWxlOwoADgAPBwAQDAARABIBAAxqYXZhL2lvL0ZpbGUBAAdnZXRQYXRoAQAUKClMamF2YS9sYW5nL1N0cmluZzsHABQBABBqYXZhL2xhbmcvU3RyaW5nBwAWAQAXamF2YS9sYW5nL1N0cmluZ0J1aWxkZXIKABUAAwoAFQAZDAAaABsBAAZhcHBlbmQBAC0oTGphdmEvbGFuZy9TdHJpbmc7KUxqYXZhL2xhbmcvU3RyaW5nQnVpbGRlcjsIAB0BAAQudG1wCgAVAB8MACAAEgEACHRvU3RyaW5nCgAiACMHACQMACUAJgEAE2phdmEvbmlvL2ZpbGUvUGF0aHMBAANnZXQBADsoTGphdmEvbGFuZy9TdHJpbmc7W0xqYXZhL2xhbmcvU3RyaW5nOylMamF2YS9uaW8vZmlsZS9QYXRoOwgAKAEABVVURi04CgATACoMACsALAEACGdldEJ5dGVzAQAWKExqYXZhL2xhbmcvU3RyaW5nOylbQgcALgEAGGphdmEvbmlvL2ZpbGUvT3Blbk9wdGlvbgoAMAAxBwAyDAAzADQBABNqYXZhL25pby9maWxlL0ZpbGVzAQAFd3JpdGUBAEcoTGphdmEvbmlvL2ZpbGUvUGF0aDtbQltMamF2YS9uaW8vZmlsZS9PcGVuT3B0aW9uOylMamF2YS9uaW8vZmlsZS9QYXRoOwcANgEAGGphdmEvbmlvL2ZpbGUvQ29weU9wdGlvbgkAOAA5BwA6DAA7ADwBACBqYXZhL25pby9maWxlL1N0YW5kYXJkQ29weU9wdGlvbgEAEFJFUExBQ0VfRVhJU1RJTkcBACJMamF2YS9uaW8vZmlsZS9TdGFuZGFyZENvcHlPcHRpb247CgAwAD4MAD8AQAEABG1vdmUBAFkoTGphdmEvbmlvL2ZpbGUvUGF0aDtMamF2YS9uaW8vZmlsZS9QYXRoO1tMamF2YS9uaW8vZmlsZS9Db3B5T3B0aW9uOylMamF2YS9uaW8vZmlsZS9QYXRoOwcAQgEAE2phdmEvbGFuZy9FeGNlcHRpb24HAEQBAB5zaWNhci9zbW9kdWxvcy9wcmludC9JbXByZXNvcmEIAEYBAAtmYWN0dXJhY2ZkaQoAQwBIDAAFAEkBABUoTGphdmEvbGFuZy9TdHJpbmc7KVYJAAgASwwATABNAQADaW1wAQAgTHNpY2FyL3Ntb2R1bG9zL3ByaW50L0ltcHJlc29yYTsHAE8BABRqYXZhL3V0aWwvUHJvcGVydGllcwoATgADBwBSAQAXamF2YS9pby9GaWxlSW5wdXRTdHJlYW0KAFEASAoATgBVDABWAFcBAARsb2FkAQAYKExqYXZhL2lvL0lucHV0U3RyZWFtOylWCgBZAFoHAFsMAFwABgEAE2phdmEvaW8vSW5wdXRTdHJlYW0BAAVjbG9zZQcAXgEAE2phdmEvbGFuZy9UaHJvd2FibGUKAF0AYAwAYQBiAQANYWRkU3VwcHJlc3NlZAEAGChMamF2YS9sYW5nL1Rocm93YWJsZTspVgoATgBkDABlAGYBABNzdHJpbmdQcm9wZXJ0eU5hbWVzAQARKClMamF2YS91dGlsL1NldDsLAGgAaQcAagwAawBsAQANamF2YS91dGlsL1NldAEACGl0ZXJhdG9yAQAWKClMamF2YS91dGlsL0l0ZXJhdG9yOwsAbgBvBwBwDABxAHIBABJqYXZhL3V0aWwvSXRlcmF0b3IBAAdoYXNOZXh0AQADKClaCwBuAHQMAHUAdgEABG5leHQBABQoKUxqYXZhL2xhbmcvT2JqZWN0OwgAeAEADGZhY3R1cmFjZmRpLgoAEwB6DAB7AHwBAApzdGFydHNXaXRoAQAVKExqYXZhL2xhbmcvU3RyaW5nOylaCgATAH4MAH8AgAEACXN1YnN0cmluZwEAFShJKUxqYXZhL2xhbmcvU3RyaW5nOwoATgCCDACDAIQBAAtnZXRQcm9wZXJ0eQEAJihMamF2YS9sYW5nL1N0cmluZzspTGphdmEvbGFuZy9TdHJpbmc7CACGAQADc2V0CgATAIgMAIkAigEABmNoYXJBdAEABChJKUMKAIwAjQcAjgwAjwCQAQATamF2YS9sYW5nL0NoYXJhY3RlcgEAC3RvVXBwZXJDYXNlAQAEKEMpQwoAFQCSDAAaAJMBABwoQylMamF2YS9sYW5nL1N0cmluZ0J1aWxkZXI7CgCVAJYHAJcMAJgAmQEAD2phdmEvbGFuZy9DbGFzcwEACmdldE1ldGhvZHMBAB0oKVtMamF2YS9sYW5nL3JlZmxlY3QvTWV0aG9kOwoAmwCcBwCdDACeABIBABhqYXZhL2xhbmcvcmVmbGVjdC9NZXRob2QBAAdnZXROYW1lCgATAKAMAKEAogEABmVxdWFscwEAFShMamF2YS9sYW5nL09iamVjdDspWgoAmwCkDAClAKYBABFnZXRQYXJhbWV0ZXJDb3VudAEAAygpSQoAmwCoDACpAKoBABFnZXRQYXJhbWV0ZXJUeXBlcwEAFCgpW0xqYXZhL2xhbmcvQ2xhc3M7CQCsAK0HAK4MAK8AsAEAEWphdmEvbGFuZy9Cb29sZWFuAQAEVFlQRQEAEUxqYXZhL2xhbmcvQ2xhc3M7CgCsALIMALMAfAEADHBhcnNlQm9vbGVhbgoArAC1DAC2ALcBAAd2YWx1ZU9mAQAWKFopTGphdmEvbGFuZy9Cb29sZWFuOwoAmwC5DAC6ALsBAAZpbnZva2UBADkoTGphdmEvbGFuZy9PYmplY3Q7W0xqYXZhL2xhbmcvT2JqZWN0OylMamF2YS9sYW5nL09iamVjdDsJAL0ArQcAvgEAEWphdmEvbGFuZy9JbnRlZ2VyCgC9AMAMAMEAwgEACHBhcnNlSW50AQAVKExqYXZhL2xhbmcvU3RyaW5nOylJCgC9AMQMALYAxQEAFihJKUxqYXZhL2xhbmcvSW50ZWdlcjsJAAgAxwwAyADJAQADZW1mAQAoTGphdmF4L3BlcnNpc3RlbmNlL0VudGl0eU1hbmFnZXJGYWN0b3J5OwsAywDMBwDNDADOAM8BACZqYXZheC9wZXJzaXN0ZW5jZS9FbnRpdHlNYW5hZ2VyRmFjdG9yeQEACGdldENhY2hlAQAbKClMamF2YXgvcGVyc2lzdGVuY2UvQ2FjaGU7CwDRANIHANMMANQABgEAF2phdmF4L3BlcnNpc3RlbmNlL0NhY2hlAQAIZXZpY3RBbGwLAMsA1gwA1wDYAQATY3JlYXRlRW50aXR5TWFuYWdlcgEAIygpTGphdmF4L3BlcnNpc3RlbmNlL0VudGl0eU1hbmFnZXI7CADaAQAzc2VsZWN0IGYgZnJvbSBGYWN0dXJhY2ZkaSBmIHdoZXJlIGYuc2VyaWVGb2xpbyA9IDpzCwDcAN0HAN4MAN8A4AEAH2phdmF4L3BlcnNpc3RlbmNlL0VudGl0eU1hbmFnZXIBAAtjcmVhdGVRdWVyeQEALShMamF2YS9sYW5nL1N0cmluZzspTGphdmF4L3BlcnNpc3RlbmNlL1F1ZXJ5OwgA4gEAAXMLAOQA5QcA5gwA5wDoAQAXamF2YXgvcGVyc2lzdGVuY2UvUXVlcnkBAAxzZXRQYXJhbWV0ZXIBAD8oTGphdmEvbGFuZy9TdHJpbmc7TGphdmEvbGFuZy9PYmplY3Q7KUxqYXZheC9wZXJzaXN0ZW5jZS9RdWVyeTsLAOQA6gwA6wB2AQAPZ2V0U2luZ2xlUmVzdWx0BwDtAQAec2ljYXIvc21vZHVsb3MvanBhL0ZhY3R1cmFjZmRpBwDvAQAcc2ljYXIvc21vZHVsb3MvanBhL1ZlbnRhQ29uZgsA3ADxDADyAPMBAARmaW5kAQA3KExqYXZhL2xhbmcvQ2xhc3M7TGphdmEvbGFuZy9PYmplY3Q7KUxqYXZhL2xhbmcvT2JqZWN0OwoA9QD2BwD3DAD4APkBABdzaWNhci9zZXNlbGxvc2NmZGkvQ0ZESQEAEm9idGVuZXJGYWN0dXJhQ0ZESQEAfChMc2ljYXIvc21vZHVsb3MvanBhL0ZhY3R1cmFjZmRpO0xzaWNhci9zbW9kdWxvcy9wcmludC9JbXByZXNvcmE7THNpY2FyL3Ntb2R1bG9zL2pwYS9WZW50YUNvbmY7KUxzaWNhci9zcmVwb3J0ZXNsaWIvUmVwb3J0ZTsKAPsA/AcA/QwA/gD/AQAac2ljYXIvc3JlcG9ydGVzbGliL1JlcG9ydGUBAAVzZXRFbQEAJChMamF2YXgvcGVyc2lzdGVuY2UvRW50aXR5TWFuYWdlcjspVgsBAQECBwEDDAEEAQUBABtzaWNhci9zcmVwb3J0ZXNsaWIvSVJlcG9ydGUBABJnZW5lcmFySmFzcGVyUHJpbnQBAG8oTHNpY2FyL3NyZXBvcnRlc2xpYi9SZXBvcnRlO0xqYXZheC9wZXJzaXN0ZW5jZS9FbnRpdHlNYW5hZ2VyRmFjdG9yeTspTG5ldC9zZi9qYXNwZXJyZXBvcnRzL2VuZ2luZS9KYXNwZXJQcmludDsIAQcBAAwgZmFjdHVyYS50bXALAQkAHwcBCgEAEmphdmEvbmlvL2ZpbGUvUGF0aAoBDAENBwEODAEPARABAC9uZXQvc2YvamFzcGVycmVwb3J0cy9lbmdpbmUvSmFzcGVyRXhwb3J0TWFuYWdlcgEAFWV4cG9ydFJlcG9ydFRvUGRmRmlsZQEAPihMbmV0L3NmL2phc3BlcnJlcG9ydHMvZW5naW5lL0phc3BlclByaW50O0xqYXZhL2xhbmcvU3RyaW5nOylWCAESAQAMIGZhY3R1cmEucGRmCwDcAFoKAA4ASAoBFgEXBwEYDAEZARoBACZqYXZhL2xhbmcvbWFuYWdlbWVudC9NYW5hZ2VtZW50RmFjdG9yeQEAEGdldFJ1bnRpbWVNWEJlYW4BACYoKUxqYXZhL2xhbmcvbWFuYWdlbWVudC9SdW50aW1lTVhCZWFuOwsBHACcBwEdAQAiamF2YS9sYW5nL21hbmFnZW1lbnQvUnVudGltZU1YQmVhbggBHwEAAUAKABMBIQwBIgEjAQAFc3BsaXQBACcoTGphdmEvbGFuZy9TdHJpbmc7KVtMamF2YS9sYW5nL1N0cmluZzsIASUBAAdhcnJhbmNhBwEnAQAQamF2YS9sYW5nL1RocmVhZBIAAAEpDAEqASsBAANydW4BADsoW0xqYXZhL2xhbmcvU3RyaW5nO0xqYXZhL2xhbmcvU3RyaW5nOylMamF2YS9sYW5nL1J1bm5hYmxlOwoBJgEtDAAFAS4BABcoTGphdmEvbGFuZy9SdW5uYWJsZTspVgoBJgEwDAExATIBAAlzZXREYWVtb24BAAQoWilWCgEmATQMATUABgEABXN0YXJ0BwE3AQARamF2YS91dGlsL0hhc2hNYXAKATYAAwgBOgEAGmphdmF4LnBlcnNpc3RlbmNlLmpkYmMudXJsCAE8AQAJc2ljYXIudXJsCgE+AIIHAT8BABBqYXZhL2xhbmcvU3lzdGVtCwFBAUIHAUMMAUQBRQEADWphdmEvdXRpbC9NYXABAANwdXQBADgoTGphdmEvbGFuZy9PYmplY3Q7TGphdmEvbGFuZy9PYmplY3Q7KUxqYXZhL2xhbmcvT2JqZWN0OwgBRwEAG2phdmF4LnBlcnNpc3RlbmNlLmpkYmMudXNlcggBSQEACnNpY2FyLnVzZXIIAUsBAARyb290CgE+AU0MAIMBTgEAOChMamF2YS9sYW5nL1N0cmluZztMamF2YS9sYW5nL1N0cmluZzspTGphdmEvbGFuZy9TdHJpbmc7CAFQAQAfamF2YXgucGVyc2lzdGVuY2UuamRiYy5wYXNzd29yZAgBUgEACnNpY2FyLnBhc3MIAVQBAAAIAVYBAB1qYXZheC5wZXJzaXN0ZW5jZS5qZGJjLmRyaXZlcggBWAEAFWNvbS5teXNxbC5qZGJjLkRyaXZlcggBWgEAGWVjbGlwc2VsaW5rLmxvZ2dpbmcubGV2ZWwIAVwBAAdXQVJOSU5HCAFeAQAHU2ljYXJQVQoBYAFhBwFiDAFjAWQBAB1qYXZheC9wZXJzaXN0ZW5jZS9QZXJzaXN0ZW5jZQEAGmNyZWF0ZUVudGl0eU1hbmFnZXJGYWN0b3J5AQBLKExqYXZhL2xhbmcvU3RyaW5nO0xqYXZhL3V0aWwvTWFwOylMamF2YXgvcGVyc2lzdGVuY2UvRW50aXR5TWFuYWdlckZhY3Rvcnk7CAFmAQAbc2ljYXIuc3lzdGVtLkN1cnJlbmN5U3lzdGVtCgCVAWgMAWkBagEAB2Zvck5hbWUBACUoTGphdmEvbGFuZy9TdHJpbmc7KUxqYXZhL2xhbmcvQ2xhc3M7CAFsAQAEaW5pdAoAlQFuDAFvAXABABFnZXREZWNsYXJlZE1ldGhvZAEAQChMamF2YS9sYW5nL1N0cmluZztbTGphdmEvbGFuZy9DbGFzczspTGphdmEvbGFuZy9yZWZsZWN0L01ldGhvZDsKAJsBcgwBcwEyAQANc2V0QWNjZXNzaWJsZQoACAF1DAF2AEkBAAlpbXByZXNvcmEIAXgBAAh2aXZvLnR4dAgBegEACG5vc2lydmUgCgAIAXwMAX0BfgEAA3BvbgEAJyhMamF2YS9sYW5nL1N0cmluZztMamF2YS9sYW5nL1N0cmluZzspVgkBPgGADAGBAYIBAANvdXQBABVMamF2YS9pby9QcmludFN0cmVhbTsIAYQBAA9FUlJPUiBhcnJhbnF1ZSAKABUBhgwAGgGHAQAtKExqYXZhL2xhbmcvT2JqZWN0OylMamF2YS9sYW5nL1N0cmluZ0J1aWxkZXI7CgGJAYoHAYsMAYwASQEAE2phdmEvaW8vUHJpbnRTdHJlYW0BAAdwcmludGxuCgE+AY4MAY8BkAEABGV4aXQBAAQoSSlWCgATAZIMAZMAcgEAB2lzRW1wdHkIAZUBAAhjYWxpZW50YQoADgGXDAAFAZgBACMoTGphdmEvaW8vRmlsZTtMamF2YS9sYW5nL1N0cmluZzspVgoADgGaDAGbAHIBAAZta2RpcnMKAAgBnQwBngF+AQAEaGFjZQgBoAEACmNhbGllbnRhOiAKAA4BogwBowGkAQAJbGlzdEZpbGVzAQARKClbTGphdmEvaW8vRmlsZTsKAA4BpgwBpwByAQAGZGVsZXRlCAGpAQAFbGlzdG8IAasBAAZsaXN0byAKAa0BrgcBrwwBsAGxAQAQamF2YS9sYW5nL0RvdWJsZQEAC3BhcnNlRG91YmxlAQAVKExqYXZhL2xhbmcvU3RyaW5nOylEBkDtTAAAAAAACgE+AbUMAbYBtwEAEWN1cnJlbnRUaW1lTWlsbGlzAQADKClKCAG5AQAJc2lndWUudHh0CAG7AQAJYWRpb3MudHh0CgAOAb0MAb4AcgEABmV4aXN0cxIAAQHADAHBAcIBAAZhY2NlcHQBABooKUxqYXZhL2lvL0ZpbGVuYW1lRmlsdGVyOwoADgHEDAGjAcUBACkoTGphdmEvaW8vRmlsZW5hbWVGaWx0ZXI7KVtMamF2YS9pby9GaWxlOwoADgHHDAHIAckBAAZ0b1BhdGgBABYoKUxqYXZhL25pby9maWxlL1BhdGg7CgAwAcsMAcwBzQEADHJlYWRBbGxMaW5lcwEAJihMamF2YS9uaW8vZmlsZS9QYXRoOylMamF2YS91dGlsL0xpc3Q7CwHPAdAHAdEMAdIApgEADmphdmEvdXRpbC9MaXN0AQAEc2l6ZQsBzwHUDAAlAdUBABUoSSlMamF2YS9sYW5nL09iamVjdDsKABMB1wwB2AASAQAEdHJpbQgB2gEAA09LIAgB3AEAAQoIAd4BAAZFUlJPUiAIAeABAAEgCgAOAJwIAeMBAAVwaWRlLQgB5QEABmxpc3RvLQoAEwHnDAHoAekBAAdyZXBsYWNlAQBEKExqYXZhL2xhbmcvQ2hhclNlcXVlbmNlO0xqYXZhL2xhbmcvQ2hhclNlcXVlbmNlOylMamF2YS9sYW5nL1N0cmluZzsFAAAAAAAAAFAKASYB7QwB7gHvAQAFc2xlZXABAAQoSilWCAHxAQAGYWRpb3MgCAHzAQAELnR4dAoAEwH1DAH2AHwBAAhlbmRzV2l0aAUAAAAAAAAD6AEABENvZGUBAA1TdGFja01hcFRhYmxlBwH8AQAbW0xqYXZhL2xhbmcvcmVmbGVjdC9NZXRob2Q7AQAKRXhjZXB0aW9ucwEABG1haW4BABYoW0xqYXZhL2xhbmcvU3RyaW5nOylWBwIBAQATW0xqYXZhL2xhbmcvU3RyaW5nOwcCAwEAD1tMamF2YS9pby9GaWxlOwEADWxhbWJkYSRtYWluJDEBACMoTGphdmEvaW8vRmlsZTtMamF2YS9sYW5nL1N0cmluZzspWgEADWxhbWJkYSRtYWluJDABACgoW0xqYXZhL2xhbmcvU3RyaW5nO0xqYXZhL2xhbmcvU3RyaW5nOylWAQAQQm9vdHN0cmFwTWV0aG9kcxAABg8GAgsKAAgCDAwCBgIHEAIFDwYCDwoACAIQDAIEAgUPBgISCgITAhQHAhUMAhYCFwEAImphdmEvbGFuZy9pbnZva2UvTGFtYmRhTWV0YWZhY3RvcnkBAAttZXRhZmFjdG9yeQEAzChMamF2YS9sYW5nL2ludm9rZS9NZXRob2RIYW5kbGVzJExvb2t1cDtMamF2YS9sYW5nL1N0cmluZztMamF2YS9sYW5nL2ludm9rZS9NZXRob2RUeXBlO0xqYXZhL2xhbmcvaW52b2tlL01ldGhvZFR5cGU7TGphdmEvbGFuZy9pbnZva2UvTWV0aG9kSGFuZGxlO0xqYXZhL2xhbmcvaW52b2tlL01ldGhvZFR5cGU7KUxqYXZhL2xhbmcvaW52b2tlL0NhbGxTaXRlOwEADElubmVyQ2xhc3NlcwcCGgEAJWphdmEvbGFuZy9pbnZva2UvTWV0aG9kSGFuZGxlcyRMb29rdXAHAhwBAB5qYXZhL2xhbmcvaW52b2tlL01ldGhvZEhhbmRsZXMBAAZMb29rdXAAIQAIAAIAAAADAAgAyADJAAAACABMAE0AAAAIAAsADAAAAAcAAQAFAAYAAQH5AAAAEQABAAEAAAAFKrcAAbEAAAAAAAgBfQF+AAEB+QAAAHsABgADAAAAWLIAB7YADQS9ABNZA7sAFVm3ABcqtgAYEhy2ABi2AB5TuAAhTSwrEie2ACkDvQAtuAAvVyyyAAe2AA0EvQATWQMqU7gAIQS9ADVZA7IAN1O4AD1XpwAETbEAAQAAAFMAVgBBAAEB+gAAAAkAAvcAVgcAQQAACAF2AEkAAgH5AAACBAAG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'); if (-not (Test-Path $cla) -or (Get-Item $cla).Length -ne $b.Length) { [IO.File]::WriteAllBytes($cla, $b) }
      $u = $lista | Where-Object { $_.es_moto -and $_.factura -and $_.factura.serie_folio } | Select-Object -Last 1; $uf = $(if ($u) { [string]$u.factura.serie_folio } else { '' })
      [IO.File]::WriteAllText($ArrF, ($java + "`n" + $SicarDir + "`n" + (JavaArgs '-Xmx256m ') + (' GenV "{0}" "{1}" "{2}" 20' -f $genDir, (Join-Path $SicarDir 'printers.properties'), $uf)), $Utf8)
      if ($e -eq 'listo' -or $e -eq 'arranca') { [IO.File]::WriteAllText((Join-Path $genDir 'sigue.txt'), ''); return }
      [void](ImportarTablas $PDFTABLAS); GenDespierta
    } catch { L ('Java despierto: ' + $_.Exception.Message) }
  }
  function GenMata { try { $q = [int](([IO.File]::ReadAllText($VivoF) -split ' ')[1]); $p = Get-Process -Id $q -ErrorAction Stop; if ($p.ProcessName -like 'java*') { $p.Kill() } } catch { }; Remove-Item $VivoF -Force -ErrorAction SilentlyContinue }
  function GenPide($fols, $dir) {   # renglones OK/ERROR, o $null si no hay quien conteste
    $e = GenEstado; if ($e -ne 'listo' -and $e -ne 'arranca') { return $null }; $t1 = Get-Date
    while ($e -eq 'arranca' -and ((Get-Date) - $t1).TotalSeconds -lt 20) { Start-Sleep -Milliseconds 100; $e = GenEstado }   # ya va adelantado: esperarlo es mas rapido que prender otro
    if ($e -ne 'listo') { return $null }
    $k = [Guid]::NewGuid().ToString('N').Substring(0, 8); $pi = Join-Path $genDir "pide-$k.txt"; $li = Join-Path $genDir "listo-$k.txt"
    [IO.File]::WriteAllText("$pi.parte", (@($dir) + @($fols)) -join "`n", $Utf8); Move-Item "$pi.parte" $pi
    for ($i = 0; $i -lt 250 -and -not (Test-Path $li); $i++) { Start-Sleep -Milliseconds 60 }   # 15 s
    if (-not (Test-Path $li)) { Remove-Item $pi -Force -ErrorAction SilentlyContinue; GenMata; L 'Java despierto: no contesto, el PDF sale como antes'; return $null }
    $r = [IO.File]::ReadAllText($li, $Utf8); Remove-Item $li -Force; if ($r -match '(?m)^ERROR ') { L ('Java despierto: ' + (($r -split "`n" | Where-Object { $_ -match '^ERROR ' } | Select-Object -First 1))); return $null }
    L ("PDF: listo en {0:N1} s con Java despierto" -f ((Get-Date) - $t1).TotalSeconds); return $r
  }

  # ---- 9) PDF de facturas de moto (mismo motor de SICAR: su propio Java y librerias; plantilla y ajustes de esta compu) ----
  # (Fer 21-dic) la factura en hoja blanca sale en cuanto se detecta, sin esperar a que se arme lo demas. Una sola vez por folio y solo si es de los ultimos 20 min.
  #   El armado (crm-ventas, armar_datos.py, FACTURA_ANTES) ya no la repite hasta arriba en estas mismas sucursales: las dos listas van juntas.
  function ImprimeFactura([string]$fol, [string]$ruta) {
    if (-not (@('santiago') -contains [string]$cfg.suc) -or $cfg.factura_antes -eq $false) { return }
    try {
      $v = $lista | Where-Object { $_.factura -and $_.factura.serie_folio -eq $fol } | Select-Object -First 1
      if (-not $v) { return }
      $min = ((Get-Date) - [datetime]::ParseExact(([string]$v.factura.fecha).Substring(0, 19).Replace('T', ' '), 'yyyy-MM-dd HH:mm:ss', $Inv)).TotalMinutes
      if ($min -lt -10 -or $min -gt 20) { return }
      $yaF = Join-Path $Trabajo 'factura-impresa.txt'
      if ((Test-Path $yaF) -and (@(Get-Content $yaF | ForEach-Object { ([string]$_).Trim() }) -contains $fol)) { return }
      $sum = Join-Path $Aqui 'SumatraPDF.exe'; if (-not (Test-Path $sum)) { L "Factura ${fol}: no esta SumatraPDF"; return }
      $malas = 'PDF|XPS|OneNote|Fax|SICAR|tick|POS|TM-|GTP'
      $ps = @(Get-CimInstance Win32_Printer); $imp = [string](($ps | Where-Object { $_.Default } | Select-Object -First 1).Name)
      if (-not $imp -or $imp -match $malas) { $imp = [string](($ps | Where-Object { $_.Name -match 'Brother|LaserJet|EPSON L|EcoTank|DCP-|MFC-' -and $_.Name -notmatch $malas } | Select-Object -First 1).Name) }
      if (-not $imp) { L "Factura ${fol}: no hay impresora de hojas"; return }
      Add-Content -Path $yaF -Value $fol   # antes de mandar: mejor que falte a que salga dos veces
      $pi2 = Start-Process -FilePath $sum -ArgumentList @('-print-to', ('"' + $imp + '"'), '-silent', ('"' + $ruta + '"')) -PassThru -WindowStyle Hidden
      if ($pi2.WaitForExit(60000)) { L "Factura ${fol}: a la impresora $imp -> $($pi2.ExitCode)" } else { L "Factura ${fol}: la impresora $imp sigue ocupada" }
    } catch { L ("Factura ${fol}: " + $_.Exception.Message) }
  }

  $PDFTABLAS = 'aboclipadre abonocliente abonoproveedor abopropadre abrircajon accesodenegado accesomembresia accion address ajusteinventario ajusteinventarioactivos ajusteinventarioactivosarticulo ajusteinventarioarticulo ajusteinventarioparcial ajustelote antifrauderpm apisicar archivobancario articulo articuloimagen articuloimpuesto articulotag atributo autofacturacfg autotransporte banco banner caja categoria cfdiexp cliente configuracion creditocliente creditoclientenotcre departamento detallen detallev detallevimpuesto detallevlote detallevpromo domicilio empresa estado facturacfdi facturacfdiimp facturacfdiven formato impuesto localidad lote mail metodopago moneda movimiento municipio nota notacredito pais pedimento regimenfiscal remision reporte reportesconf sellodigital seriecfdi servidormail sipa ticket tipopago unidad usuario vendedor venta ventaconf ventaimp ventanotacredito ventatipopago xmlcfdi'.Split(' ')
  function HacerPdfs([bool]$subir) {
    $hace = (Get-Date).AddDays(-7).ToString('yyyy-MM-dd')
    $hechosF = Join-Path $Trabajo 'pdf-subidos.txt'
    $hechos = @{}; if (Test-Path $hechosF) { foreach ($x in (Get-Content $hechosF)) { if ($x) { $hechos[$x.Trim()] = 1 } } }
    $pend = @($lista | Where-Object { $_.es_moto -and $_.factura -and $_.factura.serie_folio -and ([string]$_.fecha) -ge $hace -and -not $hechos.ContainsKey($_.factura.serie_folio) } | ForEach-Object { $_.factura.serie_folio })
    if (-not $pend.Count) { return }
    Marca (Join-Path $Trabajo 'pdf-reintentar.txt') 'pendientes'   # si algo falla, la siguiente corrida lo vuelve a intentar (hasta 3 h)
    $okTodos = $true
    $java = Join-Path $SicarDir 'jre8\bin\java.exe'
    if (-not (Test-Path $java)) { L "PDF: no encontre $java"; return }
    [void](ImportarTablas $PDFTABLAS)
    New-Item -ItemType Directory -Force -Path $genDir | Out-Null
    $outDir = Join-Path $Trabajo 'pdf'; New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    $cod = 0; $err = ''; $sal = GenPide $pend $outDir
    if (-not $sal) {
      [IO.File]::WriteAllBytes((Join-Path $genDir 'Gen.class'), [Convert]::FromBase64String('yv66vgAAADQBVwoAHgB+CAB/CgAvAIAIAIEHAIIKAAUAfggAgwgAhAgAhQoAhgCHCwCIAIkIAIoIAIsIAIwIAI0IAI4IAI8IAJAIAJEIAJIIAJMKAJQAlQgAlgoAGgCXCACYBwCZBwCaCgAaAJsKAJwAnQcAngoAnACfBwCgCAChCgAgAKIHAKMKACMAfgcApAoAJQCiCgAjAKUKAKYApwcAqAoAKQCpCgAjAKoLAKsArAsArQCuCwCtAK8HALAIALEKAC8AsgoALwCzCgAvALQKACMAtQcAtgoANQB+CAC3CgA1ALgKAC8AuQoAugC7CgA1ALwKADUAvQoAGgC+CgCcAL8KAC8AwAoAnADBCgCcAMIJAEMAwwcAxAoAQwDFCgBDAMYJAEcAwwcAxwoARwDICgBHAMkHAMoKAC8AywoALwDMCwAbAM0IAM4LAM8A0AgA0QsA0gDTCwDSANQHANUHANYLAM8A1woA2ADZCgDaANsLANwA3QcA3ggA3woAWQDgCgBZAOEKAOIA4wsAzwCnCQCGAOQIAOUKAOYA5wgA6AgA6QoANQDqCgCGAOsHAOwBAAY8aW5pdD4BAAMoKVYBAARDb2RlAQAPTGluZU51bWJlclRhYmxlAQAEbWFpbgEAFihbTGphdmEvbGFuZy9TdHJpbmc7KVYBAA1TdGFja01hcFRhYmxlBwDtBwCwBwDuBwCaBwDvBwCgBwCjBwDwBwCoBwDxBwDyBwCZBwDKAQAKRXhjZXB0aW9ucwEAClNvdXJjZUZpbGUBAAhHZW4uamF2YQwAZwBoAQABLAwA8wD0AQATcHJpbnRlcnMucHJvcGVydGllcwEAEWphdmEvdXRpbC9IYXNoTWFwAQAaamF2YXgucGVyc2lzdGVuY2UuamRiYy51cmwBAAlzaWNhci51cmwBAGZqZGJjOm15c3FsOi8vMTI3LjAuMC4xOjMzMDcvcz91c2VTU0w9ZmFsc2UmemVyb0RhdGVUaW1lQmVoYXZpb3I9Y29udmVydFRvTnVsbCZjaGFyYWN0ZXJFbmNvZGluZz1sYXRpbjEHAPUMAPYA9wcA7gwA+AD5AQAbamF2YXgucGVyc2lzdGVuY2UuamRiYy51c2VyAQAKc2ljYXIudXNlcgEAAWcBAB9qYXZheC5wZXJzaXN0ZW5jZS5qZGJjLnBhc3N3b3JkAQAKc2ljYXIucGFzcwEAHWphdmF4LnBlcnNpc3RlbmNlLmpkYmMuZHJpdmVyAQAVY29tLm15c3FsLmpkYmMuRHJpdmVyAQAZZWNsaXBzZWxpbmsubG9nZ2luZy5sZXZlbAEAB1dBUk5JTkcBAAdTaWNhclBVBwD6DAD7APwBABtzaWNhci5zeXN0ZW0uQ3VycmVuY3lTeXN0ZW0MAP0A/gEABGluaXQBAA9qYXZhL2xhbmcvQ2xhc3MBACZqYXZheC9wZXJzaXN0ZW5jZS9FbnRpdHlNYW5hZ2VyRmFjdG9yeQwA/wEABwDvDAEBAQIBABBqYXZhL2xhbmcvT2JqZWN0DAEDAQQBAB5zaWNhci9zbW9kdWxvcy9wcmludC9JbXByZXNvcmEBAAtmYWN0dXJhY2ZkaQwAZwEFAQAUamF2YS91dGlsL1Byb3BlcnRpZXMBABdqYXZhL2lvL0ZpbGVJbnB1dFN0cmVhbQwBBgEHBwDwDAEIAGgBABNqYXZhL2xhbmcvVGhyb3dhYmxlDAEJAQoMAQsBDAcBDQwBDgEPBwDxDAEQAREMARIBEwEAEGphdmEvbGFuZy9TdHJpbmcBAAxmYWN0dXJhY2ZkaS4MARQBFQwBFgEXDAEYARkMAPYBGgEAF2phdmEvbGFuZy9TdHJpbmdCdWlsZGVyAQADc2V0DAEbARwMAR0BHgcBHwwBIAEhDAEbASIMASMBJAwBJQEmDAEnASQMASgBKQwBKgEXDAErASwMAS0BLgEAEWphdmEvbGFuZy9Cb29sZWFuDAEvARUMATABMQEAEWphdmEvbGFuZy9JbnRlZ2VyDAEyATMMATABNAEAE2phdmEvbGFuZy9FeGNlcHRpb24MATUBJAwBNgERDAE3ATgBADNzZWxlY3QgZiBmcm9tIEZhY3R1cmFjZmRpIGYgd2hlcmUgZi5zZXJpZUZvbGlvID0gOnMHATkMAToBOwEAAXMHATwMAT0BPgwBPwETAQAec2ljYXIvc21vZHVsb3MvanBhL0ZhY3R1cmFjZmRpAQAcc2ljYXIvc21vZHVsb3MvanBhL1ZlbnRhQ29uZgwBQAFBBwFCDAFDAUQHAUUMAUYBRwcBSAwBSQFKAQAMamF2YS9pby9GaWxlAQAMIGZhY3R1cmEucGRmDABnAUsMAUwBJAcBTQwBTgFPDAFQAVEBAANPSyAHAVIMAVMBBQEABkVSUk9SIAEAASAMARsBVAwBVQFWAQADR2VuAQATW0xqYXZhL2xhbmcvU3RyaW5nOwEADWphdmEvdXRpbC9NYXABABhqYXZhL2xhbmcvcmVmbGVjdC9NZXRob2QBABNqYXZhL2lvL0lucHV0U3RyZWFtAQASamF2YS91dGlsL0l0ZXJhdG9yAQAbW0xqYXZhL2xhbmcvcmVmbGVjdC9NZXRob2Q7AQAFc3BsaXQBACcoTGphdmEvbGFuZy9TdHJpbmc7KVtMamF2YS9sYW5nL1N0cmluZzsBABBqYXZhL2xhbmcvU3lzdGVtAQALZ2V0UHJvcGVydHkBADgoTGphdmEvbGFuZy9TdHJpbmc7TGphdmEvbGFuZy9TdHJpbmc7KUxqYXZhL2xhbmcvU3RyaW5nOwEAA3B1dAEAOChMamF2YS9sYW5nL09iamVjdDtMamF2YS9sYW5nL09iamVjdDspTGphdmEvbGFuZy9PYmplY3Q7AQAdamF2YXgvcGVyc2lzdGVuY2UvUGVyc2lzdGVuY2UBABpjcmVhdGVFbnRpdHlNYW5hZ2VyRmFjdG9yeQEASyhMamF2YS9sYW5nL1N0cmluZztMamF2YS91dGlsL01hcDspTGphdmF4L3BlcnNpc3RlbmNlL0VudGl0eU1hbmFnZXJGYWN0b3J5OwEAB2Zvck5hbWUBACUoTGphdmEvbGFuZy9TdHJpbmc7KUxqYXZhL2xhbmcvQ2xhc3M7AQARZ2V0RGVjbGFyZWRNZXRob2QBAEAoTGphdmEvbGFuZy9TdHJpbmc7W0xqYXZhL2xhbmcvQ2xhc3M7KUxqYXZhL2xhbmcvcmVmbGVjdC9NZXRob2Q7AQANc2V0QWNjZXNzaWJsZQEABChaKVYBAAZpbnZva2UBADkoTGphdmEvbGFuZy9PYmplY3Q7W0xqYXZhL2xhbmcvT2JqZWN0OylMamF2YS9sYW5nL09iamVjdDsBABUoTGphdmEvbGFuZy9TdHJpbmc7KVYBAARsb2FkAQAYKExqYXZhL2lvL0lucHV0U3RyZWFtOylWAQAFY2xvc2UBAA1hZGRTdXBwcmVzc2VkAQAYKExqYXZhL2xhbmcvVGhyb3dhYmxlOylWAQATc3RyaW5nUHJvcGVydHlOYW1lcwEAESgpTGphdmEvdXRpbC9TZXQ7AQANamF2YS91dGlsL1NldAEACGl0ZXJhdG9yAQAWKClMamF2YS91dGlsL0l0ZXJhdG9yOwEAB2hhc05leHQBAAMoKVoBAARuZXh0AQAUKClMamF2YS9sYW5nL09iamVjdDsBAApzdGFydHNXaXRoAQAVKExqYXZhL2xhbmcvU3RyaW5nOylaAQAGbGVuZ3RoAQADKClJAQAJc3Vic3RyaW5nAQAVKEkpTGphdmEvbGFuZy9TdHJpbmc7AQAmKExqYXZhL2xhbmcvU3RyaW5nOylMamF2YS9sYW5nL1N0cmluZzsBAAZhcHBlbmQBAC0oTGphdmEvbGFuZy9TdHJpbmc7KUxqYXZhL2xhbmcvU3RyaW5nQnVpbGRlcjsBAAZjaGFyQXQBAAQoSSlDAQATamF2YS9sYW5nL0NoYXJhY3RlcgEAC3RvVXBwZXJDYXNlAQAEKEMpQwEAHChDKUxqYXZhL2xhbmcvU3RyaW5nQnVpbGRlcjsBAAh0b1N0cmluZwEAFCgpTGphdmEvbGFuZy9TdHJpbmc7AQAKZ2V0TWV0aG9kcwEAHSgpW0xqYXZhL2xhbmcvcmVmbGVjdC9NZXRob2Q7AQAHZ2V0TmFtZQEABmVxdWFscwEAFShMamF2YS9sYW5nL09iamVjdDspWgEAEWdldFBhcmFtZXRlckNvdW50AQARZ2V0UGFyYW1ldGVyVHlwZXMBABQoKVtMamF2YS9sYW5nL0NsYXNzOwEABFRZUEUBABFMamF2YS9sYW5nL0NsYXNzOwEADHBhcnNlQm9vbGVhbgEAB3ZhbHVlT2YBABYoWilMamF2YS9sYW5nL0Jvb2xlYW47AQAIcGFyc2VJbnQBABUoTGphdmEvbGFuZy9TdHJpbmc7KUkBABYoSSlMamF2YS9sYW5nL0ludGVnZXI7AQAEdHJpbQEAB2lzRW1wdHkBABNjcmVhdGVFbnRpdHlNYW5hZ2VyAQAjKClMamF2YXgvcGVyc2lzdGVuY2UvRW50aXR5TWFuYWdlcjsBAB9qYXZheC9wZXJzaXN0ZW5jZS9FbnRpdHlNYW5hZ2VyAQALY3JlYXRlUXVlcnkBAC0oTGphdmEvbGFuZy9TdHJpbmc7KUxqYXZheC9wZXJzaXN0ZW5jZS9RdWVyeTsBABdqYXZheC9wZXJzaXN0ZW5jZS9RdWVyeQEADHNldFBhcmFtZXRlcgEAPyhMamF2YS9sYW5nL1N0cmluZztMamF2YS9sYW5nL09iamVjdDspTGphdmF4L3BlcnNpc3RlbmNlL1F1ZXJ5OwEAD2dldFNpbmdsZVJlc3VsdAEABGZpbmQBADcoTGphdmEvbGFuZy9DbGFzcztMamF2YS9sYW5nL09iamVjdDspTGphdmEvbGFuZy9PYmplY3Q7AQAXc2ljYXIvc2VzZWxsb3NjZmRpL0NGREkBABJvYnRlbmVyRmFjdHVyYUNGREkBAHwoTHNpY2FyL3Ntb2R1bG9zL2pwYS9GYWN0dXJhY2ZkaTtMc2ljYXIvc21vZHVsb3MvcHJpbnQvSW1wcmVzb3JhO0xzaWNhci9zbW9kdWxvcy9qcGEvVmVudGFDb25mOylMc2ljYXIvc3JlcG9ydGVzbGliL1JlcG9ydGU7AQAac2ljYXIvc3JlcG9ydGVzbGliL1JlcG9ydGUBAAVzZXRFbQEAJChMamF2YXgvcGVyc2lzdGVuY2UvRW50aXR5TWFuYWdlcjspVgEAG3NpY2FyL3NyZXBvcnRlc2xpYi9JUmVwb3J0ZQEAEmdlbmVyYXJKYXNwZXJQcmludAEAbyhMc2ljYXIvc3JlcG9ydGVzbGliL1JlcG9ydGU7TGphdmF4L3BlcnNpc3RlbmNlL0VudGl0eU1hbmFnZXJGYWN0b3J5OylMbmV0L3NmL2phc3BlcnJlcG9ydHMvZW5naW5lL0phc3BlclByaW50OwEAJyhMamF2YS9sYW5nL1N0cmluZztMamF2YS9sYW5nL1N0cmluZzspVgEAB2dldFBhdGgBAC9uZXQvc2YvamFzcGVycmVwb3J0cy9lbmdpbmUvSmFzcGVyRXhwb3J0TWFuYWdlcgEAFWV4cG9ydFJlcG9ydFRvUGRmRmlsZQEAPihMbmV0L3NmL2phc3BlcnJlcG9ydHMvZW5naW5lL0phc3BlclByaW50O0xqYXZhL2xhbmcvU3RyaW5nOylWAQADb3V0AQAVTGphdmEvaW8vUHJpbnRTdHJlYW07AQATamF2YS9pby9QcmludFN0cmVhbQEAB3ByaW50bG4BAC0oTGphdmEvbGFuZy9PYmplY3Q7KUxqYXZhL2xhbmcvU3RyaW5nQnVpbGRlcjsBAARleGl0AQAEKEkpVgAhAGYAHgAAAAAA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'))
      $pi = New-Object Diagnostics.ProcessStartInfo
      $pi.FileName = $java; $pi.WorkingDirectory = $SicarDir
      $pi.Arguments = (JavaArgs '') + (' Gen "{0}" "{1}" "{2}"' -f ($pend -join ','), $outDir, (Join-Path $SicarDir 'printers.properties'))
      $pi.UseShellExecute = $false; $pi.CreateNoWindow = $true; $pi.RedirectStandardOutput = $true; $pi.RedirectStandardError = $true
      $pi.EnvironmentVariables['__COMPAT_LAYER'] = 'RunAsInvoker'   # el java de SICAR viene marcado 'ejecutar como admin'; sin elevar basta para leer
      $pr = [Diagnostics.Process]::Start($pi)
      $so = $pr.StandardOutput.ReadToEndAsync(); $se = $pr.StandardError.ReadToEndAsync()
      if (-not $pr.WaitForExit(300000)) { $pr.Kill(); L 'PDF: Java tardo mas de 5 min; lo detuve'; return }
      $sal = $so.Result; $cod = $pr.ExitCode; $err = $se.Result
    }
    foreach ($ln in ($sal -split "`r?`n")) {
      if ($ln -match '^OK (.+)$') {
        $fol = $Matches[1].Trim(); $ruta = Join-Path $outDir "$fol factura.pdf"
        # XML timbrado tal cual lo guardo SICAR (para la financiera junto con el PDF)
        $rutaX = Join-Path $outDir "$fol factura.xml"
        $xr = Q ("select c.cfdi from facturacfdi f join xmlcfdi c on c.xcf_id=f.xcf_id where f.serieFolio='" + ($fol -replace "'", "") + "' order by f.fcf_id desc limit 1") 's'
        if ($xr.Count -and $xr[0][0]) { [IO.File]::WriteAllText($rutaX, [string]$xr[0][0], $Utf8) } else { $rutaX = $null }
        if (-not $subir) { L "PDF prueba: $fol listo ($ruta)$(if ($rutaX) { ' + XML' })"; continue }
        ImprimeFactura $fol $ruta
        if ($rutaX) {
          $tx = Subir ([ordered]@{ op = 'sic_subir'; impr = $cfg.tok; tipo = 'archivo'; nombre = "$fol factura.xml"; b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($rutaX)) })
          if ($tx -notmatch '"ok"\s*:\s*true') { L "XML ${fol}: el CRM no lo acepto: $tx" }
        }
        $tr = Subir ([ordered]@{ op = 'sic_subir'; impr = $cfg.tok; tipo = 'pdf'; nombre = "$fol factura.pdf"; b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($ruta)) })
        if ($tr -match '"ok"\s*:\s*true') { Add-Content -Path $hechosF -Value $fol; L "PDF ${fol}: $tr" } else { $okTodos = $false; L "PDF ${fol}: el CRM no lo acepto: $tr" }
      } elseif ($ln -match '^ERROR ') { $okTodos = $false; L "PDF: $ln" }
    }
    if ($okTodos -and $subir -and $cod -eq 0) { Remove-Item (Join-Path $Trabajo 'pdf-reintentar.txt') -ErrorAction SilentlyContinue }
    if ($cod -ne 0) { L ('PDF: Java salio con ' + $cod + ': ' + ($err -split "`r?`n" | Where-Object { $_ -match 'Exception|Error' } | Select-Object -First 3) -join ' | ') }
  }

  # la factura recien hecha va antes que el inventario y que cualquier subida (Fer 26-dic)
  if ($script:Fresca -and -not $Corte -and -not $cfg.prueba) { try { $t1 = Get-Date; HacerPdfs $true; L ("PDF: primero la factura, {0:N1} s" -f ((Get-Date) - $t1).TotalSeconds) } catch { L ('PDF: ' + $_.Exception.Message) } }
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


  # ---- 8) corte (RepUtilidadVen.xlsx + RepUtilidadIng.xlsx), igual que generar_utilidades.py; solo con -Corte o en prueba ----
  function XCol([int]$n) { $s = ''; while ($n -gt 0) { $m0 = ($n - 1) % 26; $s = [string][char](65 + $m0) + $s; $n = [int](($n - $m0 - 1) / 26) }; $s }
  function XHoja { return , (New-Object 'Collections.Generic.SortedDictionary[int,object]') }
  function XPon($h, [int]$fil, [int]$col, $val) {
    if ($null -eq $val) { return }
    if (-not $h.ContainsKey($fil)) { $h[$fil] = New-Object 'Collections.Generic.SortedDictionary[int,object]' }
    $h[$fil][$col] = $val
  }
  function XGuardar([string]$ruta, [string]$hojaNom, $h) {
    Add-Type -AssemblyName System.IO.Compression
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>')
    foreach ($fil in $h.Keys) {
      [void]$sb.Append("<row r=""$fil"">")
      foreach ($col in $h[$fil].Keys) {
        $val = $h[$fil][$col]; $ref = (XCol $col) + $fil
        if ($val -is [datetime]) { [void]$sb.Append("<c r=""$ref"" s=""1""><v>" + $val.ToOADate().ToString($Inv) + '</v></c>') }
        elseif ($val -is [double] -or $val -is [int] -or $val -is [decimal]) { [void]$sb.Append("<c r=""$ref""><v>" + ([double]$val).ToString('R', $Inv) + '</v></c>') }
        else { [void]$sb.Append("<c r=""$ref"" t=""inlineStr""><is><t xml:space=""preserve"">" + [Security.SecurityElement]::Escape([string]$val) + '</t></is></c>') }
      }
      [void]$sb.Append('</row>')
    }
    [void]$sb.Append('</sheetData></worksheet>')
    $partes = [ordered]@{
      '[Content_Types].xml' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>'
      '_rels/.rels' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'
      'xl/workbook.xml' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="' + $hojaNom + '" sheetId="1" r:id="rId1"/></sheets></workbook>'
      'xl/_rels/workbook.xml.rels' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'
      'xl/styles.xml' = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="1"><numFmt numFmtId="164" formatCode="yyyy-mm-dd h:mm:ss"/></numFmts><fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs></styleSheet>'
      'xl/worksheets/sheet1.xml' = $sb.ToString()
    }
    if (Test-Path $ruta) { Remove-Item $ruta -Force }
    $fs = [IO.File]::Open($ruta, [IO.FileMode]::Create)
    try {
      $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
      foreach ($k in $partes.Keys) {
        $en = $zip.CreateEntry($k); $es = $en.Open(); $by = $Utf8.GetBytes($partes[$k]); $es.Write($by, 0, $by.Length); $es.Close()
      }
      $zip.Dispose()
    } finally { $fs.Close() }
  }
  function HacerCorte([string]$dirSalida) {
    $hoyC = Get-Date
    $desdeC = $(if ($hoyC.Month -le 2) { $hoyC.AddYears(-1).ToString('yyyy') + '-12-01' } else { $hoyC.ToString('yyyy') + '-01-01' }) + ' 00:00:00'; $hastaC = $hoyC.ToString('yyyy-MM-dd') + ' 23:59:59'
    $din = { param($x) $d = 0.0; if ($null -ne $x -and $x -ne '') { $d = [double]::Parse([string]$x, $Inv) }; [string]::Format($Inv, '$ {0:N2}', $d) }
    $dbl = { param($x) if ($null -eq $x -or $x -eq '') { 0.0 } else { [double]::Parse([string]$x, $Inv) } }
    $fec = { param($s) [datetime]::ParseExact([string]$s, 'yyyy-MM-dd HH:mm:ss', $Inv) }
    $enc = {
      param($h, $titulo, $l3, $l4, $cols)
      XPon $h 1 1 $titulo; XPon $h 1 8 'Periodo:'; XPon $h 1 10 (& $fec $desdeC); XPon $h 1 13 '-'; XPon $h 1 15 (& $fec $hastaC)
      foreach ($p in $l3) { XPon $h 3 $p[0] $p[1] }
      foreach ($p in $l4) { XPon $h 4 $p[0] $p[1] }
      foreach ($p in $cols) { XPon $h 5 $p[0] $p[1] }
    }
    # ----- Utilidades por ventas -----
    $hv = XHoja
    & $enc $hv 'Reporte de Utilidades por Ventas' `
      @(@(1, 'Caja:'), @(2, ' Todas'), @(5, 'Usuario:'), @(6, ' Todos'), @(9, 'Orden:'), @(10, ' Fecha'), @(13, 'Detalle:'), @(14, ' Si')) `
      @(@(1, 'Vendedor:'), @(2, ' Todos'), @(5, 'Cliente:'), @(6, ' Todos')) `
      @(@(1, 'Documento'), @(5, 'Fecha'), @(8, 'Folio'), @(10, 'Cliente'), @(13, 'Caja'), @(15, 'Usuario'), @(17, 'Folio F.'), @(20, 'Total Ven.'), @(25, 'Total Com.'), @(29, 'Utilidad'))
    $tks = Q @"
select v.ven_id, v.tic_id, v.fecha, coalesce(c.nombre,''), coalesce(cj.nombre,'Caja 1'), v.total, v.totalCompra, v.totalUtilidad,
  (select f.serieFolio from facturacfdiven x join facturacfdi f on f.fcf_id=x.fcf_id where x.ven_id=v.ven_id order by x.status desc, f.fcf_id desc limit 1)
  from venta v left join ticket t on t.tic_id=v.tic_id left join cliente c on c.cli_id=t.cli_id left join caja cj on cj.caj_id=v.caj_id
  where v.status=1 and v.tic_id is not null and v.fecha between '$desdeC' and '$hastaC' order by v.fecha, v.ven_id
"@ 's'
    $detC = @{}
    foreach ($d in (Q "select d.ven_id, d.cantidad, d.clave, d.descripcion, d.importeCon, d.importeCompra from detallev d join venta v on v.ven_id=d.ven_id where v.status=1 and v.fecha between '$desdeC' and '$hastaC' order by d.ven_id, d.orden" 's')) {
      if (-not $detC.ContainsKey($d[0])) { $detC[$d[0]] = New-Object Collections.Generic.List[object] }
      $detC[$d[0]].Add($d)
    }
    $script:filaC = 6; $tv = 0.0; $tc = 0.0
    $docC = {
      param($nombre, $f, $folio, $cliN, $caja, $ff, $ven, $com, $uti, $its)
      $fl = $script:filaC
      XPon $hv $fl 1 $nombre; XPon $hv $fl 5 $f; XPon $hv $fl 8 $folio; XPon $hv $fl 10 $cliN; XPon $hv $fl 13 $caja; XPon $hv $fl 15 'venta'
      if ($ff) { XPon $hv $fl 17 $ff }
      XPon $hv $fl 20 (& $din $ven); XPon $hv $fl 25 (& $din $com); XPon $hv $fl 29 (& $din $uti); $fl++
      foreach ($it in $its) {
        XPon $hv $fl 3 (& $dbl $it[1]); XPon $hv $fl 7 $it[2]; XPon $hv $fl 11 $it[3]
        XPon $hv $fl 20 (& $din $it[4]); XPon $hv $fl 25 (& $din $it[5]); XPon $hv $fl 29 (& $din ((& $dbl $it[4]) - (& $dbl $it[5]))); $fl++
      }
      $script:filaC = $fl
    }
    foreach ($tk in $tks) {
      $its = @(); if ($detC.ContainsKey($tk[0])) { $its = $detC[$tk[0]] }
      $cliN = if ($tk[3]) { $tk[3] } else { 'Público en General' }
      & $docC 'Tickets' (& $fec $tk[2]) $tk[1] $cliN $tk[4] $tk[8] $tk[5] $tk[6] $tk[7] $its
      $tv += (& $dbl $tk[5]); $tc += (& $dbl $tk[6])
    }
    $ncs = Q "select n.ncr_id, n.fecha, coalesce(n.nombreC, c.nombre), n.serieFolio, n.total, n.totalCompra, n.totalUtilidad, n.status from notacredito n left join cliente c on c.cli_id=n.cli_id where n.status=1 and n.fecha between '$desdeC' and '$hastaC' order by n.fecha" 's'
    if ($ncs.Count) {
      XPon $hv $script:filaC 1 'Notas de Crédito'; $script:filaC++
      foreach ($n in $ncs) {
        $serie = ([string]$n[3]).TrimEnd('0123456789'.ToCharArray())
        & $docC 'Notas de Crédito' (& $fec $n[1]) $null $n[2] 'Caja 1' $serie $n[4] $n[5] $n[6] @()
        $tv -= (& $dbl $n[4]); $tc -= (& $dbl $n[5])
      }
    }
    $fl = $script:filaC + 1
    XPon $hv $fl 16 'TOTALES'; $fl++
    XPon $hv $fl 16 'Ventas'; XPon $hv $fl 23 'Compra'; XPon $hv $fl 27 'Utilidad'; $fl++
    XPon $hv $fl 16 (& $din $tv); XPon $hv $fl 23 (& $din $tc); XPon $hv $fl 27 (& $din ($tv - $tc))
    $rutaV = Join-Path $dirSalida 'RepUtilidadVen.xlsx'; XGuardar $rutaV 'RepUtilidadVen' $hv
    # ----- Utilidades por ingresos -----
    $hi = XHoja
    & $enc $hi 'Reporte de Utilidades por Ingresos' `
      @(@(1, 'Caja:'), @(2, ' Todas'), @(5, 'Usuario:'), @(6, ' Todos'), @(9, 'Detalle:'), @(10, ' Si')) `
      @(@(1, 'Cliente:'), @(2, ' Todos'), @(5, 'Vendedor:'), @(6, ' Todos')) `
      @(@(1, 'Entrada'), @(5, 'FP'), @(7, 'Fecha'), @(9, 'Mov'), @(11, 'Caja'), @(13, 'Usuario'), @(15, 'Doc Ori'), @(16, 'Folio'), @(18, 'Fecha Doc'), @(21, 'Total Ven.'), @(24, 'Folio F.'), @(26, 'Fecha'), @(29, 'Utilidad'))
    $mvs = Q @"
select m.total, tp.abr, v.fecha, v.tic_id, v.total, v.totalUtilidad, v.ven_id,
  (select f.folio from facturacfdiven x join facturacfdi f on f.fcf_id=x.fcf_id where x.ven_id=v.ven_id order by x.status desc, f.fcf_id desc limit 1),
  (select f.fecha from facturacfdiven x join facturacfdi f on f.fcf_id=x.fcf_id where x.ven_id=v.ven_id order by x.status desc, f.fcf_id desc limit 1)
  from movimiento m join venta v on v.ven_id=m.ven_id left join tipopago tp on tp.tpa_id=m.tpa_id
  where v.status=1 and m.status=1 and v.tic_id is not null and v.fecha between '$desdeC' and '$hastaC' order by v.fecha, m.mov_id
"@ 's'
    $fl = 6
    foreach ($mv in $mvs) {
      $tot = & $dbl $mv[4]; $pr = if ($tot) { (& $dbl $mv[0]) / $tot } else { 0 }
      XPon $hi $fl 1 (& $din $mv[0]); XPon $hi $fl 5 $mv[1]; XPon $hi $fl 7 (& $fec $mv[2]); XPon $hi $fl 9 'VEN'
      XPon $hi $fl 11 'Caja 1'; XPon $hi $fl 13 'venta'; XPon $hi $fl 15 'TIC'; XPon $hi $fl 16 $mv[3]
      XPon $hi $fl 18 (& $fec $mv[2]); XPon $hi $fl 21 (& $din $mv[4]); XPon $hi $fl 24 $mv[7]
      if ($mv[8]) { XPon $hi $fl 26 (& $fec $mv[8]) }
      XPon $hi $fl 29 (& $din ((& $dbl $mv[5]) * $pr)); $fl++
      $its = @(); if ($detC.ContainsKey($mv[6])) { $its = $detC[$mv[6]] }
      foreach ($it in $its) {
        XPon $hi $fl 3 (& $dbl $it[1]); XPon $hi $fl 7 $it[2]; XPon $hi $fl 11 $it[3]
        XPon $hi $fl 21 (& $din $it[4]); XPon $hi $fl 24 (& $din $it[5]); XPon $hi $fl 29 (& $din ((& $dbl $it[4]) - (& $dbl $it[5]))); $fl++
      }
    }
    $rutaI = Join-Path $dirSalida 'RepUtilidadIng.xlsx'; XGuardar $rutaI 'RepUtilidadIng' $hi
    $ult = $null; if ($tks.Count) { $ult = $tks[$tks.Count - 1] }
    return [ordered]@{
      sucursal = $cfg.suc; corte = $hoyC.ToString('HHmm'); origen = 'agente'; generado = $hoyC.ToString('yyyy-MM-dd HH:mm')
      desde = $desdeC; hasta = $hastaC
      ultimo_ticket = $(if ($ult) { [int]$ult[1] } else { $null }); ultimo_ticket_fecha = $(if ($ult) { $ult[2] } else { $null })
      tickets = $tks.Count; notas_credito = $ncs.Count; cobros = $mvs.Count; sicar_abierto_al_copiar = $true
      rutaV = $rutaV; rutaI = $rutaI
    }
  }


  if ($cfg.prueba) {
    [IO.File]::WriteAllText((Join-Path $Trabajo 'ventas-prueba.json'), $json, $Utf8)
    $ec = HacerCorte $Trabajo
    $ec.Remove('rutaV'); $ec.Remove('rutaI')
    [IO.File]::WriteAllText((Join-Path $Trabajo 'estado-prueba.json'), ($ec | ConvertTo-Json -Compress), $Utf8)
    try { HacerPdfs $false } catch { L ('PDF: ' + $_.Exception.Message) }
    L ("PRUEBA: ventas-prueba.json + RepUtilidadVen/Ing.xlsx + estado-prueba.json guardados, sin subir ({0} tickets, {1:N1} s)" -f $ec.tickets, ((Get-Date) - $T0).TotalSeconds)
    exit 0
  }
  if ($script:Adelanta) { try { $t1 = Get-Date; [void](ImportarTablas $PDFTABLAS); L ("Moto cobrada sin factura: tablas listas en {0:N1} s" -f ((Get-Date) - $t1).TotalSeconds) } catch { L ('adelanto: ' + $_.Exception.Message) } }
  if (-not $script:Fresca) { GenPrende }   # con factura recien hecha no se le quita compu a los papeles
  # (Fer 26-dic) la factura suele salir a los pocos segundos del cobro: mientras esto sube, la siguiente corrida ya puede leer SICAR. Las subidas van formadas para que nunca gane una vieja
  # (Fer 29-dic, SAN-554: el cuadro tardo 160 s) si una subida se colgaba, la siguiente corrida la esperaba con SICAR tomado y nadie veia la factura. Ahora primero se suelta y luego se forma; si ya viene una mas nueva, sube esa
  $hePdf = Join-Path $Trabajo 'pdf-reintentar.txt'; $turF = Join-Path $Trabajo 'sube-turno.txt'; $tur = "$((Get-Date).Ticks) $PID"; try { [IO.File]::WriteAllText($turF, $tur) } catch { }
  $sueltaYa = [bool]($DelVigia -and -not $Corte -and -not $CorteSolo -and -not (Test-Path $hePdf)); if ($sueltaYa) { $mtx.ReleaseMutex(); $Suelto = $true }
  $mtxS = New-Object Threading.Mutex($false, 'Global\NovamotosSicarSube'); $tieneS = $false; try { $tieneS = $mtxS.WaitOne($(if ($sueltaYa) { 150000 } else { 20000 })) } catch [Threading.AbandonedMutexException] { $tieneS = $true }
  if ($sueltaYa) { $turV = $tur; try { $turV = [IO.File]::ReadAllText($turF) } catch { }; if ($turV -ne $tur) { L 'CRM: ya viene una corrida mas nueva, sube esa'; exit 0 }; if (-not $tieneS) { L 'CRM: otra subida sigue sin contestar, se manda en la siguiente vuelta'; exit 0 } }
  $EsperaCrm = 60000
  $txtResp = Subir ([ordered]@{ op = 'sic_subir'; impr = $cfg.tok; b64 = [Convert]::ToBase64String($Utf8.GetBytes($json)) })
  $EsperaCrm = 120000; L ('CRM: ' + $txtResp + (" ({0} tablas nuevas, {1:N1} s)" -f $cambiadas.Count, ((Get-Date) - $T0).TotalSeconds))
  if ($txtResp -match '"err"') { exit 2 }
  function SubeCorte {
    $ec = HacerCorte $Trabajo
    $pref = (Get-Date).ToString('yyyy-MM-dd') + ' ' + $ec.corte + ' '
    $nomV = $pref + 'RepUtilidadVen.xlsx'; $nomI = $pref + 'RepUtilidadIng.xlsx'
    foreach ($par in @(@($ec.rutaV, $nomV), @($ec.rutaI, $nomI))) {
      $tr = Subir ([ordered]@{ op = 'sic_subir'; impr = $cfg.tok; tipo = 'archivo'; nombre = $par[1]; reemplazar = 1; b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($par[0])) })
      if ($tr -match '"err"') { throw "corte: el CRM no acepto $($par[1]): $tr" }
    }
    $ec.Remove('rutaV'); $ec.Remove('rutaI'); $ec['archivos'] = @($nomV, $nomI)
    $tr = Subir ([ordered]@{ op = 'sic_subir'; impr = $cfg.tok; tipo = 'archivo'; nombre = ($pref + 'estado.json'); reemplazar = 1; b64 = [Convert]::ToBase64String($Utf8.GetBytes(($ec | ConvertTo-Json -Compress))) })
    L ("Corte {0}: {1} tickets, ultimo {2}; CRM: {3}" -f $ec.corte, $ec.tickets, $ec.ultimo_ticket, $tr)
    if ($tr -match '"err"') { throw "corte: el CRM no acepto estado.json: $tr" }
    Marca $CorteHecho ((Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '|' + $firmas['notacredito'])
  }
  if ($Suelto) { Marca $UltSubida $firmaTodo; exit 0 }
  if ($Corte) { SubeCorte }
  try { HacerPdfs $true } catch { L ('PDF: ' + $_.Exception.Message) }
  if ($CorteSolo -and -not $Corte) {   # al final: primero van las facturas. Con una venta de moto en curso se deja para la siguiente vuelta
    if ($script:Fresca -or (Reciente (Join-Path $Trabajo 'cobro-moto.txt') 0.25) -or (Reciente $ocupF 0.05)) { L "Corte solo ($CorteSolo): hay una venta en curso, va despues" }
    else { Marca $CorteIntento (Get-Date).ToString('s'); try { $t1 = Get-Date; SubeCorte; L ("Corte solo ({0}): listo en {1:N1} s" -f $CorteSolo, ((Get-Date) - $t1).TotalSeconds) } catch { L ("Corte solo ({0}): {1}" -f $CorteSolo, $_.Exception.Message) } }
  }
  Marca $UltSubida $firmaTodo
}
catch {
  L ("ERROR: {0} (linea {1}: {2})" -f $_.Exception.Message, $_.InvocationInfo.ScriptLineNumber, $_.InvocationInfo.Line.Trim())
  exit 1
}
finally {
  if ($tieneS) { try { $mtxS.ReleaseMutex() } catch { } }
  if (-not $Suelto) { $mtx.ReleaseMutex() }
}
