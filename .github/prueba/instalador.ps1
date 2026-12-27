$ErrorActionPreference = 'Continue'; $script:mal = 0
[IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'), 'x')
function Ok($c, $t) { if ($c) { Write-Host "OK    $t" } else { Write-Host "FALLA $t"; $script:mal++ } }
function Prende { for ($i = 0; $i -lt 20; $i++) { if (@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'NovamotosImprimir\\agente' }).Count) { return $true }; Start-Sleep 1 }; return $false }
$R = $env:GITHUB_WORKSPACE; $DA = Join-Path $env:LOCALAPPDATA 'NovamotosImprimir'; $sitio = Join-Path $env:RUNNER_TEMP 'sitio'; New-Item -ItemType Directory -Force $sitio, $DA | Out-Null
Copy-Item (Join-Path $R 'programa') $sitio -Recurse -Force; [IO.File]::WriteAllText((Join-Path $sitio 'sicar-subir.ps1'), '# de prueba')
Start-Process python -ArgumentList @('-m', 'http.server', '8123', '--bind', '127.0.0.1', '--directory', $sitio) -WindowStyle Hidden; Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\mock.py'), (Join-Path $env:RUNNER_TEMP 'pedidos.txt')) -WindowStyle Hidden; Start-Sleep 4
$env:NM_URL = 'http://127.0.0.1:8124/'; $env:NM_PAGINA = 'http://127.0.0.1:8123/'; $env:NM_SINPAUSA = '1'; $env:NM_OPCION = '1'; $ig = Join-Path $sitio 'programa\instalar-gerentes.bat'
[IO.File]::WriteAllText((Join-Path $DA 'cfg.json'), ('{"suc":"lerma","tok":"' + ('x' * 48) + '"}')); foreach ($n in 'agente.ps1', 'sicar-subir.ps1') { [IO.File]::WriteAllText((Join-Path $DA $n), 'Start-Sleep 1') }
Write-Host '== solo lectura y ocultos'; foreach ($n in 'agente.ps1', 'sicar-subir.ps1') { (Get-Item (Join-Path $DA $n)).Attributes = 'Hidden,ReadOnly' }
$o = cmd /c "`"$ig`" 2>&1" | Out-String; Write-Host $o; Ok ($o -match 'Listo \(version' -and $o -notmatch 'Sin parte|bloqueados') 'se instala sin preguntar nada'; Ok (Prende) 'queda prendido'
Write-Host '== de otro usuario'; foreach ($n in 'agente.ps1', 'sicar-subir.ps1') { $x = Join-Path $DA $n; & icacls.exe $x /deny '*S-1-1-0:(WD,AD,WEA,WA)' /Q; & icacls.exe $x /setowner '*S-1-5-18' /Q }; & icacls.exe (Join-Path $DA 'agente.ps1')
$tr = ''; try { $z = [IO.File]::Open((Join-Path $DA 'agente.ps1'), 'Open', 'ReadWrite', 'ReadWrite'); $z.Close() } catch { $tr = $_.Exception.Message }; Ok ($tr -match 'denied') "bloqueado de verdad: $tr"
$o = cmd /c "`"$ig`" 2>&1" | Out-String; Write-Host $o; Ok ($o -match 'archivos viejos bloqueados' -and $o -match 'Listo \(version' -and $o -notmatch 'Sin parte') 'los libera y se instala'; Ok (Prende) 'queda prendido'; & icacls.exe (Join-Path $DA 'agente.ps1')
Write-Host '== falla a medias'; $vf = Join-Path $sitio 'programa\compra.ps1'; $bk = [IO.File]::ReadAllBytes($vf); [IO.File]::WriteAllText($vf, 'cortado'); $o = cmd /c "`"$ig`" 2>&1" | Out-String; Write-Host $o; [IO.File]::WriteAllBytes($vf, $bk)
Ok ($o -match 'NO SE TERMINO' -and $o -match 'sigue trabajando como antes') 'lo dice claro'; Ok (Prende) 'y vuelve a prender lo que tenia'
Write-Host '== archivo viejo'; $vj = Join-Path $env:RUNNER_TEMP 'viejo.bat'; [IO.File]::WriteAllText($vj, [IO.File]::ReadAllText($ig).Replace("'Bajando el programa'", "'SOY EL VIEJO'")); $o = cmd /c "`"$vj`" 2>&1" | Out-String; Ok ($o -notmatch 'SOY EL VIEJO' -and $o -match 'Listo \(version') 'baja solo el instalador nuevo'
Write-Host '== agencia equivocada'; $env:NM_OPCION = '2'; $o = cmd /c "`"$ig`" 2>&1" | Out-String; Write-Host $o; Ok ($o -match 'Avisale a Fer' -and $o -match 'Listo \(version' -and [IO.File]::ReadAllText((Join-Path $DA 'cfg.json')) -match 'santiago') 'si se equivocaron de agencia, con abrirlo otra vez se corrige'
Write-Host "FALLAS: $($script:mal)"; if ($script:mal) { exit 1 }
