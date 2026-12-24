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
$v.paso = $Paso; Turno; $script:W.Topmost = $true
$fin = (Get-Date).AddSeconds(3)
$tt = New-Object Windows.Threading.DispatcherTimer; $tt.Interval = [TimeSpan]::FromMilliseconds(2500)
$tt.add_Tick({ $tt.Stop()
  $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size)
  $q = New-Object Drawing.Rectangle ([int]$script:W.Left), ([math]::Max(0, [int]$script:W.Top)), ([int]$script:W.ActualWidth), ([math]::Min($b.Height, [int]$script:W.ActualHeight))
  $m = New-Object IO.MemoryStream; $i.Clone($q, $i.PixelFormat).Save($m, [Drawing.Imaging.ImageFormat]::Png); $x = [Convert]::ToBase64String($m.ToArray())
  for ($k = 0; $k -lt $x.Length; $k += 4000) { Write-Host ("FOTO|$Nombre|" + $x.Substring($k, [math]::Min(4000, $x.Length - $k))) }
  Write-Host "$Nombre pantalla $($b.Width)x$($b.Height) cuadro $($q.Width)x$($q.Height)"; [Environment]::Exit(0) })
$tt.Start(); [void]$app.Run()
# 2
# 3
# 4
# 5
# 6
# 7
