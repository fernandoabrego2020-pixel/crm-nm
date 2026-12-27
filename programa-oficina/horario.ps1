# horario.ps1 - Novamotos: lo corren las tareas «Novamotos - prende» (10:00 y 18:30) y «Novamotos - apaga» (23:00)
param([switch]$Prende, [switch]$Apaga, [switch]$Prueba)
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui
function Log($t) { try { [IO.File]::AppendAllText((Join-Path $Base 'equipo.log'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " $t`r`n") } catch {} }
Add-Type -TypeDefinition 'using System;using System.Runtime.InteropServices;public static class NmH{struct L{public uint s,t;}[DllImport("user32.dll")]static extern bool GetLastInputInfo(ref L l);public static double Quieto(){var l=new L{s=8};GetLastInputInfo(ref l);return unchecked((uint)Environment.TickCount-l.t)/60000.0;}[DllImport("kernel32.dll")]public static extern uint SetThreadExecutionState(uint f);}'
if ($Prende) { Log 'prende'; for ($i = 0; $i -lt 4; $i++) { [void][NmH]::SetThreadExecutionState(1); if ($Prueba) { return }; Start-Sleep -Seconds 60 }; return }   # Windows vuelve a dormir una compu que desperto sola a los 2 min si nadie la toca
if ($Apaga) {
  $h = (Get-Date).Hour; if (-not $Prueba -and $h -ge 5 -and $h -lt 23) { return }
  while ([NmH]::Quieto() -lt 10 -and -not $Prueba) { Log 'son las 11 pero la estan usando: espera'; Start-Sleep -Seconds 300; if ((Get-Date).Hour -ge 5 -and (Get-Date).Hour -lt 23) { return } }
  Log 'se apaga (hiberna)'; if (-not $Prueba) { shutdown.exe /h }
}
