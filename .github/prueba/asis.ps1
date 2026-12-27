$ErrorActionPreference='Stop'; $mal=0
function Ok($c,$t){ if($c){Write-Host "BIEN $t"}else{Write-Host "FALLA $t"; $script:mal++} }
$R=(Get-Location).Path; Write-Host "PowerShell $($PSVersionTable.PSVersion)"
foreach($f in Get-ChildItem "$R\programa\*.ps1"){ $e=$null;[void][Management.Automation.Language.Parser]::ParseFile($f.FullName,[ref]$null,[ref]$e); Ok ($e.Count -eq 0) "sintaxis $($f.Name)" }
function Caso($n,$suc,$rol,$mt,$debeQuedar){
  $b=Join-Path $env:TEMP "nm-$n"; if(Test-Path $b){Remove-Item $b -Recurse -Force}; New-Item -ItemType Directory "$b\programa" | Out-Null
  Copy-Item "$R\programa\*" "$b\programa" -Recurse; [IO.File]::WriteAllText("$b\cfg.json",(@{suc=$suc;rol=$rol}|ConvertTo-Json))
  $a="$b\programa\asistente-apagado.txt"; if($mt){[IO.File]::WriteAllText($a,'x');[IO.File]::SetLastWriteTime($a,[datetime]$mt)}
  $p=Start-Process powershell.exe -ArgumentList '-NoProfile','-Sta','-ExecutionPolicy','Bypass','-File',"$b\programa\ventanas.ps1",'-SoloFunciones' -PassThru -Wait -NoNewWindow
  $l=''; if(Test-Path "$b\programa\ventanas.log"){$l=[IO.File]::ReadAllText("$b\programa\ventanas.log")}
  Ok ($p.ExitCode -eq 0 -and (Test-Path $a) -eq $debeQuedar) "$n (apagado queda: $(Test-Path $a), codigo $($p.ExitCode))"
  Ok (($l -match 'prendido a distancia') -eq ([bool]$mt -and -not $debeQuedar)) "$n registro"
}
Caso 'almoloya-vendedor' 'almoloya' 'vendedor' '2026-12-26T14:00:00' $false
Caso 'almoloya-gerente' 'almoloya' 'gerente' '2026-12-26T14:00:00' $true
Caso 'tenancingo-vendedor' 'tenancingo' 'vendedor' '2026-12-26T14:00:00' $true
Caso 'valle-gerente' 'valle' '' '2026-12-26T11:50:00' $true
Caso 'almoloya-vendedor-lo-apaga-despues' 'almoloya' 'vendedor' '2026-12-27T15:00:00' $true
Caso 'almoloya-vendedor-ya-prendido' 'almoloya' 'vendedor' $null $false
# los cuadros completos siguen abriendo (compu de prueba, sin SICAR)
$b=Join-Path $env:TEMP 'nm-completo'; New-Item -ItemType Directory "$b\programa" -Force | Out-Null; Copy-Item "$R\programa\*" "$b\programa" -Recurse; [IO.File]::WriteAllText("$b\cfg.json",'{"suc":"lerma","prueba":1}')
$p=Start-Process powershell.exe -ArgumentList '-NoProfile','-Sta','-ExecutionPolicy','Bypass','-File',"$b\programa\ventanas.ps1" -PassThru -WindowStyle Hidden
for($i=0;$i -lt 90;$i++){Start-Sleep 1; if((Test-Path "$b\programa\cuadros.txt")){break}}; Start-Sleep 8
$l=[IO.File]::ReadAllText("$b\programa\ventanas.log"); Write-Host $l
Ok ($l -match 'listo para ventas' -and $l -notmatch 'NO PUDO|ERROR' -and -not $p.HasExited) 'los cuadros abren y siguen vivos'
if(-not $p.HasExited){Stop-Process -Id $p.Id -Force}
Write-Host "FALLAS: $mal"; if($mal){exit 1}
