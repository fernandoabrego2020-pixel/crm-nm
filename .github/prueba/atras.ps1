$ErrorActionPreference = 'Stop'; $script:mal = 0
[IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'), 'x')
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
$R = $env:GITHUB_WORKSPACE; $Sal = Join-Path $R 'salida'; New-Item -ItemType Directory -Force $Sal | Out-Null
function Ok($c, $t) { if ($c) { Write-Host "OK    $t" } else { Write-Host "FALLA $t"; $script:mal++ } }
function Espera([scriptblock]$c, $s = 30) { $t = Get-Date; while (((Get-Date) - $t).TotalSeconds -lt $s) { try { if (& $c) { return $true } } catch {}; Start-Sleep -Milliseconds 400 }; return $false }
function Foto($n) { Start-Sleep -Milliseconds 500; $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0, 0, 0, 0, $i.Size); $i.Save((Join-Path $Sal "$n.png")) }
$B = Join-Path $env:RUNNER_TEMP 'compra'; $P = Join-Path $B 'programa'; New-Item -ItemType Directory -Force $P | Out-Null; Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force
[IO.File]::WriteAllText((Join-Path $B 'cfg.json'), '{"suc":"lerma","tok":"tok-de-prueba","url":"http://127.0.0.1:8124/","claude_proc":"msedge"}')
$FMod = Join-Path $env:RUNNER_TEMP 'modo.txt'; [IO.File]::WriteAllText($FMod, 'normal'); $pl = Join-Path $env:RUNNER_TEMP 'pedidos.txt'
Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\claude-falso.py'), $FMod) -WindowStyle Hidden; Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\mock.py'), $pl) -WindowStyle Hidden
$edge = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'
$ab = Join-Path $env:RUNNER_TEMP 'abre.ps1'; [IO.File]::WriteAllText($ab, "param(`$u)`r`nStart-Process '$edge' -ArgumentList @('--no-first-run','--user-data-dir=$($env:RUNNER_TEMP)\perfil',('--app=http://127.0.0.1:8125/c?u=' + [Uri]::EscapeDataString(`$u)))`r`nif (Test-Path '$($env:RUNNER_TEMP)\mini.txt') { Add-Type -Name W -Namespace N -MemberDefinition '[DllImport(`"user32.dll`")]public static extern bool ShowWindow(IntPtr h,int n);'; for (`$i = 0; `$i -lt 80; `$i++) { `$w = @(Get-Process msedge -ErrorAction SilentlyContinue | Where-Object { `$_.MainWindowHandle -ne 0 }); if (`$w.Count) { `$w | ForEach-Object { [void][N.W]::ShowWindow(`$_.MainWindowHandle, 6) }; break }; Start-Sleep -Milliseconds 60 } }")
New-Item 'HKCU:\Software\Classes\claude\shell\open\command' -Force | Out-Null; Set-ItemProperty 'HKCU:\Software\Classes\claude' '(default)' 'URL:claude'; Set-ItemProperty 'HKCU:\Software\Classes\claude' 'URL Protocol' ''
Set-ItemProperty 'HKCU:\Software\Classes\claude\shell\open\command' '(default)' "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ab`" `"%1`""
$k = 0
function Pide($modo) { Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep 1; [IO.File]::WriteAllText($FMod, $modo); $script:k++; $script:id = 'C17665400' + (10000 + $script:k); [IO.File]::WriteAllText((Join-Path $P 'compra-pedida.json'), "{`"id`":`"$($script:id)`",`"digitos`":`"1371, 5678`",`"suc`":`"Lerma`"}") }
function Lee($f) { if (Test-Path $f) { return [IO.File]::ReadAllText($f) }; return '' }
function Dijo($st) { return (Lee $pl) -match ('"id": "' + $script:id + '"') -and ((Get-Content $pl | Where-Object { $_ -match $script:id -and $_ -match ('"st": "' + $st + '"') }).Count -ge 1) }

[IO.File]::WriteAllText("$($env:RUNNER_TEMP)\mini.txt", '1')
function Corre($src, $tit) {
  Copy-Item $src (Join-Path $P 'compra.ps1') -Force; Remove-Item (Join-Path $P 'compra.log') -Force -ErrorAction SilentlyContinue; Pide 'normal'
  $pr = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $P 'compra.ps1')) -WindowStyle Hidden -PassThru
  $r = Espera { (Dijo 'enviado') -or (Dijo 'fallo') } 130; $bien = Dijo 'enviado'; Write-Host "== $tit -> $(if ($bien) { 'ENVIADO' } else { 'NO ABRE' })"; Get-Content (Join-Path $P 'compra.log'); Foto ("m-" + ($tit -replace '\W', '')); if (-not $pr.HasExited) { Stop-Process -Id $pr.Id -Force }; Remove-Item (Join-Path $P 'compra-estado.json') -Force -ErrorAction SilentlyContinue; return $bien
}
Copy-Item (Join-Path $R 'programa\compra.ps1') "$($env:RUNNER_TEMP)\nueva.ps1" -Force
$v = @(Corre (Join-Path $R '.github\prueba\compra-antes.ps1') 'antes minimizado')[-1]
$n = @(Corre "$($env:RUNNER_TEMP)\nueva.ps1" 'nueva minimizado')[-1]
Write-Host "antes=$v nueva=$n"; Ok $n 'con Claude minimizado la version nueva si lo escribe y lo manda'
$l = [IO.File]::ReadAllText("$FMod.log"); Ok ($l -match 'Fer picó' -and $l -match 'CLAVE=Fer') 'el texto nuevo llega completo'
Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
[IO.File]::WriteAllText((Join-Path $P 'compra-pedida.json'), '{"id":"C1766540088888","digitos":"1371","suc":"Santiago","quien":"Santiago Juan Carlos","k":"Santiago-Juan-Carlos","primera":1}'); $script:id = 'C1766540088888'
$pr = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-Sta', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $P 'compra.ps1')) -WindowStyle Hidden -PassThru; Ok (Espera { Dijo 'enviado' } 90) 'compra de un gerente: se manda'; $l = [IO.File]::ReadAllText("$FMod.log"); Ok ($l -match 'Santiago Juan Carlos picó' -and $l -match 'SUCURSAL=Santiago' -and $l -match 'CLAVE=Santiago-Juan-Carlos' -and $l -match 'torre/tcomp\|Santiago-Juan-Carlos') 'con su nombre, su agencia y su clave'
Stop-Process -Id $pr.Id -Force -ErrorAction SilentlyContinue; Write-Host "FALLAS: $($script:mal)"; if ($script:mal) { exit 1 }
