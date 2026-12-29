# sicar-nivel.ps1 - Novamotos: que Claude siempre pueda usar SICAR (Fer 28-dic)
# SICAR siempre abre como administrador y Windows no deja que Claude (normal) toque un programa de administrador. Bajar a SICAR no sirve: sin ese permiso no puede escribir en su carpeta (visto en las 7 agencias el 28-dic).
# Por eso Claude abre tambien como administrador. Se pide UN «Si» de Windows por compu (equipo.ps1 -Alto); desde ahi lo hace solo la tarea «Novamotos - Claude» (alto.ps1). Asi se pudo en Lerma el 19-dic.
# No toca nada de SICAR. Se apaga a distancia con «claude_alto» en datos.json. Lo usan agente.ps1, compra.ps1 y alto.ps1
if (-not ('NmN' -as [type])) { Add-Type -TypeDefinition @'
using System;using System.Text;using System.Runtime.InteropServices;
public static class NmN{
 [DllImport("kernel32.dll",SetLastError=true)]static extern IntPtr OpenProcess(uint a,bool i,int p);[DllImport("kernel32.dll")]static extern bool CloseHandle(IntPtr h);[DllImport("advapi32.dll",SetLastError=true)]static extern bool OpenProcessToken(IntPtr h,uint a,out IntPtr t);
 [DllImport("advapi32.dll")]static extern bool GetTokenInformation(IntPtr t,int c,out int v,int n,out int r);[DllImport("kernel32.dll",CharSet=CharSet.Unicode)]static extern bool QueryFullProcessImageName(IntPtr h,uint f,StringBuilder s,ref int n);
 [DllImport("kernel32.dll",SetLastError=true,CharSet=CharSet.Unicode)]static extern IntPtr CreateFile(string n,uint a,uint s,IntPtr q,uint d,uint f,IntPtr t);
 public static int Alto(int p){var h=OpenProcess(0x1000,false,p);if(h==IntPtr.Zero)return Marshal.GetLastWin32Error()==5?1:-1;try{IntPtr t;if(!OpenProcessToken(h,8,out t))return Marshal.GetLastWin32Error()==5?1:-1;int v,r;var ok=GetTokenInformation(t,20,out v,4,out r);CloseHandle(t);return ok?(v!=0?1:0):-1;}finally{CloseHandle(h);}}
 public static string Ruta(int p){var h=OpenProcess(0x1000,false,p);if(h==IntPtr.Zero)return "";var s=new StringBuilder(600);int n=600;var ok=QueryFullProcessImageName(h,0,s,ref n);CloseHandle(h);return ok?s.ToString():"";}
 public static bool Escribe(string d){var h=CreateFile(d,6,7,IntPtr.Zero,3,0x02000000,IntPtr.Zero);if(h==(IntPtr)(-1))return false;CloseHandle(h);return true;}
}
'@ }
# (Fer 29-dic: «sicar sigue sin poderse controlar para dar de alta las compras») con el permiso ya dado, lo que faltaba era que su ventana estaba minimizada: Claude solo veia el escritorio. Una ventana de administrador solo la mueve un administrador
if (-not ('NmV' -as [type])) { Add-Type -TypeDefinition @'
using System;using System.Text;using System.Collections.Generic;using System.Runtime.InteropServices;
public static class NmV{
 delegate bool P(IntPtr h,IntPtr l);[DllImport("user32.dll")]static extern bool EnumWindows(P p,IntPtr l);[DllImport("user32.dll")]static extern bool IsWindowVisible(IntPtr h);[DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")]static extern bool IsIconic(IntPtr h);[DllImport("user32.dll")]static extern bool ShowWindowAsync(IntPtr h,int n);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();[DllImport("user32.dll")]static extern bool SetForegroundWindow(IntPtr h);[DllImport("user32.dll")]static extern void SwitchToThisWindow(IntPtr h,bool a);
 public static IntPtr[] De(int[] ids){var s=new HashSet<uint>();foreach(var i in ids)s.Add((uint)i);var r=new List<IntPtr>();EnumWindows((h,l)=>{uint p;GetWindowThreadProcessId(h,out p);if(s.Contains(p)&&IsWindowVisible(h)&&Titulo(h).Length>0)r.Add(h);return true;},IntPtr.Zero);return r.ToArray();}
 public static string Titulo(IntPtr h){var b=new StringBuilder(300);GetWindowText(h,b,300);return b.ToString();}
 public static bool Min(IntPtr h){return IsIconic(h);} public static void Abre(IntPtr h){ShowWindowAsync(h,9);}
 public static bool Frente(IntPtr h){if(GetForegroundWindow()!=h&&!SetForegroundWindow(h))SwitchToThisWindow(h,true);System.Threading.Thread.Sleep(400);return GetForegroundWindow()==h;}
}
'@ }
$SnK = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'; $SnKM = $SnK -replace '^HKCU', 'HKLM'
function SnDirs { $r = @(); foreach ($x in $(if ($env:NM_SICAR) { $env:NM_SICAR } else { @(${env:ProgramFiles(x86)}, $env:ProgramFiles, 'C:\') })) { if ($x -and (Test-Path $x)) { $r += @(Get-ChildItem $x -Directory -Filter 'SICAR*' -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'sicarlauch.exe') } | ForEach-Object { $_.FullName }) } }; return @($r | Select-Object -Unique) }
function SnExes($d) { return @('sicarlauch.exe', 'jre8\bin\javaw.exe', 'jre8\bin\java.exe' | ForEach-Object { Join-Path $d $_ } | Where-Object { Test-Path $_ }) }
function SnProcs { $ds = @(SnDirs); return @(Get-Process -Name 'javaw', 'sicarlauch' -ErrorAction SilentlyContinue | Where-Object { $u = [NmN]::Ruta($_.Id); $u -and @($ds | Where-Object { $u.StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase) }).Count }) }
function SnClaude { $n = 'claude'; if ($Proc) { $n = $Proc }; $c = @(Get-Process -Name $n -ErrorAction SilentlyContinue); if (-not $c.Count) { return 0 }; return [int](@($c | Where-Object { [NmN]::Alto($_.Id) -eq 1 }).Count -gt 0) }
function SnAlto { if (SnClaude) { return $false }; return [bool]@(SnProcs | Where-Object { [NmN]::Alto($_.Id) -eq 1 }).Count }   # SICAR abierto arriba de Claude
function SnVent { $i = @(SnProcs | ForEach-Object { $_.Id }); if (-not $i.Count) { return @() }; return @([NmV]::De([int[]]$i)) }
function SnEstado { if (-not @(SnProcs).Count) { return 'SICAR cerrado' }; $v = @(SnVent); if (-not $v.Count) { return 'SICAR corre sin ventana' }; $m = @($v | Where-Object { [NmV]::Min($_) }).Count; return "SICAR abierto, $($v.Count) ventana(s), $m minimizada(s)" }
function SnFrente {   # solo quita lo minimizado y lo pone al frente; no pica ni escribe nada dentro de SICAR
  $a = SnEstado; $v = @(SnVent); if (-not $v.Count) { return $a }
  for ($i = $v.Count - 1; $i -ge 0; $i--) { if ([NmV]::Min($v[$i])) { [NmV]::Abre($v[$i]); Start-Sleep -Milliseconds 500 } }
  $n = 0; while ($n -lt 10 -and @($v | Where-Object { [NmV]::Min($_) }).Count) { $n++; Start-Sleep -Milliseconds 300 }
  $f = [NmV]::Frente($v[0]); $b = SnEstado; return "$(if ($a -ne $b) { "estaba: $a; ahora: " })$b, al frente $(if ($f) { 'si' } else { 'no' })"
}
function SnMarca($k, $e) { try { return [string](Get-ItemProperty -Path $k -Name $e -ErrorAction Stop).$e } catch { return '' } }
function SnIconos($ds) {   # accesos directos con la casilla «Ejecutar como administrador»
  $sh = New-Object -ComObject WScript.Shell; $r = @()
  foreach ($c in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'), [Environment]::GetFolderPath('StartMenu'), [Environment]::GetFolderPath('CommonStartMenu'), (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'))) {
    if (-not $c -or -not (Test-Path $c)) { continue }
    foreach ($f in (Get-ChildItem $c -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue)) { try { $u = [string]$sh.CreateShortcut($f.FullName).TargetPath; if ($u -and @($ds | Where-Object { $u.StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase) }).Count) { $b = [IO.File]::ReadAllBytes($f.FullName); if ($b.Length -gt 22 -and ($b[21] -band 0x20)) { $r += $f.FullName } } } catch {} }
  }
  return $r
}
function SnBase($d) {   # la base de SICAR debe vivir en un servicio de Windows: si la prende el mismo SICAR, sin administrador no podria abrirla
  if (-not (Test-Path (Join-Path $d 'db'))) { return 'en otra compu' }
  $s = @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { [string]$_.PathName -match 'mysql|mariadb' -and ([string]$_.PathName).ToLower().Contains($d.ToLower() + '\') -and $_.State -eq 'Running' }); if ($s.Count) { return 'servicio' }; return ''
}
$SnPF = Join-Path $env:ProgramFiles 'Novamotos\alto.ps1'; $SnTa = 'Novamotos - Claude'; $SnTc = 'Novamotos - Comprar'
function SnListo { return (Test-Path $SnPF) }   # ya dieron el «Si»
function SnSube {   # cierra a Claude normal y lo abre como administrador, con su misma sesion. Solo sirve si quien la llama ya es administrador: aqui nunca sale una pregunta de Windows
  if ([NmN]::Alto($PID) -ne 1) { return 'sin permiso' }
  $rq = $(if ($D) { Join-Path $D 'sicar-frente.txt' } else { '' })   # un chat pidio ver SICAR (SnOjo): se pone al frente y no se toca a Claude
  if ($rq -and (Test-Path $rq)) { Remove-Item $rq -Force; $x = $(try { SnFrente } catch { "no se pudo: $($_.Exception.Message)" }); [IO.File]::WriteAllText((Join-Path $D 'sicar-frente-res.txt'), "$x. Claude como administrador: $(if (SnClaude) { 'si' } else { 'no' })"); return 'ya estaba' }
  if (SnClaude) { return 'ya estaba' }
  $n = $(if ($Proc) { $Proc } else { 'claude' }); $se = (Get-Process -Id $PID).SessionId; $de = { @(Get-Process -Name $n -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $se }) }
  $ab = @(& $de).Count; $c = @(Get-AppxPackage -Name 'Claude' -ErrorAction SilentlyContinue | Where-Object { $_.PackageFamilyName -eq 'Claude_pzs8sxrjxfjjc' })[0]; $x = Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe'; $d = @()
  if (-not $env:NM_CLAUDE -and -not $c -and -not (Test-Path $x)) { return 'no esta instalado' }
  # (28-dic, Lerma y Aodes) a la primera no siempre sube: se intenta aqui mismo por dos caminos, en vez de cerrarlo y abrirlo cada minuto
  $h0 = Get-Date; $vias = $(if ($env:NM_VIA) { @($env:NM_VIA) } else { 'app', 'paquete', 'app' })   # paquete (28-dic, Lerma): Windows lo abre dentro de su propio paquete desde aqui, que ya es administrador; por su ruta directa siempre dice «acceso denegado»
  foreach ($via in $vias) {
    for ($i = 0; $i -lt 12 -and @(& $de).Count; $i++) { & $de | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 900 }; Start-Sleep -Seconds 2
    try { if ($env:NM_CLAUDE) { Start-Process $env:NM_CLAUDE } elseif ($c -and $via -eq 'app') { Start-Process 'shell:AppsFolder\Claude_pzs8sxrjxfjjc!Claude' -Verb RunAs } elseif ($c) { Invoke-CommandInDesktopPackage -PackageFamilyName 'Claude_pzs8sxrjxfjjc' -AppId 'Claude' -Command (Join-Path $c.InstallLocation 'app\Claude.exe') -ErrorAction Stop } else { Start-Process $x } } catch { $d += "${via}: $($_.Exception.Message)"; continue }
    for ($i = 0; $i -lt 35; $i++) { Start-Sleep -Seconds 1; if (SnClaude) { return "listo ($(if ($ab) { 'estaba abierto normal' } else { 'estaba cerrado' })$(if ($d.Count) { '; antes ' + ($d -join ', ') }))" } }
    $d += "${via}: $(@(& $de).Count) abiertos, nivel $((@(& $de) | ForEach-Object { [NmN]::Alto($_.Id) } | Select-Object -Unique) -join '/')"
  }
  if (-not @(& $de).Count -and $c) { Start-Process explorer.exe 'shell:AppsFolder\Claude_pzs8sxrjxfjjc!Claude' }; return "no se pudo ($($d -join ', ')$(SnPorque $h0)): quedo normal"
}
function SnPorque($h) {   # que dijo Windows al no abrirlo: numero de aviso y codigo de error, sin nombres ni rutas
  $r = @(); $c = @(Get-AppxPackage -Name 'Claude' -ErrorAction SilentlyContinue)[0]; if ($c) { $r += "tienda $($c.Version) $($c.Status)" }
  foreach ($l in 'Application', 'Microsoft-Windows-AppModel-Runtime/Admin', 'Microsoft-Windows-TWinUI/Operational', 'Microsoft-Windows-AppXDeploymentServer/Operational') {
    try { Get-WinEvent -FilterHashtable @{ LogName = $l; StartTime = $h; Level = 1, 2, 3 } -MaxEvents 40 -ErrorAction Stop | Where-Object { $_.Message -match 'claude' } | Select-Object -First 3 | ForEach-Object { $r += "$(($l -split '[-/]')[-2..-1] -join ' ') $($_.Id) $(([regex]::Matches($_.Message, '0x[0-9a-fA-F]{8}\b') | ForEach-Object { $_.Value } | Select-Object -Unique -First 2) -join ' ')".Trim() } } catch {}
  }
  if ($r.Count) { return '; ' + ($r -join '; ') }; return ''
}
function SnDiag { $r = @(); foreach ($d in (SnDirs)) { $e = Join-Path $d 'sicarlauch.exe'; $ps = @(SnProcs); $r += "$(Split-Path -Leaf $d): marca cuenta '$(SnMarca $SnK $e)', compu '$(SnMarca $SnKM $e)', iconos admin $(@(SnIconos @($d)).Count), escribe $([int][NmN]::Escribe($d)), base '$(SnBase $d)', abierto $($ps.Count) nivel $(($ps | ForEach-Object { [NmN]::Alto($_.Id) }) -join '/'), Claude $(SnClaude)" }; return $r }
function SnPide($f) { try { $m = [regex]::Match([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($f)), 'requestedExecutionLevel[^>]{0,80}?level\s*=\s*["''](\w+)'); if ($m.Success) { return $m.Groups[1].Value }; return 'nada' } catch { return '?' } }   # que nivel pide el programa por su cuenta
function SnFicha {   # solo para saber que falta en cada compu: ajustes y carpetas, nunca nombres de archivos ni datos
  $r = @(); $p = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue; $adm = [int][bool]@([Security.Principal.WindowsIdentity]::GetCurrent().Claims | Where-Object { $_.Value -eq 'S-1-5-32-544' }).Count
  $r += "windows: permisos $($p.EnableLUA)/$($p.ConsentPromptBehaviorAdmin)/$($p.PromptOnSecureDesktop), cuenta de administrador $adm, $([Environment]::OSVersion.Version)"
  $c = @(Get-AppxPackage -Name '*Claude*' -ErrorAction SilentlyContinue)[0]; $n = @(Get-Process -Name 'claude' -ErrorAction SilentlyContinue)
  if ($c) { $m = ''; try { $m = [IO.File]::ReadAllText((Join-Path $c.InstallLocation 'AppxManifest.xml')) } catch {}; $r += "claude: tienda $($c.Version), puede subir $([int]($m -match 'allowElevation')), completa $([int]($m -match 'runFullTrust')), alias $([int](Test-Path (Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\claude.exe')))" } else { $r += "claude: suelta $([int](Test-Path (Join-Path $env:LOCALAPPDATA 'AnthropicClaude\claude.exe')))" }
  $r[-1] += ", abiertos $($n.Count) nivel $(if ($n.Count) { ($n | ForEach-Object { [NmN]::Alto($_.Id) } | Select-Object -Unique) -join '/' })"
  $t = @(Get-ScheduledTask -TaskName 'Novamotos*' -ErrorAction SilentlyContinue); $r += "tareas: $(($t | ForEach-Object { ($_.TaskName -replace '^Novamotos - ', '') + ':' + $_.Principal.RunLevel }) -join ', ')"
  foreach ($d in (SnDirs)) {
    $e = Join-Path $d 'sicarlauch.exe'; $h = (Get-Date).AddDays(-20); $w = @{}
    foreach ($s in @(Get-ChildItem $d -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'db' })) { $k = $(if ($s.PSIsContainer) { @(Get-ChildItem $s.FullName -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $h }) } else { @($s | Where-Object { $_.LastWriteTime -gt $h }) }); if ($k.Count) { $w[$(if ($s.PSIsContainer) { $s.Name } else { '(suelto)' + $s.Extension })] += $k.Count } }
    $r += "$(Split-Path -Leaf $d): pide $(SnPide $e), java $(SnPide (Join-Path $d 'jre8\bin\javaw.exe')), $([int]((Get-Item $e).Length / 1KB)) KB, escribe en: $(($w.Keys | Sort-Object | Select-Object -First 12 | ForEach-Object { "$_=$($w[$_])$(if (Test-Path (Join-Path $d $_)) { '/' + [int][NmN]::Escribe((Join-Path $d $_)) })" }) -join ', ')"
  }
  return $r
}
$script:SnAt = [datetime]::MinValue; $script:SnRev = [datetime]::MinValue; $script:SnDij = ''; $script:SnMo = ''; $script:SnVez = @(); $script:SnNo = [datetime]::MinValue
# Un chat no puede restaurar SICAR por su cuenta. Deja «sicar al frente.txt» en Descargas, el programa lo pone al frente y le contesta en «sicar al frente respuesta.txt». Nunca mientras alguien usa la compu
$script:SnOj = [datetime]::MinValue; $script:SnPed = $null; $script:SnEsp = $null; $script:SnTi = @{}; $script:SnTAt = [datetime]::MinValue
function SnDesc { if ($env:NM_DESC) { return $env:NM_DESC }; $x = ''; try { $x = [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders').'{374DE290-123F-4565-9164-39C4925E467B}' } catch {}; if (-not $x) { $x = Join-Path $env:USERPROFILE 'Downloads' }; return $x }
function SnDice($x) { $script:SnPed = $null; $script:SnEsp = $null; Log "sicar al frente: $x"; try { [IO.File]::WriteAllText((Join-Path (SnDesc) 'sicar al frente respuesta.txt'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " $x`r`n") } catch { Log "sicar al frente: no se pudo contestar ($($_.Exception.Message))" } }
function SnOjo {
  if ((Get-Date) -lt $script:SnOj) { return }; $script:SnOj = (Get-Date).AddSeconds(3); $rs = Join-Path $D 'sicar-frente-res.txt'
  if (Test-Path $rs) { $x = [IO.File]::ReadAllText($rs); Remove-Item $rs -Force; SnDice $x }
  elseif ($script:SnEsp -and (Get-Date) -gt $script:SnEsp) { Remove-Item (Join-Path $D 'sicar-frente.txt') -Force -ErrorAction SilentlyContinue; SnDice "no contesto la tarea; $(SnEstado)" }
  $p = @(Get-ChildItem (SnDesc) -Filter 'sicar al frente*.txt' -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*respuesta*' })
  if ($p.Count -and -not $script:SnEsp) {
    if (-not $script:SnPed) { $script:SnPed = Get-Date; Remove-Item (Join-Path (SnDesc) 'sicar al frente respuesta.txt') -Force -ErrorAction SilentlyContinue; Log 'sicar al frente: lo pide un chat' }
    $q = 99999; try { $q = [NmF]::Quieto() } catch {}; $us = $q -lt $(if ($env:NM_QUIETO) { [int]$env:NM_QUIETO } else { 45 }); $mi = ((Get-Date) - $script:SnPed).TotalMinutes
    if ($us -and $mi -lt $(if ($env:NM_ESPERA) { [double]$env:NM_ESPERA } else { 10 })) { return }
    $p | Remove-Item -Force
    if ($us) { SnDice "hay alguien usando la compu y no se toco nada; $(SnEstado)" }
    elseif ($script:SnMo -eq 'no' -or -not (SnListo)) { SnDice "falta el permiso de administrador en esta compu; $(SnEstado)" }
    else { [IO.File]::WriteAllText((Join-Path $Prog 'claude-sicar.txt'), 'x'); [IO.File]::WriteAllText((Join-Path $D 'sicar-frente.txt'), 'x'); $script:SnEsp = (Get-Date).AddSeconds(45); Start-ScheduledTask -TaskName $SnTa }
  }
  $li = @(Get-ChildItem (SnDesc) -Filter 'sicar listo*.txt' -File -ErrorAction SilentlyContinue); if ($li.Count) { $li | Remove-Item -Force; Remove-Item (Join-Path $Prog 'claude-sicar.txt') -Force -ErrorAction SilentlyContinue; Log 'sicar al frente: el chat ya acabo' }
  if ((Get-Date) -ge $script:SnTAt) {   # para saber si su titulo dice en que pantalla estan (Fer: ofrecer ayuda al entrar a Compras). Solo la palabra del menu, nunca el titulo
    $script:SnTAt = (Get-Date).AddSeconds(20)
    foreach ($h in (SnVent)) { $t = [NmV]::Titulo($h); $w = @('compra', 'venta', 'factura', 'cliente', 'nota de cr', 'usuario' | Where-Object { $t -like "*$_*" }) -join '+'; if (-not $w) { $w = "ninguna palabra, $($t.Length) letras" }; if (-not $script:SnTi[$w]) { $script:SnTi[$w] = 1; if ($script:SnTi.Count -le 12) { Log "sicar titulo: $w" } } }
  }
}
function SnVuelta {   # la llama el agente. Si alguien acaba de abrir a Claude normal (o lo abrio Windows al prender), se cambia por el de administrador en ese momento; si ya lleva rato abierto no se toca, para no cortar a nadie
  try { SnOjo } catch { if ($script:SnOjE -ne $_.Exception.Message) { $script:SnOjE = $_.Exception.Message; Log "sicar al frente: $($_.Exception.Message)" } }
  if ((Get-Date) -lt $script:SnAt) { return }; $script:SnAt = (Get-Date).AddSeconds(4)
  if ((Get-Date) -ge $script:SnRev) {
    $script:SnRev = (Get-Date).AddMinutes(20); $script:SnMo = ''; try { $script:SnMo = [string](([IO.File]::ReadAllText((Join-Path $Prog 'datos.json')) | ConvertFrom-Json).claude_alto.([string]$cfg.suc)) } catch {}
    if (-not $script:SnFi) { $script:SnFi = 1; foreach ($z in (SnFicha)) { Log "sicar ficha: $z" } }
    $t = "$(if ($script:SnMo -eq 'no') { 'apagado desde el CRM' } elseif (SnListo) { 'con permiso' } else { 'falta el permiso' }) | " + (@(SnDiag) -join ' || '); if ($t -ne $script:SnDij) { $script:SnDij = $t; Log "sicar nivel: $t" }
  }
  if ($script:SnMo -eq 'no' -or -not (SnListo)) { return }
  $se = (Get-Process -Id $PID).SessionId; $ps = @(Get-Process -Name $(if ($cfg.claude_proc) { [string]$cfg.claude_proc } else { 'claude' }) -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $se }); if (-not $ps.Count) { return }
  if (@($ps | Where-Object { [NmN]::Alto($_.Id) -eq 1 }).Count) { return }; $ed = ((Get-Date) - ($ps | Sort-Object StartTime | Select-Object -First 1).StartTime).TotalSeconds; if ($ed -lt 3 -or (CompraOcupada)) { return }
  if ($ed -gt 240 -or (Get-Date) -lt $script:SnNo) {   # ya llevaba rato abierto normal (28-dic, Lerma: no subio a la primera): se cambia cuando llevan 10 min sin usar la compu, una vez al dia y nunca a la hora del corte
    $h = Get-Date; $hf = Join-Path $D 'claude-alto.txt'; $q = 0; try { $q = [NmF]::Quieto() } catch {}; $li = $(if ($env:NM_QUIETO) { [int]$env:NM_QUIETO } else { 600 })
    if ($q -lt $li -or (-not $env:NM_QUIETO -and ($h.Hour -lt 9 -or $h.Hour -ge 22 -or ($h.TimeOfDay.TotalMinutes -ge 1080 -and $h.TimeOfDay.TotalMinutes -lt 1160) -or ($h.DayOfWeek -eq 'Sunday' -and $h.TimeOfDay.TotalMinutes -ge 980 -and $h.TimeOfDay.TotalMinutes -lt 1040))) -or ((Test-Path $hf) -and [IO.File]::ReadAllText($hf) -eq $h.ToString('yyyy-MM-dd'))) { return }
    [IO.File]::WriteAllText($hf, $h.ToString('yyyy-MM-dd')); Log 'sicar nivel: nadie usa la compu, se cambia a Claude'; Start-ScheduledTask -TaskName $SnTa; $script:SnAt = $h.AddSeconds(170); return
  }
  $script:SnVez = @($script:SnVez | Where-Object { ((Get-Date) - $_).TotalMinutes -lt 30 }) + (Get-Date); if ($script:SnVez.Count -gt 2) { $script:SnVez = @(); $script:SnNo = (Get-Date).AddHours(6); Log 'sicar nivel: Claude no se queda como administrador, se deja normal por hoy'; return }
  Log 'sicar nivel: Claude abrio normal, se cambia'; Start-ScheduledTask -TaskName $SnTa; $script:SnAt = (Get-Date).AddSeconds(170)
}
