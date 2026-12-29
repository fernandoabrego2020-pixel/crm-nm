# papeles.ps1 - Novamotos: los papeles de la venta se arman en esta compu (Fer 25-dic: «si hazlo, pero en Santiago y Tenancingo»). El servidor queda de respaldo.
# Se factura -> mientras contestan los cuadros se arma todo -> al confirmar precio y enganche se imprime ya. Si corrigen el precio: factura y guia salen en segundos y el resto detras.
# datos.json «papeles»: {agencia: 'sombra' | 'si'}. sombra = arma, mide y compara con lo del servidor, sin imprimir nada. Sin datos de clientes en las bitacoras.
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem, System.Web.Extensions
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $D = Split-Path -Parent $Aqui; $Utf8 = New-Object Text.UTF8Encoding $false; $Inv = [Globalization.CultureInfo]::InvariantCulture
$Mot = Join-Path $D 'motor'; $Gen = Join-Path $D 'motor-hojas'; $Tra = Join-Path $D 'papeles'; $ImpF = Join-Path $Tra 'impresos.txt'
function Log($t) { try { [IO.File]::AppendAllText((Join-Path $D 'registro.txt'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " papeles: $t`r`n", $Utf8) } catch {} }
function Corre($exe, $a, $seg) { $i = New-Object Diagnostics.ProcessStartInfo; $i.FileName = $exe; $i.Arguments = $a; $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $p = [Diagnostics.Process]::Start($i); if (-not $p.WaitForExit($seg * 1000)) { try { $p.Kill() } catch {}; return -1 }; return $p.ExitCode }
function Mata($p) { if ($p -and -not $p.HasExited) { [void](Corre 'taskkill.exe' "/PID $($p.Id) /T /F" 15); try { [void]$p.WaitForExit(5000) } catch {} } }
function LeeJson($f) { if (Test-Path $f) { try { return ([IO.File]::ReadAllText($f, $Utf8) | ConvertFrom-Json) } catch {} }; return $null }
$Cfg = LeeJson (Join-Path $D 'cfg.json'); $Datos = LeeJson (Join-Path $Aqui 'datos.json'); $Suc = [string]$Cfg.suc
$Modo = ''; if ($Datos -and $Datos.papeles) { $Modo = [string]$Datos.papeles.$Suc }
$MOTOR = @{ v = '1'; url = 'https://github.com/fernandoabrego2020-pixel/crm-nm/releases/download/motor-1/motor-1.zip'; sha = '897620420329db54c4f5509216a0fb5b2c4f5ba2a69fe4e362a6e6ab1b57ef68' }
if ($Datos -and $Datos.motor) { $MOTOR.v = [string]$Datos.motor.v; $MOTOR.url = [string]$Datos.motor.url; $MOTOR.sha = [string]$Datos.motor.sha }

# ---------- CRM ----------
$Url = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'; if ($Cfg.url) { $Url = [string]$Cfg.url }
function Crm($o, $ms) {
  $o.impr = [string]$Cfg.tok; $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5))
  $q = [Net.WebRequest]::Create($Url); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = $ms; $q.ContentLength = $b.Length
  $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close(); $p = $q.GetResponse(); $c = [int]$p.StatusCode; $loc = $p.Headers['Location']
  if ($c -ge 300 -and $c -lt 400 -and $loc) { $p.Close(); $q = [Net.WebRequest]::Create($loc); $q.Method = 'GET'; $q.Timeout = $ms; $p = $q.GetResponse() }
  $rd = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $rd.ReadToEnd(); $rd.Close(); $p.Close()
  $js = New-Object Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue; return $js.DeserializeObject($t)   # las plantillas pesan mas de lo que lee ConvertFrom-Json
}

# ---------- programas para armar (Python, LibreOffice, poppler): se bajan una vez, despacio para no quitarle internet a la agencia ----------
function HuellaF($f, $alg) { $h = [Security.Cryptography.HashAlgorithm]::Create($alg); $s = [IO.File]::OpenRead($f); try { return ([BitConverter]::ToString($h.ComputeHash($s)) -replace '-', '').ToLower() } finally { $s.Close() } }
function Baja($u, $f, $tope) {   # si se corta, sigue donde iba
  $va = 0L; if (Test-Path $f) { $va = (Get-Item $f).Length }
  $q = [Net.HttpWebRequest]::Create($u); $q.Timeout = 60000; $q.ReadWriteTimeout = 60000; $q.UserAgent = 'novamotos'; if ($va) { $q.AddRange($va) }
  try { $p = $q.GetResponse() } catch [Net.WebException] { if ($va -and $_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 416) { return }; throw }
  $m = $(if ($va -and [int]$p.StatusCode -eq 206) { 'Append' } else { 'Create' }); $e = $p.GetResponseStream(); $s = [IO.File]::Open($f, $m)
  try { $b = New-Object byte[] 262144; $t0 = [Diagnostics.Stopwatch]::StartNew(); $n = 0L
    while (($k = $e.Read($b, 0, $b.Length)) -gt 0) { $s.Write($b, 0, $k); $n += $k; if ($tope) { $deb = $n / $tope * 1000 - $t0.ElapsedMilliseconds; if ($deb -gt 20) { Start-Sleep -Milliseconds ([int][math]::Min(3000, $deb)) } }; if (HayVenta) { throw 'pausa: hay una venta' } }
  } finally { $s.Close(); $e.Close(); $p.Close() }
}
function HayVenta {   # cuadro abierto, o moto cobrada que ya mero facturan (29-dic, SAN-553: una consulta de rutina no debe detener una venta)
  foreach ($q in @((Join-Path $Aqui 'ocupado.txt'), 2), @((Join-Path $D 'sicar-trabajo\cobro-moto.txt'), 8)) { if ((Test-Path $q[0]) -and ((Get-Date) - (Get-Item $q[0]).LastWriteTime).TotalMinutes -lt $q[1]) { return $true } }; return $false
}
function MotorListo { $f = Join-Path $Mot 'motor-ok.txt'; return ((Test-Path $f) -and ([IO.File]::ReadAllText($f)).Trim() -eq $MOTOR.sha) }
$script:MotAt = [datetime]::MinValue; $script:MotFalla = 0
function MotorPon {
  if ((MotorListo) -or (Get-Date) -lt $script:MotAt -or (HayVenta)) { return }; $script:MotAt = (Get-Date).AddMinutes(3)
  if (-not [Environment]::Is64BitOperatingSystem) { $script:MotAt = (Get-Date).AddDays(1); Log 'motor: esta compu es de 32 bits, los papeles los sigue haciendo el servidor'; return }
  try {
    $z = Join-Path $D 'motor.zip.parte'; if ((New-Object IO.DriveInfo ($D.Substring(0, 1))).AvailableFreeSpace -lt 3GB) { $script:MotAt = (Get-Date).AddHours(6); Log 'motor: no hay 3 GB libres en el disco'; return }
    if (-not (Test-Path $z)) { Log 'motor: empieza a bajar' }; Baja $MOTOR.url $z $(if ($Cfg.prueba) { 0 } else { 2500000 })
    if ((HuellaF $z 'SHA256') -ne $MOTOR.sha) { Remove-Item $z -Force; throw 'llego incompleto, va de nuevo' }
    $n = "$Mot-nuevo"; foreach ($x in $n, $Mot) { if (Test-Path $x) { Remove-Item $x -Recurse -Force } }
    [IO.Compression.ZipFile]::ExtractToDirectory($z, $n); Move-Item $n $Mot; [IO.File]::WriteAllText((Join-Path $Mot 'motor-ok.txt'), $MOTOR.sha); Remove-Item $z -Force; Log 'motor: listo en esta compu'
  } catch { $script:MotFalla++; if ($_.Exception.Message -notmatch '^pausa' -and ($script:MotFalla -le 3 -or $script:MotFalla % 20 -eq 0)) { Log "motor: $($_.Exception.Message)" }; if ($script:MotFalla -gt 6) { $script:MotAt = (Get-Date).AddMinutes(30) } }
}
# formatos y generador: vienen del CRM con la llave de la agencia (llevan sello y firma: nunca en una pagina publica). Se revisan cada 30 min
$script:GenAt = [datetime]::MinValue
function HuellaGit($b) { $h = [Security.Cryptography.SHA1]::Create(); $c = [Text.Encoding]::ASCII.GetBytes("blob $($b.Length)`0"); [void]$h.TransformBlock($c, 0, $c.Length, $null, 0); [void]$h.TransformFinalBlock($b, 0, $b.Length); return ([BitConverter]::ToString($h.Hash) -replace '-', '').ToLower() }
function GenListo { return (Test-Path (Join-Path $Gen 'hojas-ok.txt')) }
function GenPon {
  if ((Get-Date) -lt $script:GenAt -or (HayVenta)) { return }; $script:GenAt = (Get-Date).AddMinutes(30)
  try {
    $r = Crm @{ op = 'vta_motor' } 20000; if (-not $r.ok) { throw "el CRM no lo dio: $($r.err)" }; $l = @($r.l); if ($l.Count -lt 8) { throw 'lista corta' }
    $h = (($l | ForEach-Object { "$($_.p)|$($_.s)" }) | Sort-Object) -join "`n"; $ok = Join-Path $Gen 'hojas-ok.txt'; if ((Test-Path $ok) -and [IO.File]::ReadAllText($ok) -eq $h) { return }
    $n = "$Gen-nuevo"; if (Test-Path $n) { Remove-Item $n -Recurse -Force }; New-Item -ItemType Directory -Force $n | Out-Null; $k = 0
    foreach ($x in $l) {
      if ([string]$x.p -match '\.\.|:|^[\\/]') { throw "nombre raro: $($x.p)" }; $rel = ([string]$x.p) -replace '/', '\'; $f = Join-Path $n $rel; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
      $a = Join-Path $Gen $rel; if ((Test-Path $a) -and (HuellaGit ([IO.File]::ReadAllBytes($a))) -eq [string]$x.s) { Copy-Item $a $f; continue }
      if (HayVenta) { throw 'pausa: hay una venta' }; $q = Crm @{ op = 'vta_motor'; s = [string]$x.s } 60000; if (-not $q.ok) { throw "$($x.p): $($q.err)" }; $b = [Convert]::FromBase64String([string]$q.b64); if ((HuellaGit $b) -ne [string]$x.s) { throw "$($x.p) llego incompleto" }; [IO.File]::WriteAllBytes($f, $b); $k++
    }
    [IO.File]::WriteAllText((Join-Path $n 'hojas-ok.txt'), $h); if (Test-Path $Gen) { Remove-Item $Gen -Recurse -Force }; Move-Item $n $Gen; Log "hojas: $k archivos nuevos"
  } catch { $script:GenAt = (Get-Date).AddMinutes(5); if ($_.Exception.Message -ne $script:GenE) { $script:GenE = $_.Exception.Message; Log "hojas: $($script:GenE)" } }
}

# ---------- armar ----------
function Clave($p, $e) { $a = [math]::Round([double]$p * 100); $b = [math]::Round([double]$e * 100); if ($b -ge $a - 50) { $b = $a }; return ('{0}|{1}' -f $a, $b) }   # igual que vtaClave_ del servidor
function Arma($fo, $v, $pre, $eng, $rf, $fin, $hoy, $tel, $sub) {   # arranca y regresa el proceso; las hojas quedan en <papeles>\<factura>\<clave>
  $dir = Join-Path $Tra $fo; New-Item -ItemType Directory -Force $dir | Out-Null; $k = ((Clave $pre $eng) -replace '\|', '-') + $sub; $out = Join-Path $dir $k; $ped = Join-Path $dir "$k.json"
  foreach ($x in $out, "$out.ok") { if (Test-Path $x) { Remove-Item $x -Recurse -Force } }
  $o = [ordered]@{ v = $v; suc = $Suc; precio = $pre; enganche = $eng; financiera = [string]$fin; folio = [string]$rf; factura = (Join-Path $D "sicar-trabajo\pdf\$($v.factura.serie_folio) factura.pdf"); tel = [string]$tel; vendedor_despues = 1 }
  [IO.File]::WriteAllText($ped, ($o | ConvertTo-Json -Depth 10), $Utf8)
  $i = New-Object Diagnostics.ProcessStartInfo; $i.FileName = Join-Path $Mot 'py\python.exe'; $i.Arguments = '"{0}" "{1}" "{2}"' -f (Join-Path $Gen 'local.py'), $ped, $out; $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.WorkingDirectory = $Gen
  $i.RedirectStandardOutput = $true; $i.RedirectStandardError = $true; $i.StandardOutputEncoding = $Utf8; $i.StandardErrorEncoding = $Utf8
  $e = $i.EnvironmentVariables; $e['PATH'] = (Join-Path $Mot 'pp') + ";$env:WINDIR\System32;$env:WINDIR"; $e['PYTHONUTF8'] = '1'; $e['PYTHONDONTWRITEBYTECODE'] = '1'; $e['NM_PRIMERO'] = '1'; $e['NM_SOFFICE'] = Join-Path $Mot 'lo\program\soffice.exe'; $e['NM_PERFIL'] = ([Uri](Join-Path $D 'motor-perfil')).AbsoluteUri
  if ($hoy) { $e['NM_HOY'] = $hoy } else { $e['NM_HOY'] = [DateTime]::UtcNow.AddHours(-6).ToString('yyyy-MM-dd') }
  $p = [Diagnostics.Process]::Start($i); return @{ p = $p; so = $p.StandardOutput.ReadToEndAsync(); se = $p.StandardError.ReadToEndAsync(); out = $out; ped = $ped; k = (Clave $pre $eng); tel = [string]$tel; t = Get-Date; prim = $null; fin = $null; ok = $false }
}
function Hoja($a, $n) { if (-not (Test-Path $a.out)) { return $null }; $f = Get-ChildItem $a.out -Recurse -Filter $n -File -ErrorAction SilentlyContinue | Select-Object -First 1; if ($f) { return $f.FullName }; return $null }
function ArmaVe($a, $fo) {   # como va
  if ($a.fin) { return }; if (-not $a.prim) { $f = Hoja $a '0_PRIMERO.pdf'; if ($f) { $a.prim = $f; $a.tp = ((Get-Date) - $a.t).TotalSeconds } }
  if (-not $a.p.HasExited) { if (((Get-Date) - $a.t).TotalSeconds -lt 180) { return }; Mata $a.p; $a.fin = Get-Date; Log "${fo}: no acabo en 3 min"; return }
  $a.fin = Get-Date; $a.todo = Hoja $a '1_IMPRIMIR_TODO_hoja_blanca.pdf'; $a.junto = Hoja $a 'A_JUNTO.pdf'; $a.medio = Hoja $a 'A_MEDIO.pdf'; $a.final = Hoja $a 'A_FINAL.pdf'; if (-not $a.prim) { $a.prim = Hoja $a '0_PRIMERO.pdf' }; $a.ok = ($a.p.ExitCode -eq 0 -and $a.todo -and $a.prim); Remove-Item $a.ped -Force -ErrorAction SilentlyContinue
  if ($a.ok) { Log ('{0}: armada en {1:N1} s (las 2 primeras en {2:N1})' -f $fo, ($a.fin - $a.t).TotalSeconds, $a.tp) }
  else { $er = $null; foreach ($z in (([string]$a.so.Result) -split "`n")) { if ($z -match '^soffice ') { Log "${fo}: $($z.Trim())" } }; $er = ((([string]$a.se.Result) -split "`n") | Where-Object { $_ -match '^\w*(Error|Exception)|Error:' } | Select-Object -Last 1); Log "${fo}: no se pudo armar aqui (codigo $($a.p.ExitCode)) $((([string]$er) -replace "'[^']*'", '…' -replace '\d{5,}', '#').Trim()); la hace el servidor" }
}

# ---------- que nunca salga doble: aqui y en agente.ps1 se apunta en la misma lista que factura y con que datos ----------
$script:Mx = New-Object Threading.Mutex($false, 'Local\NovamotosPapeles')
function Lista($b) { $t = $false; try { try { $t = $script:Mx.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $t = $true }; if (-not $t) { throw 'lista ocupada' }; return (& $b) } finally { if ($t) { $script:Mx.ReleaseMutex() } } }
function Estado($fo, $k) { $r = ''; if (Test-Path $ImpF) { foreach ($l in [IO.File]::ReadAllLines($ImpF)) { $x = $l.Split("`t"); if ($x.Count -ge 3 -and $x[0] -eq $fo -and $x[1] -eq $k) { $r = $x[2] } } }; return $r }
function Apunta($fo, $k, $e) { [IO.File]::AppendAllText($ImpF, "$fo`t$k`t$e`t$((Get-Date).ToString('s'))`r`n", $Utf8) }
function Imprime($fo, $k, $ruta, $n) {   # $true si Windows la acepto
  $imp = ImpHojas; $sum = Join-Path $D 'SumatraPDF.exe'; if (-not $imp -or -not (Test-Path $sum)) { return $null }
  $j = 'L' + [Guid]::NewGuid().ToString('N').Substring(0, 8); $f = Join-Path $D "trabajo_$j.pdf"; Copy-Item $ruta $f -Force
  $p = Start-Process -FilePath $sum -ArgumentList @('-print-to', ('"' + $imp + '"'), '-silent', ('"' + $f + '"')) -PassThru -WindowStyle Hidden; if (-not $p.WaitForExit(90000)) { try { $p.Kill() } catch {}; $script:ImpN = ''; return $null }
  Remove-Item $f -Force -ErrorAction SilentlyContinue; if ($p.ExitCode -ne 0) { $script:ImpN = ''; return $null }; Log "${fo}: $n a la impresora"; return @{ j = $j; imp = $imp; t = Get-Date; pg = 0; res = $null }
}
$script:ImpN = ''; $script:ImpT = [datetime]::MinValue
function ImpHojas {   # se busca al llegar la venta y se recuerda 5 min: preguntarle a Windows tarda y eso era espera ya confirmada la venta
  if ($script:ImpN -and ((Get-Date) - $script:ImpT).TotalMinutes -lt 5) { return $script:ImpN }; $script:ImpN = ImpBusca; $script:ImpT = Get-Date; return $script:ImpN
}
function ImpBusca {
  $malas = 'PDF|XPS|OneNote|Fax|SICAR|tick|POS|TM-|GTP'; $n = @(Get-CimInstance Win32_Printer -ErrorAction SilentlyContinue); $fi = Join-Path $D 'impresora.txt'
  if (Test-Path $fi) { $x = ([IO.File]::ReadAllText($fi)).Trim(); if ($x -and (@($n | ForEach-Object { $_.Name }) -contains $x)) { return $x } }
  return [string](($n | Where-Object { $_.Name -match 'Brother|LaserJet|EPSON L|EcoTank|DCP-|MFC-' -and $_.Name -notmatch $malas } | Select-Object -First 1).Name)
}

# ---------- hojas cargadas antes del clic (Fer 29-dic: «que todo salga lo más rápido posible al picar los cuadros») ----------
# Al acabar de armarse se le pasan a Windows EN PAUSA, dentro de la misma impresora; al confirmar solo se sueltan. Una hoja en pausa no se imprime ni estorba a las demas.
# Candados: solo se suelta lo que corresponde al precio y enganche confirmados; si cambian, o se cierra la venta, se borra; al prender el programa se borra lo que haya quedado.
Add-Type -TypeDefinition @"
using System;using System.Collections.Generic;using System.Diagnostics;using System.Runtime.InteropServices;using System.Threading;
public static class NmC{
 [DllImport("winspool.drv",CharSet=CharSet.Unicode,SetLastError=true)]static extern bool OpenPrinter(string n,out IntPtr h,IntPtr d);
 [DllImport("winspool.drv")]static extern bool ClosePrinter(IntPtr h);
 [DllImport("winspool.drv",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="EnumJobsW")]static extern bool EnumJobs(IntPtr h,uint a,uint n,uint lv,IntPtr b,uint c,out uint nec,out uint ret);
 [DllImport("winspool.drv",CharSet=CharSet.Unicode,SetLastError=true,EntryPoint="SetJobW")]static extern bool SetJob(IntPtr h,uint id,uint lv,IntPtr b,uint cmd);
 [StructLayout(LayoutKind.Sequential)]struct JI{public uint id;public IntPtr pr,mq,us,dc,dt,st;public uint status,prio,pos,tot,imp;public ushort a,b,c,d,e,f,g,h;}
 public class J{public uint Id;public string Doc;public uint St,Tot,Imp;}
 static List<J> L(IntPtr h){var r=new List<J>();uint nec,ret;EnumJobs(h,0,200,1,IntPtr.Zero,0,out nec,out ret);
  for(int v=0;v<4&&nec>0;v++){uint c=nec+4096;IntPtr m=Marshal.AllocHGlobal((int)c);try{if(EnumJobs(h,0,200,1,m,c,out nec,out ret)){int t=Marshal.SizeOf(typeof(JI));for(int i=0;i<ret;i++){var x=(JI)Marshal.PtrToStructure(new IntPtr(m.ToInt64()+(long)i*t),typeof(JI));r.Add(new J{Id=x.id,Doc=x.dc==IntPtr.Zero?"":Marshal.PtrToStringUni(x.dc),St=x.status,Tot=x.tot,Imp=x.imp});}return r;}}finally{Marshal.FreeHGlobal(m);}}return r;}
 public static J[] Lista(string p,string doc){IntPtr h;if(!OpenPrinter(p,out h,IntPtr.Zero))return new J[0];try{return L(h).FindAll(x=>x.Doc.IndexOf(doc,StringComparison.OrdinalIgnoreCase)>=0).ToArray();}finally{ClosePrinter(h);}}
 // 1 = pausa, 2 = sigue, 5 = borra. Siempre se busca por su nombre: Windows reusa los numeros
 public static int Orden(string p,string doc,uint cmd,bool soloPausa){IntPtr h;if(!OpenPrinter(p,out h,IntPtr.Zero))return -1;int n=0;try{foreach(var x in L(h))if(x.Doc.IndexOf(doc,StringComparison.OrdinalIgnoreCase)>=0&&(!soloPausa||(x.St&1)!=0)&&SetJob(h,x.Id,0,IntPtr.Zero,cmd))n++;}finally{ClosePrinter(h);}return n;}
 // espera a que el trabajo aparezca y lo pausa en el mismo instante, antes de que acabe de pasar su primera hoja. >0 su numero, 0 no aparecio, -1 no se dejo pausar, -2 alcanzo a empezar
 public static int Caza(string p,string doc,Process q,int ms){IntPtr h;if(!OpenPrinter(p,out h,IntPtr.Zero))return 0;var a=Thread.CurrentThread.Priority;try{Thread.CurrentThread.Priority=ThreadPriority.Highest;var t=Stopwatch.StartNew();bool ult=false;
  while(t.ElapsedMilliseconds<ms){bool fue=q.HasExited;foreach(var x in L(h))if(x.Doc.IndexOf(doc,StringComparison.OrdinalIgnoreCase)>=0){if(!SetJob(h,x.Id,0,IntPtr.Zero,1))return -1;foreach(var y in L(h))if(y.Id==x.Id&&(y.Imp>0||(y.St&0x10)!=0))return -2;return (int)x.Id;}if(ult)return 0;if(fue)ult=true;Thread.Sleep(1);}return 0;}finally{Thread.CurrentThread.Priority=a;ClosePrinter(h);}}
}
"@
$script:CarNo = ''; $script:CarT = [datetime]::MinValue
function CarPuede($imp) {   # si algo no cuadra, todo sale como antes
  if ($Datos -and $Datos.cola_lista -and [string]$Datos.cola_lista.$Suc -eq 'no') { return $false }; if ($script:CarNo -eq $imp) { return $false }
  if ((New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace -lt 1500MB) { Log 'cargar antes: poco espacio en el disco, se imprime como antes'; return $false }
  $w = Get-CimInstance Win32_Printer -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $imp } | Select-Object -First 1
  if (-not $w -or $w.Direct) { $script:CarNo = $imp; Log 'cargar antes: esta impresora no guarda trabajos, se imprime como antes'; return $false }
  if (((Get-Date) - $script:CarT).TotalHours -gt 12) { $script:CarT = Get-Date; Log "impresora: espera la ultima hoja para empezar $([int][bool]$w.DoCompleteFirst), guarda lo impreso $([int][bool]$w.KeepPrintedJobs)" }; return $true
}
function Carga($fo, $ruta, $n) {   # la pasa a Windows en pausa; $null = no se pudo y sale como antes
  $imp = ImpHojas; $sum = Join-Path $D 'SumatraPDF.exe'; if (-not $imp -or -not (Test-Path $sum)) { return $null }
  $j = 'P' + [Guid]::NewGuid().ToString('N').Substring(0, 8); $f = Join-Path $D "trabajo_$j.pdf"; Copy-Item $ruta $f -Force
  $p = Start-Process -FilePath $sum -ArgumentList @('-print-to', ('"' + $imp + '"'), '-silent', ('"' + $f + '"')) -PassThru -WindowStyle Hidden; [void]$p.Handle; try { $p.PriorityClass = 'BelowNormal' } catch {}
  $c = @{ j = $j; imp = $imp; p = $p; f = $f; n = $n; t = Get-Date; listo = $false }; $id = [NmC]::Caza($imp, "trabajo_$j", $p, 10000)
  if ($id -le 0) { CargaBorra $c -Ya; if ($id -lt 0) { $script:CarNo = $imp }; Log "${fo}: no se pudo cargar en pausa ($id), se imprime como antes"; return $null }
  return $c
}
function CargaLista($c, $fo) {   # ¿ya acabo de pasarsela a Windows?
  if ($c.listo) { return $true }; if (-not $c.p.HasExited) { return $false }
  Remove-Item $c.f -Force -ErrorAction SilentlyContinue; $c.listo = $true; Log ('{0}: {1} en pausa en la impresora ({2:N1} s)' -f $fo, $c.n, ((Get-Date) - $c.t).TotalSeconds); return $true
}
$script:CarBas = New-Object Collections.ArrayList
function CargaBorra($c, [switch]$Ya) {   # si todavia se la estan pasando a Windows se deja acabar, en pausa, y se borra despues: cortarla a la mitad deja un trabajo muerto en la cola
  if (-not $c) { return }; if (-not $Ya -and $c.p -and -not $c.p.HasExited) { try { $c.p.PriorityClass = 'Idle' } catch {}; $c.bt = Get-Date; [void]$script:CarBas.Add($c); return }
  if ($c.p -and -not $c.p.HasExited) { try { $c.p.Kill(); [void]$c.p.WaitForExit(3000) } catch {} }
  for ($i = 0; $i -lt 5; $i++) { if (-not @([NmC]::Lista($c.imp, "trabajo_$($c.j)")).Count) { break }; [void][NmC]::Orden($c.imp, "trabajo_$($c.j)", 5, $false); Start-Sleep -Milliseconds 120 }; Remove-Item $c.f -Force -ErrorAction SilentlyContinue
}
function CargaBasura { foreach ($c in @($script:CarBas)) { if ($c.p.HasExited) { $script:CarBas.Remove($c); CargaBorra $c } elseif (((Get-Date) - $c.bt).TotalSeconds -gt 90) { $script:CarBas.Remove($c); CargaBorra $c -Ya } } }
function CargaQuita($s) { if ($s.car) { foreach ($x in 'a', 'b') { if ($s.car[$x]) { CargaBorra $s.car[$x]; $s.car[$x] = $null } }; $s.car = $null } }
function CargaSuelta($c) {   # $null si ya no esta: entonces se manda como siempre
  if (-not $c -or ($c.p.HasExited -and $c.p.ExitCode -ne 0)) { return $null }; try { if (-not $c.p.HasExited) { $c.p.PriorityClass = 'Normal' } } catch {}
  if ([NmC]::Orden($c.imp, "trabajo_$($c.j)", 2, $false) -lt 1) { return $null }; return @{ j = $c.j; imp = $c.imp; t = Get-Date; pg = 0; res = $null }
}
function Precarga($fo, $s, $w) {   # mientras contestan el cuadro: primero lo que sale al confirmar, despues lo que sigue
  if (-not $s.a.junto) { return }
  if (-not $s.car) { $s.car = @{ a = $null; b = $null; bt = $false }; if (-not (CarPuede (ImpHojas))) { return }; $s.car.a = Carga $fo $s.a.junto 'lo primero'; return }
  if (-not $s.car.a -or -not (CargaLista $s.car.a $fo)) { return }
  if (-not $s.car.bt) { if ($s.a.pro) { return }; $s.car.bt = $true; if ($s.a.final) { $s.car.b = Carga $fo (Vendedor $s $w $fo $s.a.final) 'el resto' } } elseif ($s.car.b) { [void](CargaLista $s.car.b $fo) }
}
function EnCola($l) { foreach ($z in $l) { if (@([NmC]::Lista($z.imp, "trabajo_$($z.j)")).Count) { return $true } }; return $false }

# ---------- comparar con el servidor (sombra) ----------
function Paginas($f) { $o = Join-Path $Tra "t$PID.txt"; [void](Corre (Join-Path $Mot 'pp\pdftotext.exe') "-layout -enc UTF-8 `"$f`" `"$o`"" 60); $t = [IO.File]::ReadAllText($o, $Utf8); Remove-Item $o -Force; return @(($t -split "`f") | ForEach-Object { ($_ -replace '\s+', ' ').Trim() }) }
function Sellos($f) { $h = [Security.Cryptography.MD5]::Create(); return @(Paginas $f | ForEach-Object { ([BitConverter]::ToString($h.ComputeHash([Text.Encoding]::UTF8.GetBytes(($_ -replace '\b0\d{5}\b', 'F' -replace '\s', '')))) -replace '-', '').Substring(0, 6).ToLower() }) }
function Compara($fo, $a, $srv) {
  try { $x = @(Paginas $a.prim | Where-Object { $_ }) + @(Paginas $a.todo | Where-Object { $_ }); $y = @(Paginas $srv | Where-Object { $_ }); $m = { param($q) ($q -replace '\s', '') }
    $dif = @(); for ($i = 0; $i -lt [math]::Max($x.Count, $y.Count); $i++) { if ((& $m $x[$i]) -ne (& $m $y[$i])) { $dif += $i + 1 } }
    Log "${fo}: $(if ($dif.Count) { "DISTINTA a la del servidor en las hojas $($dif -join ',')" } else { 'IGUAL a la del servidor' }) ($($x.Count) y $($y.Count) hojas)" } catch { Log "${fo}: no se pudo comparar: $($_.Exception.Message)" }
}

# ---------- ventas ----------
function PdfListo($f) {   # completo y ya cerrado; antes se esperaba 1 s mas
  if (-not [IO.File]::Exists($f)) { return $false }
  try { $s = [IO.File]::Open($f, 'Open', 'Read', 'None') } catch { return $false }
  try { $n = [int][math]::Min(2048, $s.Length); if ($n -gt 100) { $b = New-Object byte[] $n; [void]$s.Seek(-$n, 'End'); [void]$s.Read($b, 0, $n); if ([Text.Encoding]::ASCII.GetString($b).Contains("%%EOF")) { return $true } } } finally { $s.Close() }
  return ((Get-Date) - (Get-Item $f).LastWriteTime).TotalSeconds -ge 1
}
$script:J = @{}; $LocF = Join-Path $D 'sicar-trabajo\motos-locales.json'; $script:LocH = ''; $script:LocL = @(); $HecF = Join-Path $Tra 'hechas.txt'; $UltF = Join-Path $Tra 'folio.txt'
function LeeVentas { if (-not (Test-Path $LocF)) { return }; $i = Get-Item $LocF; $h = "$($i.LastWriteTimeUtc.Ticks)|$($i.Length)"; if ($h -eq $script:LocH) { return }; $j = LeeJson $LocF; if ($j) { $script:LocH = $h; $script:LocL = @($j.ventas) } }
function Fecha($s) { $t = [datetime]::MinValue; [void][datetime]::TryParse(([string]$s).Replace('T', ' '), $Inv, [Globalization.DateTimeStyles]::None, [ref]$t); return $t }
function Vendedor($s, $w, $fo, $ruta) {   # Fer 26-dic: quien entrega sale del cuadro «¿De quién es la venta?»; se escribe en las hojas ya hechas. Si algo falla, van sin el nombre
  $n = [string]$w.vend; if (-not $n -and $Suc -eq 'lerma') { $n = 'Zayuri Calderon' }; $n = ($n -replace '["\r\n\\]', ' ').Trim(); if (-not $n) { return $ruta }
  try { $o = Join-Path $Tra "$fo\con-vendedor$([int]$s.nv++).pdf"; if (Test-Path $o) { Remove-Item $o -Force }; $pa = $env:PATH; $env:PATH = (Join-Path $Mot 'pp') + ";$pa"; $env:PYTHONUTF8 = '1'; $env:PYTHONDONTWRITEBYTECODE = '1'
    try { $r = Corre (Join-Path $Mot 'py\python.exe') ('"{0}" "{1}" "{2}" "{3}"' -f (Join-Path $Gen 'vendedor.py'), $ruta, $o, $n) 20 } finally { $env:PATH = $pa }
    if ($r -eq 0 -and (Test-Path $o) -and (Get-Item $o).Length -gt 1000) { return $o }; Log "${fo}: el nombre de quien entrega no se pudo escribir (codigo $r)" } catch { Log "${fo}: el nombre de quien entrega no se pudo escribir" }
  return $ruta
}
function Num($x) { $n = 0.0; [void][double]::TryParse([string]$x, [Globalization.NumberStyles]::Any, $Inv, [ref]$n); return $n }
function Propuesta($x) {   # lo mismo que ponen los cuadros al abrir
  $tot = Num $x.factura.total; $vale = Num $x.sugerido.nota_credito_vales; if ($vale -gt 0 -and $vale -lt $tot * 0.5) { $tot = $tot - $vale }
  $eng = Num $x.sugerido.enganche; if ((-not $eng -and -not (Num $x.sugerido.financiera)) -or $eng -gt $tot) { $eng = $tot }; return @([math]::Round($tot, 2), [math]::Round($eng, 2))
}
# Folio del recibo y financiera: se piden al CRM SIN esperarlo (Fer 29-dic, SAN-553: el CRM tardo mas de un minuto y las hojas no se armaban hasta que contestara).
# Mientras contesta se arma todo con folio de mentira; lo unico que lo lleva es el recibo de enganche, que va en el resto, y el resto NUNCA sale hasta traer el folio bueno.
Add-Type -ReferencedAssemblies 'System.Core' -TypeDefinition @"
using System;using System.IO;using System.Net;using System.Text;using System.Threading.Tasks;
public static class NmW{
 public static Task<string> Post(string u,string b,int ms){return Task.Factory.StartNew<string>(()=>{var d=Encoding.UTF8.GetBytes(b);var q=(HttpWebRequest)WebRequest.Create(u);q.ConnectionGroupName="folio";q.Method="POST";q.ContentType="text/plain;charset=utf-8";q.AllowAutoRedirect=false;q.Timeout=ms;q.ReadWriteTimeout=ms;q.ContentLength=d.Length;
  using(var w=q.GetRequestStream())w.Write(d,0,d.Length);var p=(HttpWebResponse)q.GetResponse();int c=(int)p.StatusCode;string l=p.Headers["Location"];
  if(c>=300&&c<400&&!string.IsNullOrEmpty(l)){p.Close();q=(HttpWebRequest)WebRequest.Create(l);q.ConnectionGroupName="folio";q.Timeout=ms;q.ReadWriteTimeout=ms;p=(HttpWebResponse)q.GetResponse();}
  using(var r=new StreamReader(p.GetResponseStream(),Encoding.UTF8))return r.ReadToEnd();},TaskCreationOptions.LongRunning);}
}
"@
$FolMax = 200   # segundos despues de confirmar; pasado eso las manda completas el servidor (agente.ps1 espera 270)
function ApartaPide($fo, $x) {   # arranca la pregunta y regresa de inmediato
  $c = $x.cliente; $tel = $(if ($c.celular) { $c.celular } else { $c.telefono })
  $o = @{ op = 'vta_local'; folio = $fo; serie = [string]$x.serie_vin; nombre = [string]$c.nombre; tel = [string]$tel; impr = [string]$Cfg.tok }
  return [NmW]::Post($Url, (@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 5), 45000)
}
function ApartaVa($fo, $s) {   # ¿ya contesto?
  if ($s.ap) { return }
  if ($s.apT) {
    if (-not $s.apT.IsCompleted) { return }; $t = $s.apT; $s.apT = $null; $r = $null
    if ($t.IsFaulted -or $t.IsCanceled) { $s.apN++; $er = ''; try { $er = $t.Exception.GetBaseException().Message } catch {}; if ($s.apN -eq 1) { Log "${fo}: el CRM no contesto el folio ($er), se vuelve a pedir" } } else { try { $r = $t.Result | ConvertFrom-Json } catch {} }
    if ($r -and $r.ok -and $r.rf) { [IO.File]::WriteAllText($UltF, [string]$r.rf); $s.ap = @([string]$r.rf, [string]$r.fin); $g = ((Get-Date) - $s.ve).TotalSeconds; if ($g -gt 12) { Log ('{0}: el CRM tardo {1:N0} s en dar el folio' -f $fo, $g) }; return }
    $s.apAt = (Get-Date).AddSeconds(3)
  }
  if ((Get-Date) -ge $s.apAt) { $s.apT = ApartaPide $fo $s.v }
}
function Armando { foreach ($z in $script:J.Values) { foreach ($q in $z.a, $z.n) { if ($q -and -not $q.p.HasExited) { return $true } } }; return $false }   # una a la vez
function FolioVa($fo, $s, $p, $tel) {   # ya hay folio: el resto se arma otra vez con el, sin tocar lo primero, que no lo lleva
  if (-not $s.a.pro -or -not $s.ap -or -not $s.a.fin -or -not $s.a.ok) { return }
  if (-not $s.n) { if (Armando) { return }; $s.n = Arma $fo $s.v $p[0] $p[1] $s.ap[0] $s.ap[1] '' $tel '-f'; return }
  ArmaVe $s.n "$fo con folio"; if (-not $s.n.fin) { return }
  if ($s.n.ok -and [bool]$s.n.junto -eq [bool]$s.a.junto) { $s.a.todo = $s.n.todo; $s.a.final = $s.n.final; $s.a.pro = $false } else { $s.a.ok = $false }; $s.n = $null
}
function Nuevas {
  $hec = @{}; if (Test-Path $HecF) { foreach ($l in [IO.File]::ReadAllLines($HecF)) { $hec[$l.Trim()] = 1 } }
  foreach ($x in $script:LocL) {
    $fo = [string]$x.factura.serie_folio; if (-not $fo -or $hec[$fo]) { continue }
    if ($script:J.ContainsKey($fo)) { $s = $script:J[$fo]; if ($s.lh -ne $script:LocH -and $s.est -eq 'arma' -and -not $s.kI) { $s.lh = $script:LocH; $h = $x | ConvertTo-Json -Depth 8 -Compress; if ($h -ne $s.h) { $s.h = $h; $s.v = $x; CargaQuita $s; if ($s.n) { Mata $s.n.p; $s.n = $null }; if ($s.a) { Mata $s.a.p; $s.a = $null; Log "${fo}: SICAR completo los datos, se arma con eso" } } }; continue }
    $t = Fecha $x.factura.fecha; if (((Get-Date) - $t).TotalMinutes -gt 30) { continue }
    $script:J[$fo] = @{ v = $x; lh = $script:LocH; h = ($x | ConvertTo-Json -Depth 8 -Compress); pdf = $null; tf = $t; ve = Get-Date; ap = $null; apAt = [datetime]::MinValue; a = $null; imp = @(); est = 'arma'; conf = $null; kI = '' }; Log "${fo}: vista $([int]((Get-Date) - $t).TotalSeconds) s despues de facturar"; if ($Modo -eq 'si') { [void](ImpHojas) }
  }
}
function Paso($fo) {
  $s = $script:J[$fo]; if (((Get-Date) - $s.ve).TotalMinutes -gt 45) { Cierra $fo 'paso el tiempo'; return }
  $w = LeeJson (Join-Path $Aqui "ventas\$fo.json"); $p = Propuesta $s.v; $con = $false; $tel = $(if ([string]$w.tel -match '^\d{10}$') { [string]$w.tel } else { '' })
  if ($w) { if ([double]$w.precio -gt 0 -and ([double]$w.enganche -gt 0 -or $w.cero) -and [double]$w.enganche -le [double]$w.precio) { $p = @([double]$w.precio, [double]$w.enganche) }; $con = ([string]$w.paquete -ne 'no') }
  if ($con -and -not $s.conf) { $s.conf = Get-Date; try { $m = (Get-Item (Join-Path $Aqui "ventas\$fo.json")).LastWriteTime; if ($m -gt $s.ve -and $m -lt $s.conf) { $s.conf = $m } } catch {} }
  ApartaVa $fo $s
  $pdf = Join-Path $D "sicar-trabajo\pdf\$fo factura.pdf"; if (-not (PdfListo $pdf)) { return }; if (-not $s.pdf) { $s.pdf = Get-Date; Log ("${fo}: factura de SICAR lista $([int]($s.pdf - $s.tf).TotalSeconds) s despues de facturar") }
  LifNueva $fo $s.v; $k = Clave $p[0] $p[1]
  if ($s.a -and ($s.a.k -ne $k -or $s.a.tel -ne $tel) -and ($con -or $s.a.fin) -and $s.est -ne 'cola') { $s.re = [bool]($s.kI -eq $k); if ($s.car.a) { Log "${fo}: cambiaron los datos, se borra lo que estaba cargado" }; CargaQuita $s; $s.med = $false; Mata $s.a.p; $s.a = $null; if ($s.n) { Mata $s.n.p; $s.n = $null }; $s.mal = $null; $s.est = 'arma'; if ($s.kI) { Lista { Apunta $fo $s.kI 'ok' } } }   # corrigieron precio, enganche o telefono
  if (-not $s.a) { if ($s.mal -eq $k) { return }; if ($script:Cal -and -not $script:Cal.HasExited) { if (((Get-Date) - $script:Cal.StartTime).TotalSeconds -lt 40) { return }; Mata $script:Cal }; if ((Armando) -or (-not $s.ap -and -not $con -and ((Get-Date) - $s.ve).TotalSeconds -lt 6)) { return }   # el folio casi siempre llega en 3 s: con ese poco de espera se arma una sola vez
    if ($s.ap) { $s.a = Arma $fo $s.v $p[0] $p[1] $s.ap[0] $s.ap[1] '' $tel '' } else { $s.a = Arma $fo $s.v $p[0] $p[1] '000000' '' '' $tel ''; $s.a.pro = $true; Log "${fo}: el CRM no ha dado el folio, se arma lo demas mientras" }; return }
  ArmaVe $s.a $fo; if ($s.a.fin -and -not $s.a.ok) { $s.mal = $k; if ($con) { if ($s.kI) { Lista { Apunta $fo $s.kI 'mal' } }; Cierra $fo 'queda en el servidor' }; return }
  FolioVa $fo $s $p $tel; if ($s.a.fin -and -not $s.a.ok) { return }
  if (-not $con) { if ($Modo -eq 'si' -and $s.a.ok -and $s.est -eq 'arma' -and -not $s.kI) { Precarga $fo $s $w }; return }
  if ($Modo -ne 'si') {   # sombra: ni una hoja
    if (-not $s.a.ok -or $s.a.pro) { return }
    if (-not $s.dicho) { $s.dicho = 1; $lis = $(if ($s.a.prim -and $s.a.fin -gt $s.conf) { ($s.a.fin - $s.conf).TotalSeconds } else { 0 }); Log ('{0}: habria empezado a imprimir {1:N0} s despues de confirmar y {2:N0} s despues de facturar' -f $fo, $lis, (($s.conf - $s.tf).TotalSeconds + $lis)) }
    $sv = Join-Path $Tra "$fo\servidor.pdf"; if (Test-Path $sv) { Compara $fo $s.a $sv; Log "${fo}: el servidor llego $([int]((Get-Item $sv).LastWriteTime - $s.tf).TotalSeconds) s despues de facturar"; Cierra $fo '' }
    return
  }
  if ($s.est -eq 'arma' -and $s.a.prim) {
    $ya = Lista { $e = Estado $fo $k; if (-not $e -or $e -eq 'mal' -or $s.re) { Apunta $fo $k 'va'; return '' }; return $e }
    if ($ya) { Cierra $fo "ya estaba: $ya"; return }
    if ($s.kI -and ($s.kI -ne $k -or $s.re)) { $s.re = $false; try { $da = Join-Path $Aqui 'avisos'; New-Item -ItemType Directory -Force $da | Out-Null; [IO.File]::WriteAllText((Join-Path $da 'corregida.json'), '{"t":"Salen hojas corregidas","x":"Tira las hojas blancas anteriores"}', $Utf8) } catch {} }
    $tm = Get-Date; $r = $null; $s.med = $false
    if ($s.car.a) { $r = CargaSuelta $s.car.a; if ($r) { $s.car.a = $null; $s.med = $true; Log "${fo}: lo primero sale de la impresora, ya estaba cargado" } else { Log "${fo}: lo cargado ya no estaba, se manda otra vez"; CargaQuita $s } }
    if (-not $r -and $s.a.ok -and $s.a.junto) { $r = Imprime $fo $k $s.a.junto 'factura, guia y contrato'; $s.med = [bool]$r }
    if (-not $r) { $r = Imprime $fo $k $s.a.prim 'factura y guia' }; if (-not $r) { Lista { Apunta $fo $k 'mal' }; Cierra $fo 'la impresora no la acepto; queda en el servidor'; return }
    $s.imp = @($r); $s.kI = $k; $s.est = 'resto'; $s.t1 = Get-Date; Log ('{0}: imprimiendo {1:N0} s despues de confirmar y {2:N0} s despues de facturar' -f $fo, ((Get-Date) - $s.conf).TotalSeconds, ((Get-Date) - $s.tf).TotalSeconds)
    Log ('{0}: tiempos desde facturar: vista {1:N0}, factura {2:N0}, hojas {3:N0}, confirmo {4:N0}, a la impresora {5:N0}, aceptada {6:N0}' -f $fo, ($s.ve - $s.tf).TotalSeconds, ($s.pdf - $s.tf).TotalSeconds, (($s.a.t - $s.tf).TotalSeconds + $s.a.tp), ($s.conf - $s.tf).TotalSeconds, ($tm - $s.tf).TotalSeconds, ((Get-Date) - $s.tf).TotalSeconds)
  }
  if ($s.est -eq 'resto' -and $s.a.fin) {
    $mal = { Lista { Apunta $fo $k 'mal' }; Cierra $fo 'el resto no salio de aqui; lo manda el servidor completo' }; if (-not $s.a.ok) { & $mal; return }
    if ($s.a.junto -and -not $s.med) { if ($s.a.medio) { $r = Imprime $fo $k $s.a.medio 'el contrato'; if (-not $r) { & $mal; return }; $s.imp += $r }; $s.med = $true }   # apenas acabo de armarse: lo que no lleva nombre no espera a nadie
    if ($s.a.pro) { if (((Get-Date) - $s.conf).TotalSeconds -gt $FolMax) { Log "${fo}: el CRM nunca dio el folio"; & $mal }; return }   # sin folio bueno no sale el recibo
    $ult = $(if ($s.a.junto) { $s.a.final } else { $s.a.todo })
    if ($ult) {
      # su nombre va en el checklist: se espera mientras la impresora sigue ocupada con lo primero, sin que se note pausa
      $seg = ((Get-Date) - $s.conf).TotalSeconds; if (-not $w.vend -and ($seg -lt 9 -or ($seg -lt 12 -and (EnCola $s.imp)))) { return }
      $r = $null; if ($s.car.b -and -not $w.vend) { $r = CargaSuelta $s.car.b; if ($r) { $s.car.b = $null; Log "${fo}: el resto sale de la impresora, ya estaba cargado" } }
      if (-not $r) { CargaQuita $s; $r = Imprime $fo $k (Vendedor $s $w $fo $ult) 'el resto' }; if (-not $r) { & $mal; return }
      $s.imp += $r; Log ('{0}: el resto se mando {1:N0} s despues de lo primero{2}' -f $fo, ($r.t - $s.t1).TotalSeconds, $(if ($w.vend) { ', con nombre' } else { '' }))
    }
    $s.est = 'cola'
  }
  if ($s.est -eq 'cola') {
    foreach ($z in $s.imp) { if ($z.res) { continue }; $q = ImpDecide $z (ImpCola $z.imp) ((Get-Date) - $z.t).TotalSeconds; if (-not $q) { return }; if ($q.quita -and -not (ImpQuita $q.quita $z.imp $z.j)) { $q.ok = $true; $q.at = 1 }; $z.res = $q }
    $mal = @($s.imp | Where-Object { -not $_.res.ok }); $at = @($s.imp | Where-Object { $_.res.at })
    $e = $(if ($at.Count -or ($mal.Count -and $mal.Count -lt $s.imp.Count)) { 'atora' } elseif ($mal.Count) { 'mal' } else { 'ok' }); Lista { Apunta $fo $k $e }
    Log "${fo}: $(if ($e -eq 'ok') { 'salieron todas las hojas' } elseif ($e -eq 'mal') { "no salieron ($($mal[0].res.msg)); las manda el servidor" } else { 'se quedaron a medias; se avisa' })"; foreach ($z in $s.imp) { Remove-Item (Join-Path $D "trabajo_$($z.j).pdf") -Force -ErrorAction SilentlyContinue }; $s.est = 'fin'; $s.finAt = Get-Date
  }
  if ($s.est -eq 'fin' -and ((Get-Date) - $s.finAt).TotalMinutes -gt 12) { Cierra $fo '' }   # un rato mas por si corrigen el precio
}
function Cierra($fo, $q) { $s = $script:J[$fo]; CargaQuita $s; if ($s.a) { Mata $s.a.p }; if ($s.n) { Mata $s.n.p }; [IO.File]::AppendAllText($HecF, "$fo`r`n", $Utf8); $script:J.Remove($fo); if ($q) { Log "${fo}: $q" }; Remove-Item (Join-Path $Tra $fo) -Recurse -Force -ErrorAction SilentlyContinue }

# ---------- poliza Lifan aparte (Fer 29-dic: «póliza aparte, parte 1 y parte 2 doble cara»; «como se presta a errores, descargue el archivo por default») ----------
# El PDF queda siempre en Descargas. El cuadro solo sale en las agencias prendidas en motor-hojas\lifan_aparte.json, despues de su prueba en papel; en las demas la poliza sigue dentro del paquete.
$LifA = Join-Path $Aqui 'avisos\lifan.json'; $LifR = Join-Path $Aqui 'lifan-resp.json'; $script:Lif = New-Object Collections.ArrayList; $script:LifYa = @{}
function EsLifan($v) { return (($v | ConvertTo-Json -Depth 8 -Compress) -match '"marca":"\s*LIFAN') }
function LifCfg { $j = LeeJson (Join-Path $Gen 'lifan_aparte.json'); if ($j -and $j.$Suc -and [int]$j.$Suc.si -eq 1 -and [string]$j.$Suc.txt) { return $j.$Suc }; return $null }
function LifDescargas { try { $k = [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'; if ($k) { $k = [Environment]::ExpandEnvironmentVariables($k); if (Test-Path $k) { return $k } } } catch {}; return (Join-Path $env:USERPROFILE 'Downloads') }
function LifNueva($fo, $v) {   # una vez por venta
  if ($script:LifYa[$fo]) { return }; $script:LifYa[$fo] = 1; if (-not (EsLifan $v)) { return }
  $f = Join-Path $Gen 'plantillas\06b_poliza_lifan_k29.pdf'; if (-not (Test-Path $f)) { Log "${fo}: Lifan, pero falta el archivo de su poliza"; return }
  try { $a = Join-Path (LifDescargas) "Poliza de garantia Lifan $($fo -replace '[^\w\- ]', '').pdf"; if (-not (Test-Path $a)) { Copy-Item $f $a }; Log "${fo}: poliza Lifan en Descargas" } catch { Log "${fo}: la poliza Lifan no se pudo dejar en Descargas: $($_.Exception.Message)" }
  if ($Modo -eq 'si' -and (LifCfg)) { [void]$script:Lif.Add(@{ fo = $fo; paso = ''; at = Get-Date; imp = $null; d = $null }) }
}
function LifPide($q, $paso, $t, $x, $ops) { Remove-Item $LifR -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force (Split-Path $LifA) | Out-Null; [IO.File]::WriteAllText($LifA, (@{ t = $t; x = $x; resp = 'lifan-resp.json'; ops = $ops } | ConvertTo-Json -Compress -Depth 4), $Utf8); $q.paso = $paso; $q.at = Get-Date }
function LifPartes($c, $dir) { $r = Corre (Join-Path $Mot 'py\python.exe') ('"{0}" "{1}" "{2}" {3} {4}' -f (Join-Path $Gen 'lifan_cuadernillo.py'), (Join-Path $Gen 'plantillas\06b_poliza_lifan_k29.pdf'), $dir, [int]$c.giro, [int]$c.inv) 60; return ($r -eq 0 -and (Test-Path "$dir\parte1.pdf") -and (Test-Path "$dir\parte2.pdf")) }
function LifFin($q, $t) { Remove-Item $LifA, $LifR -Force -ErrorAction SilentlyContinue; if ($q.d -and (Test-Path $q.d)) { Remove-Item $q.d -Recurse -Force -ErrorAction SilentlyContinue }; $script:Lif.Remove($q); Log "$($q.fo): poliza Lifan, $t" }
function LifVe {
  if (-not $script:Lif.Count) { return }; $q = $script:Lif[0]; $c = LifCfg; if (-not $c) { LifFin $q 'apagada'; return }
  if (-not $q.paso) { $s = $script:J[$q.fo]; if ($s -and $s.est -ne 'fin') { return }; LifPide $q 'pregunta' 'Póliza de garantía Lifan' 'Va aparte y son 12 hojas' @(, @('si', 'Imprimir')); return }   # nunca se confirma sola
  if ($q.paso -eq 'sale1' -or $q.paso -eq 'sale2') {   # va saliendo
    $x = ImpDecide $q.imp (ImpCola $q.imp.imp) ((Get-Date) - $q.imp.t).TotalSeconds; if (-not $x) { return }; if ($x.quita) { [void](ImpQuita $x.quita $q.imp.imp $q.imp.j) }
    if (-not $x.ok -or $x.at) { LifFin $q "no salio bien ($($x.msg)); el archivo esta en Descargas"; [IO.File]::WriteAllText($LifA, (@{ t = 'La póliza no salió completa'; x = 'Está en Descargas para imprimirla de ahí' } | ConvertTo-Json -Compress), $Utf8); return }
    if ($q.paso -eq 'sale1') { LifPide $q 'parte2' 'Parte 2, doble cara' ([string]$c.txt) @(, @('p2', 'Imprimir parte 2')) } else { LifFin $q 'salieron las dos partes'; [IO.File]::WriteAllText($LifA, (@{ t = 'Póliza lista'; x = 'Dobla las 12 hojas juntas a la mitad' } | ConvertTo-Json -Compress), $Utf8) }
    return
  }
  $x = ''; if (Test-Path $LifR) { $x = [string](LeeJson $LifR).x; if (-not $x) { return }; Remove-Item $LifR -Force } elseif (((Get-Date) - $q.at).TotalMinutes -gt 60) { $x = 'no' }; if (-not $x) { return }
  if ($x -eq 'si' -and $q.paso -eq 'pregunta') {
    $q.d = Join-Path $Tra "lifan $($q.fo)"; New-Item -ItemType Directory -Force $q.d | Out-Null; if (-not (LifPartes $c $q.d)) { LifFin $q 'no se pudieron armar las partes; el archivo esta en Descargas'; return }
    LifPide $q 'parte1' 'Parte 1' 'Que la impresora tenga 12 hojas blancas' @(, @('p1', 'Imprimir parte 1')); return
  }
  if (($x -eq 'p1' -and $q.paso -eq 'parte1') -or ($x -eq 'p2' -and $q.paso -eq 'parte2')) {
    $n = $x.Substring(1); $q.imp = Imprime $q.fo '' "$($q.d)\parte$n.pdf" "poliza Lifan parte $n"; if (-not $q.imp) { LifFin $q 'la impresora no la acepto; el archivo esta en Descargas'; return }; $q.paso = "sale$n"; return
  }
  LifFin $q 'dijeron que no'
}

# ---------- moto cobrada y todavia sin factura: se despiertan los programas para que al facturar ya esten en memoria ----------
$script:Cal = $null; $script:CalV = $null; $CalF = Join-Path $D 'sicar-trabajo\cobro-moto.txt'
function Calienta {
  if (-not (Test-Path $CalF)) { return }; $t = [IO.File]::ReadAllText($CalF); if ($t -eq $script:CalV) { return }; $script:CalV = $t
  if (((Get-Date) - (Get-Item $CalF).LastWriteTime).TotalMinutes -gt 10 -or $script:Pr) { return }
  $x = Join-Path $Gen 'plantillas\02_contrato_compraventa.docx'; if (-not (Test-Path $x)) { return }
  $i = New-Object Diagnostics.ProcessStartInfo; $i.FileName = Join-Path $Mot 'lo\program\soffice.exe'; $i.UseShellExecute = $false; $i.CreateNoWindow = $true
  $i.Arguments = '-env:UserInstallation={0} --headless --norestore --convert-to pdf --outdir "{1}" "{2}"' -f ([Uri](Join-Path $D 'motor-perfil')).AbsoluteUri, (Join-Path $Tra 'calienta'), $x
  $script:Cal = [Diagnostics.Process]::Start($i); [void](Corre (Join-Path $Mot 'py\python.exe') '-c "import docx,pptx,pikepdf,reportlab,openpyxl,lxml"' 60); Log 'cobraron una moto: programas listos para cuando facturen'
}

# ---------- prueba sola, una vez por version del motor: arma otra vez la ultima moto ya facturada, sin imprimir, y deja tiempos y la huella de cada hoja ----------
$PruF = Join-Path $Tra 'prueba.txt'; $script:Pr = $null
function PruebaSola {
  $m = "$($MOTOR.sha)|$([IO.File]::ReadAllText((Join-Path $Gen 'hojas-ok.txt')).GetHashCode())"
  if (-not $script:Pr) {
    if (((Test-Path $PruF) -and [IO.File]::ReadAllText($PruF) -eq $m) -or (HayVenta) -or $script:J.Count -or ($script:Cal -and -not $script:Cal.HasExited)) { return }
    $x = $script:LocL | Where-Object { $_.factura -and (Test-Path (Join-Path $D "sicar-trabajo\pdf\$($_.factura.serie_folio) factura.pdf")) } | Sort-Object { Fecha $_.factura.fecha } | Select-Object -Last 1
    if (-not $x) { return }; [IO.File]::WriteAllText($PruF, $m); $p = Propuesta $x; $script:Pr = @{ n = 1; x = $x; p = $p }; Log "prueba con $($x.factura.serie_folio), sin imprimir"
    $script:Pr.a = Arma "prueba $($x.factura.serie_folio)" $x $p[0] $p[1] '000000' '' ((Fecha $x.factura.fecha).ToString('yyyy-MM-dd')); return
  }
}
function PruebaVe {
  $q = $script:Pr; if (-not $q -or -not $q.a) { return }; if ($script:J.Count) { Mata $q.a.p; $script:Pr = $null; [IO.File]::WriteAllText($PruF, ''); return }   # entro una venta: primero la venta
  $n = "prueba $($q.n)"; ArmaVe $q.a $n; if (-not $q.a.fin) { return }
  if ($q.a.ok -and $q.n -eq 1) { Log "prueba: hojas $((@(Sellos $q.a.prim) + @(Sellos $q.a.todo)) -join ' ')" }
  if ($q.a.ok -and $q.n -lt 2) { $q.n = 2; $q.a = Arma "prueba $($q.x.factura.serie_folio)" $q.x $q.p[0] $q.p[1] '000000' '' ((Fecha $q.x.factura.fecha).ToString('yyyy-MM-dd')); return }
  Remove-Item (Join-Path $Tra "prueba $($q.x.factura.serie_folio)") -Recurse -Force -ErrorAction SilentlyContinue; $script:Pr = $null
}
if ($SoloFunciones) { return }
New-Item -ItemType Directory -Force $Tra | Out-Null
if (-not $Cfg.tok -or ($Modo -ne 'si' -and $Modo -ne 'sombra')) { while ($true) { Start-Sleep 600 } }
try { $GuF = Join-Path $Aqui 'guardia.ps1'; $er = $null; $ast = [Management.Automation.Language.Parser]::ParseFile($GuF, [ref]$null, [ref]$er); foreach ($n in 'ImpCola', 'ImpPor', 'ImpDecide', 'ImpQuita') { . ([scriptblock]::Create($ast.Find({ param($z) $z -is [Management.Automation.Language.FunctionDefinitionAst] -and $z.Name -eq $n }.GetNewClosure(), $true).Extent.Text)) } } catch { Log "sin revision de impresora: $($_.Exception.Message)"; $Modo = 'sombra' }
Get-ChildItem $Tra -Directory -ErrorAction SilentlyContinue | Where-Object { ((Get-Date) - $_.LastWriteTime).TotalHours -gt 12 } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
try { for ($i = 0; $i -lt 20 -and @(Get-CimInstance Win32_Process -Filter "Name='SumatraPDF.exe'" | Where-Object { $_.CommandLine -match 'trabajo_P' }).Count; $i++) { Start-Sleep 1 }; $x = ImpBusca; if ($x) { $n = [NmC]::Orden($x, 'trabajo_P', 5, $true); if ($n -gt 0) { Log "se borraron $n trabajos en pausa que habian quedado" } }; Get-ChildItem $D -Filter 'trabajo_P*.pdf' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue } catch {}
Log "modo $Modo"
$script:PesAt = [datetime]::MinValue
while ($true) {
  try {
    $pes = (Get-Date) -ge $script:PesAt; if ($pes) { $script:PesAt = (Get-Date).AddSeconds(2) }   # la venta nueva se ve en medio segundo; lo pesado, cada 2 s como siempre
    if ($pes -and -not $script:J.Count) { MotorPon; GenPon }
    if ($pes) { $script:Listo = (MotorListo) -and (GenListo) }; if ($script:Listo) { if ($null -eq $script:CalV) { $script:CalV = $(if (Test-Path $CalF) { [IO.File]::ReadAllText($CalF) } else { '' }) }; LeeVentas; Nuevas; PruebaVe; foreach ($f in @($script:J.Keys)) { try { Paso $f } catch { Log "${f}: $($_.Exception.Message)"; $script:J[$f].er++; if ($script:J[$f].er -gt 5) { Cierra $f 'queda en el servidor' } } }; if ($pes) { LifVe; CargaBasura }; if (-not @($script:J.Values | Where-Object { $_.est -ne 'fin' }).Count) { Calienta }; if ($pes -and -not $script:J.Count) { PruebaSola } }
  } catch { Log "error: $($_.Exception.Message)"; Start-Sleep 20 }
  Start-Sleep -Milliseconds $(if ($script:J.Count) { 250 } else { 500 })
}
