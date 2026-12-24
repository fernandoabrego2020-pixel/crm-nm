# compu.ps1 - Novamotos: la «placa» de esta compu. Sirve para que Claude sepa cual de los Chrome conectados es el de aqui.
# http://127.0.0.1:47321/ solo se puede abrir desde esta misma compu y muestra su codigo. Claude la abre en cada Chrome conectado; el que muestre el codigo es el de aqui
# y lo guarda abriendo /soy/<codigo>/<deviceId>. No recibe nada mas ni hace nada mas.
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui
$Utf8 = New-Object Text.UTF8Encoding $false
function Log($t) { try { $f = Join-Path $Aqui 'compu.log'; if ((Test-Path $f) -and (Get-Item $f).Length -gt 500KB) { Move-Item $f "$f.1" -Force }; [IO.File]::AppendAllText($f, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $t + "`r`n", $Utf8) } catch {} }
$Cfg = New-Object psobject; $fc = Join-Path $Base 'cfg.json'; if (Test-Path $fc) { try { $Cfg = [IO.File]::ReadAllText($fc, $Utf8) | ConvertFrom-Json } catch {} }
$PUERTO = $(if ($Cfg.puerto) { [int]$Cfg.puerto } elseif ($Cfg.prueba) { 47322 } else { 47321 })
$FId = Join-Path $Base 'compu-id.json'
function Placa { $j = $null; if (Test-Path $FId) { try { $j = [IO.File]::ReadAllText($FId, $Utf8) | ConvertFrom-Json } catch {} }
  if (-not $j -or [string]$j.cod -notmatch '^[A-Z0-9]{6}$') { $b = New-Object byte[] 6; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); $l = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; $j = [pscustomobject]@{ cod = -join ($b | ForEach-Object { $l[$_ % 32] }); chrome = '' }; Escribe $j }; return $j }
function Escribe($j) { [IO.File]::WriteAllText($FId, (@{ cod = $j.cod; chrome = $j.chrome; puerto = $PUERTO } | ConvertTo-Json -Compress), $Utf8) }
$Url = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'; if ($Cfg.url) { $Url = [string]$Cfg.url }
function Crm($req) {
  $req.impr = [string]$Cfg.tok; $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $req } | ConvertTo-Json -Compress -Depth 5)); $q = [Net.WebRequest]::Create($Url); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 40000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close(); $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']; if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Timeout = 40000; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close(); return ($t | ConvertFrom-Json)
}
function Responde($linea, $host_) {   # da @( codigo http, titulo, texto )
  $j = Placa; $n = $(if ($Cfg.prueba) { 'prueba (Fer)' } else { [string]$Cfg.suc })
  if ($host_ -notmatch "^(127\.0\.0\.1|localhost):$PUERTO$") { return @(403, 'No', 'No') }
  if ($linea -match '^GET / HTTP') { return @(200, "Compu $n - $($j.cod)", "Compu de Novamotos: $n. Nombre en Windows: $env:COMPUTERNAME. CODIGO $($j.cod). Chrome guardado: $(if ($j.chrome) { $j.chrome } else { 'ninguno' })") }
  if ($linea -match '^GET /soy/([A-Z0-9]{6})/([0-9a-f]{8}-[0-9a-f\-]{27}) HTTP' -and $matches[1] -eq $j.cod) {
    $c = $matches[2]; if ($j.chrome -ne $c) { $j.chrome = $c; Escribe $j; $script:Avisa = $true; Log 'Chrome de esta compu guardado' }
    return @(200, 'Guardado', "Guardado: el Chrome de esta compu ($n) es $c")
  }
  return @(404, 'No', 'No')
}
if (-not $SoloFunciones) {
  $mx = New-Object Threading.Mutex($false, ('Local\Compu-' + (Split-Path -Leaf $Base))); try { if (-not $mx.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }
  $j = Placa; Log "arranca, puerto $PUERTO"; try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch {}
  $script:Avisa = [bool]$j.chrome; $script:AvAt = [datetime]::MinValue
  $s = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), $PUERTO; $s.Start()
  while ($true) {
    try {
      if (-not $s.Pending()) {
        if ($script:Avisa -and -not $Cfg.prueba -and $Cfg.tok -and (Get-Date) -ge $script:AvAt) { $script:AvAt = (Get-Date).AddMinutes(10); $j = Placa; $r = Crm @{ op = 'vta_pc'; chrome = $j.chrome; pc = $env:COMPUTERNAME; cod = $j.cod }; if ($r.ok) { $script:Avisa = $false; Log 'el CRM ya sabe cual Chrome es' } else { Log "vta_pc: $($r.err)" } }
        Start-Sleep -Milliseconds 150; continue
      }
      $c = $s.AcceptTcpClient(); $c.ReceiveTimeout = 2000; $c.SendTimeout = 2000
      try {
        $st = $c.GetStream(); $rd = New-Object IO.StreamReader $st; $l1 = [string]$rd.ReadLine(); $ho = ''; for ($i = 0; $i -lt 60; $i++) { $l = $rd.ReadLine(); if (-not $l) { break }; if ($l -match '^Host:\s*(\S+)') { $ho = $matches[1] } }
        if ($l1) { $x = Responde $l1 $ho; $b = $Utf8.GetBytes("<!doctype html><meta charset=utf-8><title>$($x[1])</title><body style='font:22px sans-serif;padding:40px'>$($x[2])</body>"); $h = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $($x[0]) OK`r`nContent-Type: text/html; charset=utf-8`r`nContent-Length: $($b.Length)`r`nX-Frame-Options: DENY`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"); $st.Write($h, 0, $h.Length); $st.Write($b, 0, $b.Length); $st.Flush() }
      } finally { $c.Close() }
    } catch { Log "aviso: $($_.Exception.Message)"; Start-Sleep -Milliseconds 500 }
  }
}
