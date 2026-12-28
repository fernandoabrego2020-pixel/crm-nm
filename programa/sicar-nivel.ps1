# sicar-nivel.ps1 - Novamotos: que Claude siempre pueda usar SICAR (Fer 28-dic)
# SICAR abria como administrador y Windows no deja que Claude (normal) toque un programa de administrador. Aqui se le quita ESE nivel a SICAR en esta cuenta de Windows (no se sube el de Claude).
# No toca la base ni los archivos de SICAR. Se regresa solo si SICAR no abre bien, o a distancia con «sicar_normal» en datos.json. Lo usan agente.ps1 y compra.ps1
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
$SnB = $(if ($Base) { $Base } else { $D }); $SnF = Join-Path $SnB 'sicar-nivel.json'; $SnK = 'HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'; $SnKM = $SnK -replace '^HKCU', 'HKLM'
function SnDirs { $r = @(); foreach ($x in $(if ($env:NM_SICAR) { $env:NM_SICAR } else { @(${env:ProgramFiles(x86)}, $env:ProgramFiles, 'C:\') })) { if ($x -and (Test-Path $x)) { $r += @(Get-ChildItem $x -Directory -Filter 'SICAR*' -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'sicarlauch.exe') } | ForEach-Object { $_.FullName }) } }; return @($r | Select-Object -Unique) }
function SnExes($d) { return @('sicarlauch.exe', 'jre8\bin\javaw.exe', 'jre8\bin\java.exe' | ForEach-Object { Join-Path $d $_ } | Where-Object { Test-Path $_ }) }
function SnProcs { $ds = @(SnDirs); return @(Get-Process -Name 'javaw', 'sicarlauch' -ErrorAction SilentlyContinue | Where-Object { $u = [NmN]::Ruta($_.Id); $u -and @($ds | Where-Object { $u.StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase) }).Count }) }
function SnClaude { $n = 'claude'; if ($Proc) { $n = $Proc }; $c = @(Get-Process -Name $n -ErrorAction SilentlyContinue); if (-not $c.Count) { return 0 }; return [int](@($c | Where-Object { [NmN]::Alto($_.Id) -eq 1 }).Count -gt 0) }
function SnAlto { if (SnClaude) { return $false }; return [bool]@(SnProcs | Where-Object { [NmN]::Alto($_.Id) -eq 1 }).Count }   # SICAR abierto arriba de Claude
function SnLee { if (Test-Path $SnF) { try { return ([IO.File]::ReadAllText($SnF) | ConvertFrom-Json) } catch {} }; return $null }
function SnMarca($k, $e) { try { return [string](Get-ItemProperty -Path $k -Name $e -ErrorAction Stop).$e } catch { return '' } }
function SnIconos($ds) {   # accesos directos con la casilla «Ejecutar como administrador»
  $sh = New-Object -ComObject WScript.Shell; $r = @()
  foreach ($c in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'), [Environment]::GetFolderPath('StartMenu'), [Environment]::GetFolderPath('CommonStartMenu'), (Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'))) {
    if (-not $c -or -not (Test-Path $c)) { continue }
    foreach ($f in (Get-ChildItem $c -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue)) { try { $u = [string]$sh.CreateShortcut($f.FullName).TargetPath; if ($u -and @($ds | Where-Object { $u.StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase) }).Count) { $b = [IO.File]::ReadAllBytes($f.FullName); if ($b.Length -gt 22 -and ($b[21] -band 0x20)) { $r += $f.FullName } } } catch {} }
  }
  return $r
}
function SnIcono($f, $si) { $b = [IO.File]::ReadAllBytes($f); $b[21] = $(if ($si) { $b[21] -bor 0x20 } else { $b[21] -band 0xDF }); [IO.File]::WriteAllBytes($f, $b) }
function SnBase($d) {   # la base de SICAR debe vivir en un servicio de Windows: si la prende el mismo SICAR, sin administrador no podria abrirla
  if (-not (Test-Path (Join-Path $d 'db'))) { return 'en otra compu' }
  $s = @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { [string]$_.PathName -match 'mysql|mariadb' -and ([string]$_.PathName).ToLower().Contains($d.ToLower() + '\') -and $_.State -eq 'Running' }); if ($s.Count) { return 'servicio' }; return ''
}
function SnPuede($d) { if (-not [NmN]::Escribe($d)) { return 'no puede escribir en su carpeta' }; if (-not (SnBase $d)) { return 'su base no es un servicio' }; return '' }
function SnPon {
  $ds = @(SnDirs); if (-not $ds.Count) { return 'no hay SICAR' }; $no = @($ds | ForEach-Object { $x = SnPuede $_; if ($x) { "$(Split-Path -Leaf $_): $x" } }); if ($no.Count) { return ('no se cambia: ' + ($no -join '; ')) }
  $j = SnLee; $an = @{}; if ($j.antes) { foreach ($p in $j.antes.PSObject.Properties) { $an[$p.Name] = [string]$p.Value } }; $ic = @($j.iconos | Where-Object { $_ }); $n = 0; if (-not (Test-Path $SnK)) { New-Item $SnK -Force | Out-Null }
  foreach ($e in @($ds | ForEach-Object { SnExes $_ })) { $m = SnMarca $SnK $e; if ($m -match 'RUNASINVOKER') { continue }; if (-not $an.ContainsKey($e)) { $an[$e] = $m }; $v = '~ ' + ((@(($m -replace '^~\s*', '') -split '\s+' | Where-Object { $_ -and $_ -ne 'RUNASADMIN' }) + 'RUNASINVOKER') -join ' '); New-ItemProperty $SnK -Name $e -Value $v -Force | Out-Null; $n++ }
  $fal = @(); foreach ($f in (SnIconos $ds)) { try { SnIcono $f $false; $ic += $f; $n++ } catch { $fal += (Split-Path -Leaf $f) } }
  $ar = Join-Path $env:LOCALAPPDATA 'Novamotos\arranque.ps1'; foreach ($a in @($ar, (Join-Path $env:ProgramData 'Novamotos\arranque.ps1'))) { try { if (Test-Path $a) { $t = [IO.File]::ReadAllText($a); $q = 'Start-Process -FilePath $sicar;'; if ($t.Contains($q)) { [IO.File]::WriteAllText($a, $t.Replace($q, "Start-Process explorer.exe -ArgumentList ('`"' + `$sicar + '`"');"), (New-Object Text.UTF8Encoding $true)); $n++ } } } catch { $fal += 'arranque' } }
  [IO.File]::WriteAllText($SnF, (@{ puesto = 1; antes = $an; iconos = @($ic | Select-Object -Unique) } | ConvertTo-Json -Compress -Depth 4))
  return $(if ($n) { "listo ($n cambios)" } else { 'ya estaba' }) + $(if ($fal.Count) { '; iconos que piden administrador y no se pudieron cambiar: ' + ($fal -join ', ') })
}
function SnQuita($por) {   # deja todo como estaba
  $j = SnLee; if (-not $j -or -not $j.puesto) { return $false }
  foreach ($p in $j.antes.PSObject.Properties) { if ([string]$p.Value) { New-ItemProperty $SnK -Name $p.Name -Value ([string]$p.Value) -Force | Out-Null } else { Remove-ItemProperty $SnK -Name $p.Name -ErrorAction SilentlyContinue } }
  foreach ($f in @($j.iconos)) { try { if ($f -and (Test-Path $f)) { SnIcono $f $true } } catch {} }
  [IO.File]::WriteAllText($SnF, (@{ puesto = 0; por = $por; at = (Get-Date).ToString('s') } | ConvertTo-Json -Compress)); return $true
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
$script:SnAt = [datetime]::MinValue; $script:SnDij = ''; $script:SnVis = @{}; $script:SnCae = @()
function SnVuelta {   # la llama el agente
  if ((Get-Date) -lt $script:SnAt) { return }; $script:SnAt = (Get-Date).AddSeconds(15); $j = SnLee
  if ($j -and $j.puesto) {   # si con el nivel normal SICAR se cierra solo a los pocos segundos, dos veces, se regresa a como estaba
    $vi = @{}; foreach ($p in (SnProcs)) { if ($p.ProcessName -eq 'javaw' -and [NmN]::Alto($p.Id) -eq 0) { $vi["$($p.Id)"] = $(if ($script:SnVis["$($p.Id)"]) { $script:SnVis["$($p.Id)"] } else { Get-Date }) } }
    foreach ($k in @($script:SnVis.Keys)) { if (-not $vi.ContainsKey($k) -and ((Get-Date) - $script:SnVis[$k]).TotalSeconds -lt 40) { $script:SnCae += (Get-Date) } }; $script:SnVis = $vi; $script:SnCae = @($script:SnCae | Where-Object { ((Get-Date) - $_).TotalMinutes -lt 10 })
    if ($script:SnCae.Count -ge 2) { $script:SnCae = @(); if (SnQuita 'se cerraba solo') { Log 'sicar nivel: se cerraba solo, se regreso a como estaba' }; return }
  }
  if ((Get-Date) -lt $script:SnRev) { return }; $script:SnRev = (Get-Date).AddMinutes(20)
  $mo = ''; try { $mo = [string](([IO.File]::ReadAllText((Join-Path $Prog 'datos.json')) | ConvertFrom-Json).sicar_normal.([string]$cfg.suc)) } catch {}
  $x = $(if ($mo -eq 'no') { if (SnQuita 'desde el CRM') { 'se regreso a como estaba' } else { 'apagado' } } elseif ($j -and -not $j.puesto -and $mo -ne 'otra') { "se quito antes ($($j.por))" } else { SnPon })
  if (-not $script:SnFi) { $script:SnFi = 1; foreach ($z in (SnFicha)) { Log "sicar ficha: $z" } }
  $t = ($x + ' | ' + (@(SnDiag) -join ' || ')); if ($t -ne $script:SnDij) { $script:SnDij = $t; Log "sicar nivel: $t" }
}
$script:SnRev = [datetime]::MinValue
