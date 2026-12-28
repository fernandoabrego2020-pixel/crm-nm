# guardia.ps1 - Novamotos (Fer 24-dic: «como es posible que las compus se queden sin conexion… que detecte si estaba apagada»). Lo usa agente.ps1 en la compu de SICAR:
#  1) en horario de agencia no deja que Windows duerma la compu solo  2) si se quedo callada, averigua por que y se lo dice al CRM  3) revisa que las hojas de una venta de verdad salieron de la impresora
if (-not ('NmG' -as [type])) { Add-Type -TypeDefinition 'using System.Runtime.InteropServices;public static class NmG{[DllImport("kernel32.dll")]public static extern uint SetThreadExecutionState(uint f);}' }
$LzP = Join-Path $D 'luz.json'; $LzV = Join-Path $D 'luz-visto.txt'; $script:LzAt = [datetime]::MinValue; $script:NetA = $null; $script:GuUlt = $null
try { $script:GuUlt = [datetime]::ParseExact((([IO.File]::ReadAllText((Join-Path $D 'vivo.txt'))) -split '\|')[1].Trim(), 's', [Globalization.CultureInfo]::InvariantCulture) } catch {}   # la ultima vez que el programa estuvo vivo

# ---------- por que se quedo callada ----------
function LuzLee($a, $b) {   # solo prendidos y apagados de Windows; nada de lo que hizo la gente
  $r = @(); foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 1, 41, 42, 107, 1074, 6005, 6008; StartTime = $a; EndTime = $b } -MaxEvents 200 -ErrorAction SilentlyContinue)) {
    $k = $e.ProviderName; if (($e.Id -eq 1 -and $k -ne 'Microsoft-Windows-Power-Troubleshooter') -or (41, 42, 107 -contains $e.Id -and $k -ne 'Microsoft-Windows-Kernel-Power') -or ($e.Id -eq 1074 -and $k -notmatch 'User32') -or ($e.Id -ge 6005 -and $k -ne 'EventLog')) { continue }
    $r += [pscustomobject]@{ t = $e.TimeCreated; id = [int]$e.Id; p = @($e.Properties | ForEach-Object { [string]$_.Value }) }
  }; return @($r | Sort-Object t)
}
function LuzTipo($e) {   # que clase de apagado fue
  if ($e.id -eq 1074) { $w = [string]$e.p[0] -match 'TrustedInstaller|MoUso|svchost|usoclient|wuauclt|TiWorker|UpdateAssistant'; $o = $(if ([string]$e.p[4] -match 'rest|reinici') { 'reinicio' } else { 'apagada' }); return @($o, $(if ($w) { 'windows' } else { 'persona' })) }
  if ($e.id -eq 42) { $h = [string]$e.p[0] -eq '5'; $q = [string]$e.p[2]; return @($(if ($h) { 'hiberno' } else { 'dormida' }), $(if ($q -eq '7') { 'sola' } elseif ($q -eq '4' -and $e.t.Hour -eq 23) { 'horario' } else { 'persona' })) }
  return @('golpe', '')
}
function LuzDice($a, $ev, $boot) {   # $a = ultima vez que se supo de la compu
  $x = $ev | Where-Object { (42, 1074 -contains $_.id) -and $_.t -ge $a.AddMinutes(-3) } | Select-Object -First 1; if ($x) { return (LuzTipo $x) }
  if (@($ev | Where-Object { 41, 6008 -contains $_.id }).Count) { return @('golpe', '') }
  if ($boot -and $boot -gt $a) { return @('apagada', '') }
  return @('programa', '')
}
$LzT = @{ apagada = 'apagada'; reinicio = 'se reinicio'; hiberno = 'hibernando'; dormida = 'dormida'; golpe = 'se apago de golpe (luz o boton)'; programa = 'prendida pero con el programa cerrado'; internet = 'prendida pero sin conexion con el CRM' }
function LuzCola { $l = @(); if (Test-Path $LzP) { try { $l = @([IO.File]::ReadAllText($LzP) | ConvertFrom-Json | ForEach-Object { $_ }) } catch {} }; return $l }
function LuzPon($k, $q, $a, $b) {
  Log ("luz: $($LzT[$k])$(if ($q) { " ($q)" }) $(if ($a) { 'de ' + $a.ToString('yyyy-MM-dd HH:mm') } else { '' }) a $($b.ToString('yyyy-MM-dd HH:mm'))")
  $l = @(LuzCola) + [pscustomobject]@{ k = $k; q = [string]$q; a = $(if ($a) { $a.ToString('yyyy-MM-dd HH:mm') } else { '' }); b = $b.ToString('yyyy-MM-dd HH:mm') }
  [IO.File]::WriteAllText($LzP, (ConvertTo-Json -Compress -InputObject @($l | Select-Object -Last 20))); $script:LzAt = [datetime]::MinValue
}
function LuzAtras($n) {   # la primera vez: lo que paso en los ultimos 3 dias, para saber por que se fue antes de traer esta version
  $ev = @(LuzLee $n.AddDays(-3) $n); $u = $null; $c = @()
  foreach ($e in $ev) {
    if (42, 1074 -contains $e.id) { if (-not $u) { $u = $e } }
    elseif (1, 107, 6005 -contains $e.id) { if ($u) { if (($e.t - $u.t).TotalMinutes -ge 8) { $c += , @($u, $e.t) }; $u = $null } }
    elseif (-not $u) { $c += , @($e, $e.t) }
  }
  $v = ''; foreach ($x in @($c | Select-Object -Last 10)) { $k = LuzTipo $x[0]; $a = $(if (41, 6008 -contains $x[0].id) { $null } else { $x[0].t }); $s = "$($k[0])$($x[1].ToString('yyyyMMddHHmm'))"; if ($s -ne $v) { LuzPon $k[0] $k[1] $a $x[1] }; $v = $s }
}
function NetBien { if ($script:NetA) { $n = Get-Date; if (($n - $script:NetA).TotalMinutes -ge 8) { LuzPon 'internet' '' $script:NetA $n }; $script:NetA = $null } }
function NetMal { if (-not $script:NetA) { $script:NetA = Get-Date } }
# (Fer 27-dic: «no se supone que las compus se prenden solas a las 10?») prendian, pero Almoloya se volvio a dormir a los 5 min y Valle a los 40: el aviso suelto (1) no detiene el sueno de una compu que desperto sola.
# 2147483649 = peticion fija de «no te duermas» mientras viva el programa; 2147483648 = la suelta. La pantalla si se puede apagar, y el boton y las 11 de la noche si la hibernan
function Despierta([int]$h) { [void][NmG]::SetThreadExecutionState([uint32]$(if ($h -ge 9 -and $h -lt 21) { 2147483649 } else { 2147483648 })) }
function Guardia {
  $n = Get-Date
  if (-not $script:ViYa) { $script:ViYa = $true; Vigia }
  if (-not (Test-Path $LzV)) { [IO.File]::WriteAllText($LzV, $n.ToString('s')); try { LuzAtras $n } catch { Log "luz: $($_.Exception.Message)" } }
  elseif ($script:GuUlt -and ($n - $script:GuUlt).TotalMinutes -ge 8) {
    $a = $script:GuUlt; $script:NetA = $null
    try { $bo = $null; try { $bo = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime } catch {}; $k = LuzDice $a (LuzLee $a.AddMinutes(-3) $n) $bo; LuzPon $k[0] $k[1] $a $n } catch { Log "luz: $($_.Exception.Message)" }
  }
  $script:GuUlt = $n
  Despierta $n.Hour
  if ($n -ge $script:LzAt -and (Test-Path $LzP)) {
    $script:LzAt = $n.AddMinutes(10); $l = @(LuzCola); if (-not $l.Count) { return }
    try { $r = Api @{ op = 'pnd_luz'; pc = $env:COMPUTERNAME; ev = $l }; if ($r.ok) { Remove-Item $LzP -Force } elseif ($r.err -eq 'op') { $script:LzAt = $n.AddHours(1) } } catch {}
  }
}

# ---------- que el programa nunca se quede cerrado ----------
# Antes solo prendia al iniciar sesion: si se cerraba o tronaba, nadie lo volvia a prender. Cada 10 min Windows lo abre; si ya esta trabajando, no pasa nada
function Vigia {
  $n = 'Novamotos - vigia ' + (Split-Path -Leaf $D); $v = Join-Path $D 'vigia.vbs'; $c = 'CreateObject("WScript.Shell").Run "powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""' + (Join-Path $D 'agente.ps1') + '""", 0, False'
  try {
    if (-not (Test-Path $v) -or [IO.File]::ReadAllText($v) -ne $c) { [IO.File]::WriteAllText($v, $c, [Text.Encoding]::Unicode) }
    if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) { return }
    $t = New-ScheduledTaskTrigger -Once -At (Get-Date).Date.AddMinutes(4) -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Days 3650)
    $s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    [void](Register-ScheduledTask -TaskName $n -Action (New-ScheduledTaskAction -Execute 'wscript.exe' -Argument ('"' + $v + '"')) -Trigger $t -Settings $s -Force -ErrorAction Stop); Log 'vigia: listo, si el programa se cierra vuelve a prender solo'
  } catch { Log "vigia: Windows no dejo ($($_.Exception.Message)); lo cuida el otro modulo" }
}

# ---------- que las hojas de verdad salgan ----------
# Antes se daba por impreso lo que Windows aceptaba, aunque se quedara atorado en la cola (LER-473). Hay que resolver antes de 5 min: el CRM vuelve a mandar lo que no se contesto
$script:ImpV = @()
function ImpCola($imp) { return @(Get-CimInstance Win32_PrintJob -ErrorAction SilentlyContinue | Where-Object { ([string]$_.Name).StartsWith($imp + ',', [StringComparison]::OrdinalIgnoreCase) }) }
function ImpSigue($j, $imp) { $script:ImpV += @{ j = [string]$j; imp = [string]$imp; t = Get-Date; pg = 0; res = $null } }
function ImpPor($x, $q) {   # el motivo en palabras
  $m = [int]$x.StatusMask; if ($m -band 0x40) { return 'sin papel' }; if ($m -band 0x20) { return 'impresora desconectada' }; if ($m -band 0x1) { return 'impresion en pausa' }; if ($m -band 0x602) { return 'la impresora marca error' }
  if (@($q | Where-Object { [int]$_.JobId -lt [int]$x.JobId }).Count) { return 'hay otro trabajo atorado antes' }; return 'no avanza'
}
function ImpDecide($v, $q, $seg) {   # $null = seguir esperando
  $mio = @($q | Where-Object { ([string]$_.Document).Contains('trabajo_' + $v.j) })
  if (-not $mio.Count) { if ($seg -lt 4) { return $null }; return @{ ok = $true; msg = '' } }
  $x = $mio[0]; if (([int]$x.StatusMask -band 0x80) -or ([int]$x.TotalPages -gt 0 -and [int]$x.PagesPrinted -ge [int]$x.TotalPages)) { return @{ ok = $true; msg = '' } }
  if ([int]$x.PagesPrinted -gt $v.pg) { $v.pg = [int]$x.PagesPrinted; $v.av = $seg }   # va saliendo
  if ($seg -lt 200) { return $null }
  if ($v.pg -gt 0) { if ($seg -lt 270 -and $seg - $v.av -lt 90) { return $null }; return @{ ok = $true; msg = "salieron $($v.pg) hojas de $([int]$x.TotalPages)"; at = $(if ($seg - $v.av -ge 90) { 1 } else { 0 }) } }
  return @{ ok = $false; msg = 'atorada: ' + (ImpPor $x $q); quita = $mio }
}
function ImpQuita($l, $imp, $j) {   # solo la hoja nuestra: si no, al desatorarse saldria doble
  foreach ($x in $l) { try { Remove-CimInstance -InputObject $x -ErrorAction Stop } catch {} }
  for ($i = 0; $i -lt 8; $i++) { if (-not @(ImpCola $imp | Where-Object { ([string]$_.Document).Contains('trabajo_' + $j) }).Count) { return $true }; Start-Sleep -Milliseconds 700 }; return $false
}
function ImpVe {
  if (-not $script:ImpV.Count) { return }; $sig = @()
  foreach ($v in $script:ImpV) {
    if (-not $v.res) {
      $s = ImpDecide $v (ImpCola $v.imp) ((Get-Date) - $v.t).TotalSeconds; if (-not $s) { $sig += $v; continue }
      if ($s.quita) { if (-not (ImpQuita $s.quita $v.imp $v.j)) { $s.ok = $true; $s.at = 1 } }   # no se pudo quitar: no se manda otra, solo se avisa
      Log "trabajo $($v.j): $(if ($s.at) { 'se quedo atorada, no se manda otra' } elseif ($s.ok) { 'salio de la impresora' } else { 'NO salio' }) $($s.msg)"; $v.res = $s
    }
    try { $r = Api @{ op = 'imp_hecho'; j = $v.j; ok = [bool]$v.res.ok; at = [int]$v.res.at; msg = [string]$v.res.msg }; if (-not $r.ok) { throw 'x' } } catch { if (((Get-Date) - $v.t).TotalMinutes -lt 30) { $sig += $v } }
  }; $script:ImpV = $sig
}
