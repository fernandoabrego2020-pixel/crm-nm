# fotos del mismo cuadro dibujado de varias formas, en monitor normal (100%)
param($Archivo, $Nombre, $Paso = 'datos')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
. $Archivo -SoloFunciones
$app = New-Object Windows.Application; $app.ShutdownMode = 'OnExplicitShutdown'
Ventana
# Fondo de foto
$ff = New-Object Windows.Window; $ff.WindowStyle = 'None'; $ff.WindowState = 'Maximized'; $ff.Background = '#FFE9EEF1'; $ff.ShowInTaskbar = $false; $ff.Show()
$v = NuevaVenta @{ fol = 'X1'; articulo = 'M'; cliente = 'C'; precio = 32900.0; enganche = 3000.0; prueba = $true }
$tira = $Paso -eq 'tira'; if ($tira) { $Paso = 'verde' }
try { Calienta } catch { Write-Host "calienta: $($_.Exception.Message)" }
$v.paso = $Paso; Turno; # colocar
 $script:W.Topmost = $true
$fin = (Get-Date).AddSeconds(3)
$tt = New-Object Windows.Threading.DispatcherTimer; $tt.Interval = [TimeSpan]::FromMilliseconds(2500)
$tt.add_Tick({ $tt.Stop()
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size)
  $q = New-Object Drawing.Rectangle ([int]$script:W.Left), ([math]::Max(0, [int]$script:W.Top)), ([int]$script:W.ActualWidth), ([math]::Min($b.Height, [int]$script:W.ActualHeight))
  $m = New-Object IO.MemoryStream; $i.Clone($q, $i.PixelFormat).Save($m, [Drawing.Imaging.ImageFormat]::Png); $x = [Convert]::ToBase64String($m.ToArray())
  for ($k = 0; $k -lt $x.Length; $k += 4000) { Write-Host ("FOTO|$Nombre|" + $x.Substring($k, [math]::Min(4000, $x.Length - $k))) }
  Write-Host "$Nombre pantalla $($b.Width)x$($b.Height) cuadro $($q.Width)x$($q.Height)"; [Environment]::Exit(0) })
if ($tira) {   # cuadros seguidos del cambio, tomados desde otro hilo
  $tt.Interval = [TimeSpan]::FromMilliseconds(6000)
  $script:fot = [PowerShell]::Create(); [void]$script:fot.AddScript({ param($x, $y, $an, $al)
      Add-Type -AssemblyName System.Drawing; $r = New-Object Drawing.Bitmap ([int]($an / 2) * 4), ([int]($al / 2) * 2); $g2 = [Drawing.Graphics]::FromImage($r); $L = @(); $t0 = [Diagnostics.Stopwatch]::StartNew(); $ti = @()
      foreach ($k in 0..7) { $i = New-Object Drawing.Bitmap $an, $al; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen($x, $y, 0, 0, $i.Size); $L += $i; $ti += $t0.ElapsedMilliseconds; Start-Sleep -Milliseconds 25 }
      foreach ($k in 0..7) { $g2.DrawImage($L[$k], [int](($k % 4) * [int]($an / 2)), [int]([math]::Floor($k / 4) * [int]($al / 2)), [int]($an / 2), [int]($al / 2)) }
      $m = New-Object IO.MemoryStream; $r.Save($m, [Drawing.Imaging.ImageFormat]::Png); return @{ b = [Convert]::ToBase64String($m.ToArray()); t = ($ti -join ',') } }).AddArgument([int]$script:W.Left).AddArgument([math]::Max(0, [int]$script:W.Top)).AddArgument([int]$script:W.ActualWidth).AddArgument([int]$script:W.ActualHeight)
  $t3 = New-Object Windows.Threading.DispatcherTimer; $t3.Interval = [TimeSpan]::FromMilliseconds(2500)
  $t3.add_Tick({ $t3.Stop(); $script:hf = $script:fot.BeginInvoke(); Start-Sleep -Milliseconds 60; $sw = [Diagnostics.Stopwatch]::StartNew(); Pasa 'datos'; Write-Host "cambio de cuadro en $($sw.ElapsedMilliseconds) ms" }); $t3.Start()
  $t4 = New-Object Windows.Threading.DispatcherTimer; $t4.Interval = [TimeSpan]::FromMilliseconds(5000)
  $t4.add_Tick({ $t4.Stop(); $z = $script:fot.EndInvoke($script:hf)[0]; Write-Host "tiempos $($z.t)"; $x = $z.b; for ($k = 0; $k -lt $x.Length; $k += 4000) { Write-Host ("FOTO|z-tira|" + $x.Substring($k, [math]::Min(4000, $x.Length - $k))) } }); $t4.Start()
}
$tt.Start(); [void]$app.Run()
