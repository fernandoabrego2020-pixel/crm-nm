$ErrorActionPreference = 'Stop'; $mal = 0
function Ok($n, $c) { if ($c) { "OK   $n" } else { $script:mal++; "MAL  $n" } }
Remove-Item C:\pg -Recurse -Force -ErrorAction SilentlyContinue; [void](New-Item C:\pg\programa -ItemType Directory -Force); Copy-Item programa\asistente.ps1, programa\graba.ps1, programa\datos.json C:\pg\programa
. C:\pg\programa\asistente.ps1 -SoloFunciones
Ok 'graba.ps1 cargo' ('NmG' -as [type])
Add-Type -AssemblyName System.Windows.Forms
$F = New-Object Windows.Forms.Form; $F.Text = 'Galgo prueba'; $F.Width = 1000; $F.Height = 640; $F.StartPosition = 'Manual'; $F.Left = 10; $F.Top = 10; $F.TopMost = $true; $F.BackColor = 'White'
$a = New-Object Windows.Forms.TextBox; $a.Left = 40; $a.Top = 60; $a.Width = 400; $a.Font = New-Object Drawing.Font 'Arial', 20; $a.Text = 'NOMBRE VISIBLE'; $F.Controls.Add($a)
$b = New-Object Windows.Forms.TextBox; $b.Left = 40; $b.Top = 200; $b.Width = 400; $b.Font = New-Object Drawing.Font 'Arial', 20; $b.Text = 'SECRETO 4821'; $F.Controls.Add($b)
$F.Show(); $F.Activate(); function Aire($n) { for ($i = 0; $i -lt $n; $i++) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 } }; Aire 15; [void][NmA]::Vuelve($F.Handle); Aire 5
$ea = $AE::FromHandle($a.Handle); $eb = $AE::FromHandle($b.Handle)
function P($id, $esp, $pw) { return @{ h = $F.Handle; fin = 'GALGO'; paso = @{ id = $id; espera = $esp }; campos = @(@{ e = $ea; n = 'Nombre'; id = ''; pw = $false }, @{ e = $eb; n = 'Campo'; id = ''; pw = $pw }) } }
$D = 'C:\pg\grabaciones'
Graba (P 'curp' '' $true); Ok 'sin consulta no graba' (-not (Test-Path "$D\*.avi"))
Empieza @{ fin = 'GALGO'; paso = @{ id = 'curp' } }
Graba (P 'sesion' 'iniciar sesion' $true); Ok 'donde se inicia sesion no graba' (-not (Test-Path "$D\*.avi"))
[void](New-Item $D -ItemType Directory -Force); [IO.File]::WriteAllText("$D\vieja.avi", 'x'); (Get-Item "$D\vieja.avi").LastWriteTime = (Get-Date).AddDays(-8)
for ($i = 1; $i -le 6; $i++) { $a.Text = "CLIENTE PASO $i"; Aire 11; Graba (P 'curp' '' $true) }
$g = $script:Gra; Ok 'guardo un cuadro por cambio' ($g.Cuadros -eq 6); "     cuadros: $($g.Cuadros), bytes: $($g.Bytes)"
Aire 11; Graba (P 'curp' '' $true); Ok 'si no cambia nada no guarda' ($g.Cuadros -eq 6)
$b.Text = '771199'; $a.Text = 'PANTALLA DEL CODIGO'; Aire 11; Graba (P 'nip' 'el codigo del cliente' $false); Ok 'en la pantalla del codigo si graba' ($g.Cuadros -eq 7)
$o = New-Object Windows.Forms.Form; $o.Text = 'WhatsApp'; $o.TopMost = $true; $o.Show(); $o.Activate(); Aire 8; [void][NmA]::Vuelve($o.Handle); Aire 4; $a.Text = 'NO DEBE SALIR'; Graba (P 'curp' '' $true); Ok 'con otra ventana al frente no graba' ($g.Cuadros -eq 7); $o.Close(); Aire 5; [void][NmA]::Vuelve($F.Handle); Aire 5
Ok 'borro la de hace 8 dias' (-not (Test-Path "$D\vieja.avi"))
Termina; $v = @(Get-ChildItem "$D\*.avi"); Ok 'al terminar queda un video cerrado' ($v.Count -eq 1 -and $v[0].Length -gt 20000 -and -not $script:Gra)
$z = [IO.File]::ReadAllBytes($v[0].FullName); $b64 = [Convert]::ToBase64String($z); for ($i = 0; $i -lt $b64.Length; $i += 3000) { 'B64:' + $b64.Substring($i, [Math]::Min(3000, $b64.Length - $i)) }; Ok 'cabecera con 7 cuadros' ([BitConverter]::ToInt32($z, 48) -eq 7 -and [BitConverter]::ToInt32($z, 140) -eq 7 -and [BitConverter]::ToUInt32($z, 4) -eq $z.Length - 8)
Empieza @{ fin = 'ATRATO'; paso = @{ id = 'registro' } }; $script:GraAt = [datetime]::MinValue; $a.Text = 'OTRO CLIENTE'; Aire 5; $q = P 'registro' '' $true; $q.fin = 'ATRATO'; Graba $q; Empieza @{ fin = 'GALGO'; paso = @{ id = 'curp' } }; Ok 'otro cliente, otra grabacion' (@(Get-ChildItem "$D\*atrato.avi").Count -eq 1)
$t = [Diagnostics.Stopwatch]::StartNew(); $n = 0; for ($i = 0; $i -lt 10; $i++) { $a.Text = "RAPIDO $i"; Aire 1; $script:GraAt = [datetime]::MinValue; $s = [Diagnostics.Stopwatch]::StartNew(); Graba (P 'curp' '' $true); $n += $s.ElapsedMilliseconds }; "     tarda $([int]($n / 10)) ms por cuadro"; Ok 'no estorba (menos de 400 ms)' ($n / 10 -lt 400)
GrabaFin; $script:GraAt = [datetime]::MinValue; $GraD = 'C:\pg\programa\asistente.ps1\x'; $roto = $false; try { Graba (P 'curp' '' $true) } catch { $roto = $true }; Ok 'si no puede grabar, el asistente sigue' (-not $roto -and $script:GraMal)
"MALAS: $mal"; exit $mal
