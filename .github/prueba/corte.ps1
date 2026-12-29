# (26-dic, ATL-NC-21) el corte sale solo cuando cambian las notas de credito y una vez al dia. Datos inventados, no sube ni imprime nada.
$ErrorActionPreference = 'Stop'; $script:F = 0; function Ok($c, $t) { if ($c) { "OK  $t" } else { "FALLA  $t"; $script:F++ } }
$er = $null; $ast = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path 'sicar-subir.ps1'), [ref]$null, [ref]$er); Ok (-not $er.Count) 'sicar-subir.ps1 sin errores de escritura'
function Fun($n) { $ast.Find({ param($z) $z -is [Management.Automation.Language.FunctionDefinitionAst] -and $z.Name -eq $n }, $true).Extent.Text }
foreach ($n in 'Reciente', 'Marca', 'TocaCorte', 'SubeCorte') { . ([scriptblock]::Create((Fun $n))) }
$D = [datetime]'2026-01-14 12:00:00'
Ok ((TocaCorte '' 'a|1' $D) -eq 'primera vez') 'sin corte anterior: lo hace'
Ok ((TocaCorte 'basura' 'a|1' $D) -eq 'primera vez') 'marca dañada: lo hace'
Ok ((TocaCorte '2026-01-14 11:00:00|a|1' 'a|1' $D) -eq '') 'nada cambio: no lo repite'
Ok ((TocaCorte '2026-01-14 10:43:00|a|1' 'b|1' $D) -eq 'cambiaron las notas de credito') 'nota nueva a las 10:48: hace corte (el caso de Atlacomulco)'
Ok ((TocaCorte '2026-01-14 11:00:00|a|1' 'a|1' ([datetime]'2026-01-14 18:36:00')) -eq 'el del dia') '6:36 pm: el del dia'
Ok ((TocaCorte '2026-01-14 18:36:30|a|1' 'a|1' ([datetime]'2026-01-14 19:30:00')) -eq '') 'ya salio el del dia: no lo repite'
Ok ((TocaCorte '2026-01-14 18:36:30|a|1' 'a|1' ([datetime]'2026-01-15 10:01:00')) -eq '') 'al dia siguiente temprano no lo repite'
Ok ((TocaCorte '2026-01-13 11:00:00|a|1' 'a|1' ([datetime]'2026-01-15 10:01:00')) -eq 'el del dia') 'la compu estuvo apagada a las 6:35: lo hace al prender'
# la parte final completa, con subida falsa
$Utf8 = New-Object Text.UTF8Encoding $false; $Aqui = Join-Path $env:RUNNER_TEMP 'nm-corte'; $Trabajo = Join-Path $Aqui 'sicar-trabajo'; New-Item -ItemType Directory -Force $Trabajo, "$Aqui\programa" | Out-Null
$s = [IO.File]::ReadAllText((Resolve-Path 'sicar-subir.ps1'), [Text.Encoding]::UTF8)
$i = $s.IndexOf("  `$CorteHecho = Join-Path"); $j = $s.IndexOf('  if (-not $CorteSolo -and -not $Corte'); $k = $s.IndexOf('  if ($CorteSolo -and -not $Corte) {'); $m = $s.IndexOf('  Marca $UltSubida $firmaTodo', $k)
Ok ($i -gt 0 -and $j -gt $i -and $k -gt $j -and $m -gt $k) 'encontro las partes nuevas'
$antes = [scriptblock]::Create($s.Substring($i, $j - $i)); $fin = [scriptblock]::Create($s.Substring($k, $m - $k))
function L($t) { "   $t" | Out-Host }
function HacerCorte($x) { foreach ($q in 'v', 'i') { [IO.File]::WriteAllText("$Trabajo\$q.xlsx", 'x') }; [ordered]@{ corte = '1200'; tickets = 3; ultimo_ticket = 9; rutaV = "$Trabajo\v.xlsx"; rutaI = "$Trabajo\i.xlsx" } }
$script:Sub = @(); $script:Falla = ''; function Subir($o) { $script:Sub += $o.nombre; if ($script:Falla -and $o.nombre -match $script:Falla) { '{"err":"x"}' } else { '{"ok":true}' } }
$cfg = [pscustomobject]@{ suc = 'prueba'; tok = 't' }; $firmas = [ordered]@{ notacredito = '100|5' }
function Vuelta { $script:Sub = @(); $Corte = $false; . $antes; . $fin; return $CorteSolo }
$script:Fresca = $false; Ok ((Vuelta) -eq 'primera vez' -and $script:Sub.Count -eq 3 -and $script:Sub[2] -like '*estado.json') 'sube los 2 Excel y al final el estado'
Remove-Item "$Trabajo\corte-intento.txt"; Ok (-not (Vuelta) -and $script:Sub.Count -eq 0) 'segunda vuelta: nada'
$firmas.notacredito = '200|5'; $script:Fresca = $true; [void](Vuelta); Ok ($script:Sub.Count -eq 0) 'nota nueva pero falta la factura de una moto: espera'
$script:Fresca = $false; [IO.File]::WriteAllText("$Trabajo\cobro-moto.txt", 'x'); [void](Vuelta); Ok ($script:Sub.Count -eq 0) 'moto recien cobrada: espera'
(Get-Item "$Trabajo\cobro-moto.txt").LastWriteTime = (Get-Date).AddMinutes(-20); [IO.File]::WriteAllText("$Aqui\programa\ocupado.txt", 'x'); [void](Vuelta); Ok ($script:Sub.Count -eq 0) 'cuadro de venta abierto: espera'
(Get-Item "$Aqui\programa\ocupado.txt").LastWriteTime = (Get-Date).AddMinutes(-20); $script:Falla = 'Ing'; [void](Vuelta); Ok ($script:Sub.Count -eq 2 -and [IO.File]::ReadAllText("$Trabajo\corte-hecho.txt") -like '*|100|5') 'si el CRM no lo acepta: no lo da por hecho'
$script:Falla = ''; [void](Vuelta); Ok ($script:Sub.Count -eq 0) 'y no insiste a cada rato'
(Get-Item "$Trabajo\corte-intento.txt").LastWriteTime = (Get-Date).AddMinutes(-25); [void](Vuelta); Ok ($script:Sub.Count -eq 3 -and [IO.File]::ReadAllText("$Trabajo\corte-hecho.txt") -like '*|200|5') '20 min despues lo vuelve a intentar y queda'
# (29-dic) cambio de año: en enero y febrero el corte arranca el 1-dic anterior, para no perder lo vendido el 31-dic despues de las 7 pm. Se prueba la linea real del programa
$lin = @($s -split "`r?`n" | Where-Object { $_ -match '^\s*\$desdeC = ' }); Ok ($lin.Count -eq 1) 'una sola linea decide desde cuando es el corte'
foreach ($c in @(@('2026-12-31 19:30', '2026-01-01 00:00:00'), @('2027-01-01 10:00', '2026-12-01 00:00:00'), @('2027-02-28 18:36', '2026-12-01 00:00:00'), @('2027-03-01 10:00', '2027-01-01 00:00:00'), @('2028-02-29 12:00', '2027-12-01 00:00:00'))) {
  $hoyC = [datetime]$c[0]; . ([scriptblock]::Create($lin[0])); Ok ($desdeC -eq $c[1] -and $hastaC -eq $hoyC.ToString('yyyy-MM-dd') + ' 23:59:59') "$($c[0]): corte desde $desdeC hasta $hastaC"
}
"FALLAS $script:F"; exit $script:F
