# escaner.ps1 - Novamotos (Fer 2-ene: «rastrear si puede encontrar más datos de ahí por ejemplo la ine en el scanner»). Lo prende agente.ps1 cada 20 minutos y se apaga solo.
# Pregunta al CRM que ventas de ESTA agencia no tienen INE. Si hay, busca en los escaneos y fotos recientes de esta compu. La lectura se hace aqui mismo con Windows: nada sale de la compu,
# menos la INE cuyo nombre es el del cliente de esa venta. No borra, no mueve y no abre nada en pantalla.
param([switch]$Ya)
$ErrorActionPreference = 'Stop'; $Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui; $Utf8 = New-Object Text.UTF8Encoding($false)
function Log($t) { try { $f = Join-Path $Aqui 'escaner.log'; if ((Test-Path $f) -and (Get-Item $f).Length -gt 300KB) { Move-Item $f "$f.1" -Force }; [IO.File]::AppendAllText($f, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " $t`r`n", $Utf8); if ($t -match '^(INE|no se|error)') { [IO.File]::AppendAllText((Join-Path $Aqui ('detalle-' + (Get-Date).ToString('yyyy-MM-dd') + '.txt')), (Get-Date).ToString('HH:mm:ss') + "|esc|$t`r`n", $Utf8) } } catch {} }
if (Test-Path (Join-Path $Base 'oficina.txt')) { exit 0 }
$oc = Join-Path $Aqui 'ocupado.txt'; if ((Test-Path $oc) -and ((Get-Date) - (Get-Item $oc).LastWriteTime).TotalMinutes -lt 5) { exit 0 }   # a media venta no estorba: sera en la siguiente
$cfg = [IO.File]::ReadAllText((Join-Path $Base 'cfg.json'), $Utf8) | ConvertFrom-Json; $tk = $(if ([string]$cfg.rol -eq 'vendedor') { [string]$cfg.tokp } else { [string]$cfg.tok }); if (-not $tk) { exit 0 }
$h = (Get-Date).Hour; if (-not $Ya -and -not $cfg.prueba -and ($h -lt 9 -or $h -ge 21)) { exit 0 }
$U = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'; if ($cfg.url) { $U = [string]$cfg.url }
$mx = New-Object Threading.Mutex($false, 'Local\NovamotosEscaner'); try { if (-not $mx.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] {}
try { (Get-Process -Id $PID).PriorityClass = 'Idle' } catch {}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
function Api($o) {
  $o.impr = $tk; $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5)); $q = [Net.WebRequest]::Create($U); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 120000; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close(); $p = $q.GetResponse(); $l = $p.Headers['Location']; if ([int]$p.StatusCode -ge 300 -and $l) { $p.Close(); $q = [Net.WebRequest]::Create($l); $q.Timeout = 120000; $p = $q.GetResponse() }
  $r = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $r.ReadToEnd(); $r.Close(); $p.Close(); return ($t | ConvertFrom-Json)
}
function Plano($t) { $s = ([string]$t).ToUpperInvariant().Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''; return (($s -replace '[^A-Z0-9]', ' ') -replace '\s+', ' ').Trim() }
function Parecida($a, $b) {   # la misma palabra, o con una letra mal leida si es larga
  if ($a -eq $b) { return $true }; if ($a.Length -lt 5 -or [math]::Abs($a.Length - $b.Length) -gt 1) { return $false }; $i = 0; while ($i -lt $a.Length -and $i -lt $b.Length -and $a[$i] -eq $b[$i]) { $i++ }
  return ($a.Substring([math]::Min($a.Length, $i + 1)) -eq $b.Substring([math]::Min($b.Length, $i + 1))) -or ($a.Substring([math]::Min($a.Length, $i + 1)) -eq $b.Substring($i)) -or ($a.Substring($i) -eq $b.Substring([math]::Min($b.Length, $i + 1)))
}
function EsDe($nombre, $palabras) {   # estan TODAS las palabras del nombre (minimo 3)
  $n = @((Plano $nombre).Split(' ') | Where-Object { $_.Length -gt 1 -and @('DE', 'DEL', 'LA', 'LAS', 'LOS') -notcontains $_ } | Select-Object -Unique); if ($n.Count -lt 3) { return $false }
  foreach ($x in $n) { $ok = $false; foreach ($y in $palabras) { if (Parecida $x $y) { $ok = $true; break } }; if (-not $ok) { return $false } }; return $true
}
$ReF = 'INSTITUTO (NACIONAL|FEDERAL) ELECTORAL|CREDENCIAL PARA VOTAR|CLAVE DE ELECTOR'; $ReR = 'IDMEX'
if ($MyInvocation.InvocationName -eq '.') { return }
try {
  $r = Api @{ op = 'ivi_falta' }; if (-not $r.ok) { Log "el CRM contesto: $($r.err)"; exit 0 }; $Falta = @($r.l | Where-Object { $_ -and $_.f }); if (-not $Falta.Count) { exit 0 }
  Add-Type -AssemblyName System.Drawing, System.Runtime.WindowsRuntime
  $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]; $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType = WindowsRuntime]; $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]; $null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]; $null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
  $Ms = [WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }; $M1 = @($Ms | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]; $M0 = @($Ms | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' })[0]
  function Ve($op, $t) { $k = $(if ($t) { $M1.MakeGenericMethod($t).Invoke($null, @($op)) } else { $M0.Invoke($null, @($op)) }); if (-not $k.Wait(25000)) { throw 'tardo' }; if ($t) { return $k.Result } }
  $Ojo = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages(); if (-not $Ojo) { foreach ($x in [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages) { $Ojo = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($x); if ($Ojo) { break } } }
  if (-not $Ojo) { Log 'no se puede leer fotos: esta compu no trae el lector de Windows'; exit 0 }
  $Tmp = Join-Path $env:TEMP "nm-esc-$PID"; [void](New-Item -ItemType Directory -Force $Tmp)
  function Chica($img, $max) { $k = [math]::Min(1.0, $max / [math]::Max($img.Width, $img.Height)); $b = New-Object Drawing.Bitmap ([int]($img.Width * $k)), ([int]($img.Height * $k)), ([Drawing.Imaging.PixelFormat]::Format24bppRgb); $g = [Drawing.Graphics]::FromImage($b); $g.Clear([Drawing.Color]::White); $g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($img, 0, 0, $b.Width, $b.Height); $g.Dispose(); return $b }
  function Jpg($b, $f) { $c = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }; $p = New-Object Drawing.Imaging.EncoderParameters 1; $p.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), 86L; $b.Save($f, $c, $p) }
  function Texto($b) { $f = Join-Path $Tmp 'o.jpg'; Jpg $b $f; $s = Ve ([Windows.Storage.StorageFile]::GetFileFromPathAsync($f)) ([Windows.Storage.StorageFile]); $z = Ve ($s.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream]); try { $d = Ve ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($z)) ([Windows.Graphics.Imaging.BitmapDecoder]); $m = Ve ($d.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap]); return (Plano (Ve ($Ojo.RecognizeAsync($m)) ([Windows.Media.Ocr.OcrResult])).Text) } finally { $z.Dispose() } }
  function Hojas($f) {   # una foto, o las dos primeras hojas de un PDF
    if ([IO.Path]::GetExtension($f) -ne '.pdf') { $b = [IO.File]::ReadAllBytes($f); $i = [Drawing.Image]::FromStream((New-Object IO.MemoryStream (, $b))); try { if (@($i.PropertyIdList) -contains 274) { $o = $i.GetPropertyItem(274).Value[0]; $i.RotateFlip($(switch ($o) { 3 { 'Rotate180FlipNone' } 6 { 'Rotate90FlipNone' } 8 { 'Rotate270FlipNone' } default { 'RotateNoneFlipNone' } })) } } catch {}; return , @((Chica $i 2200)) }
    $s = Ve ([Windows.Storage.StorageFile]::GetFileFromPathAsync($f)) ([Windows.Storage.StorageFile]); $d = Ve ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($s)) ([Windows.Data.Pdf.PdfDocument]); $l = @()
    for ($n = 0; $n -lt [math]::Min(2, $d.PageCount); $n++) { $p = $d.GetPage($n); $m = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream; $op = New-Object Windows.Data.Pdf.PdfPageRenderOptions; $op.DestinationWidth = 1700; Ve ($p.RenderToStreamAsync($m, $op)) $null; $i = [Drawing.Image]::FromStream([IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($m)); $l += (Chica $i 2200); $p.Dispose() }; return , $l
  }
  # ---------- que archivos: los recientes de donde caen los escaneos, las fotos y lo que se baja ----------
  $De = (Get-Date).AddDays(-12); $Dir = @([Environment]::GetFolderPath('MyPictures'), [Environment]::GetFolderPath('MyDocuments'), [Environment]::GetFolderPath('Desktop'), (Join-Path $env:USERPROFILE 'Downloads'), (Join-Path $env:PUBLIC 'Pictures'), (Join-Path $env:PUBLIC 'Documents'), 'C:\Escaneos', 'C:\Scan', 'C:\EPSCAN') | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique
  $VF = Join-Path $Aqui 'escaner-vistos.txt'; $Vi = New-Object Collections.Generic.HashSet[string]; if (Test-Path $VF) { foreach ($x in [IO.File]::ReadAllLines($VF)) { [void]$Vi.Add($x) } }
  $Arch = New-Object Collections.ArrayList; $mir = @{}
  foreach ($d in $Dir) { foreach ($x in @(Get-ChildItem $d -Recurse -Depth 3 -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $De -and @('.jpg', '.jpeg', '.png', '.bmp', '.tif', '.tiff', '.pdf') -contains $_.Extension.ToLower() -and $_.Length -gt 25KB -and $_.Length -lt 15MB -and $_.Name -notmatch '^(wats-|IVI |trabajo_)|factura|contrato|recibo|poliza|^[A-Z]{3,6}-+\d+' })) { if (-not $mir[$x.FullName]) { $mir[$x.FullName] = 1; [void]$Arch.Add($x) } } }
  $T0 = Get-Date; $le = 0; $su = 0; $hal = @{}
  foreach ($x in @($Arch | Sort-Object LastWriteTime -Descending)) {
    if ($le -ge 45 -or ((Get-Date) - $T0).TotalMinutes -ge 8) { break }; $k = ([BitConverter]::ToString([Security.Cryptography.MD5]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes("$($x.FullName)|$($x.Length)|$($x.LastWriteTimeUtc.Ticks)"))) -replace '-', ''); if ($Vi.Contains($k)) { continue }; $le++; $es = $false
    try {
      foreach ($b in (Hojas $x.FullName)) {
        foreach ($g in 'RotateNoneFlipNone', 'Rotate90FlipNone', 'Rotate180FlipNone', 'Rotate90FlipNone') {   # derecha, de lado, de cabeza y del otro lado
          if ($g -ne 'RotateNoneFlipNone') { if ($g -eq 'Rotate180FlipNone') { $b.RotateFlip('Rotate90FlipNone') } else { $b.RotateFlip($g) } }; $t = Texto $b; if ($t -match $ReF -or ($t -replace ' ', '') -match $ReR) { $es = $true; break }; if ($t.Length -gt 250) { break } }
        if (-not $es) { continue }
        $pa = @($t.Split(' ') | Select-Object -Unique); $la = $(if ($t -match $ReF) { '1' } else { '2' })
        foreach ($v in $Falta) { if ($hal["$($v.f)$la"]) { continue }; if (EsDe $v.n $pa) { $c = Chica $b 1800; $f = Join-Path $Tmp 's.jpg'; Jpg $c $f; $c.Dispose(); $q = Api @{ op = 'ivi_ine'; folio = [string]$v.f; n = $la; b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($f)) }; if ($q.ok) { $hal["$($v.f)$la"] = 1; $su++; Log "INE de $($v.f) encontrada en $(Split-Path -Leaf $x.DirectoryName)" } else { Log "no se pudo mandar la INE de $($v.f): $($q.err)" } } }
      }
    } catch { if ($le -le 3) { Log "no se leyo un archivo: $($_.Exception.GetBaseException().Message)" } }
    if (-not $es) { [void]$Vi.Add($k) }   # una INE se vuelve a mirar: su venta puede facturarse despues
  }
  [IO.File]::WriteAllLines($VF, [string[]]@($Vi | Select-Object -Last 4000)); Log "$($Falta.Count) venta(s) sin INE, $($Arch.Count) archivo(s) recientes, $le leidos, $su mandada(s)"; Remove-Item $Tmp -Recurse -Force -ErrorAction SilentlyContinue
} catch { Log "error: $($_.Exception.GetBaseException().Message) (linea $($_.InvocationInfo.ScriptLineNumber))"; exit 0 }
