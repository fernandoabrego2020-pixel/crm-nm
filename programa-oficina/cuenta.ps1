# cuenta.ps1 - Novamotos: de quien es el chat de esta compu (Fer 26-dic: «que cada chat sepa de quien es»)
# Mira SOLO la direccion de la ventana del CRM (termina en «#s=Cuenta|puesto») y anota la cuenta. No lee la pagina, ni otras ventanas, ni otras pestanas; no abre nada ni quita el lugar a lo que esten usando.
# Prende cuando el agente lo pide, tarda un segundo y se apaga. Vive aparte: si algo falla aqui, los cuadros de venta ni se enteran.
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui; $Utf8 = New-Object Text.UTF8Encoding $false
$PagC = 'https://fernandoabrego2020-pixel.github.io/crm-nm/'; try { $x = [IO.File]::ReadAllText((Join-Path $Base 'cfg.json'), $Utf8) | ConvertFrom-Json; if ($x.pagina) { $PagC = [string]$x.pagina } } catch {}
function CuentaDe($url) {   # $null = no es el CRM; '' = es el CRM pero nadie ha entrado
  if (-not ([string]$url).StartsWith($PagC, [StringComparison]::OrdinalIgnoreCase)) { return $null }
  $i = $url.IndexOf('#'); if ($i -lt 0) { return '' }; $m = [regex]::Match($url.Substring($i), '^#(?:.*&)?s=([^&]*)'); if (-not $m.Success) { return '' }
  $t = [Uri]::UnescapeDataString($m.Groups[1].Value); $c = ($t -split '\|')[0].Trim(); if ($c.Length -gt 40 -or $c -notmatch '^[\p{L} .]+$') { return '' }; return $c
}
if ($SoloFunciones) { return }
try { [IO.File]::Delete((Join-Path $Aqui 'cuenta-pide.txt')) } catch {}
Add-Type -TypeDefinition @'
using System;using System.Text;using System.Threading;using System.Collections.Generic;using System.Runtime.InteropServices;
public static class NmK{delegate bool E(IntPtr h,IntPtr l);[DllImport("user32.dll")]static extern bool EnumWindows(E e,IntPtr l);[DllImport("user32.dll")]static extern bool IsWindowVisible(IntPtr h);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 public static IntPtr[] Crm(){var o=new List<IntPtr>();EnumWindows((h,l)=>{if(!IsWindowVisible(h))return true;var c=new StringBuilder(99);GetClassName(h,c,99);if(c.ToString()!="Chrome_WidgetWin_1")return true;var s=new StringBuilder(300);GetWindowText(h,s,300);if(s.ToString().StartsWith("CRM Novamotos"))o.Add(h);return o.Count<4;},IntPtr.Zero);return o.ToArray();}
 public static void Limite(int s){var t=new Thread(()=>{Thread.Sleep(s*1000);Environment.Exit(7);});t.IsBackground=true;t.Start();}}
'@
[NmK]::Limite(15)   # si el navegador no contesta, se apaga solo
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch {}
try {
  $v = @([NmK]::Crm()); if (-not $v.Count) { exit 0 }
  Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes; $AE = [Windows.Automation.AutomationElement]; $VP = [Windows.Automation.ValuePattern]
  $co = New-Object Windows.Automation.PropertyCondition ($AE::ControlTypeProperty, [Windows.Automation.ControlType]::Document); $h = @{}; $vi = $false
  foreach ($w in $v) { for ($k = 0; $k -lt 3; $k++) {   # la primera vez el navegador tarda un poco en decirlo
      $u = ''; try { $d = $AE::FromHandle($w).FindFirst([Windows.Automation.TreeScope]::Descendants, $co); if ($d) { $u = [string]$d.GetCurrentPattern($VP::Pattern).Current.Value } } catch {}
      if ($u) { $c = CuentaDe $u; if ($null -ne $c) { $vi = $true; if ($c) { $h[$c] = 1 } }; break }; Start-Sleep -Milliseconds 700 } }
  if (-not $vi) { exit 0 }
  $q = $(if ($h.Count -eq 1) { [string]@($h.Keys)[0] } else { '' })   # con dos cuentas abiertas a la vez no se adivina
  $f = Join-Path $Aqui 'cuenta.json'; [IO.File]::WriteAllText("$f.parte", (@{ c = $q } | ConvertTo-Json -Compress), $Utf8); if ([IO.File]::Exists($f)) { [IO.File]::Delete($f) }; [IO.File]::Move("$f.parte", $f)
} catch { exit 6 }
exit 0
