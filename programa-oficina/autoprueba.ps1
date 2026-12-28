# autoprueba.ps1 - Novamotos: revisa en silencio si esta compu esta lista para una venta real (Fer 24-dic: «solo prueba interna, que los gerentes no se enteren»)
# No abre cuadros, no imprime, no crea ventas en el CRM ni toca SICAR: solo mira y anota el resultado en registro.txt, que sube solo al CRM. La pide agente.ps1 cuando cambia «autoprueba» en version.json
$ErrorActionPreference = 'Stop'
$Aqui0 = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base0 = Split-Path -Parent $Aqui0; $U8 = New-Object Text.UTF8Encoding $false
$script:bien = 0; $script:mal = 0
function Nota($t) { [IO.File]::AppendAllText((Join-Path $Base0 'registro.txt'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " autoprueba: $t`r`n", $U8) }
function Ve($que, [scriptblock]$b) { try { $r = & $b; if ($r[0]) { $script:bien++; Nota "BIEN $que - $($r[1])" } else { $script:mal++; Nota "MAL $que - $($r[1])" } } catch { $script:mal++; Nota "MAL $que - $($_.Exception.Message)" } }
. (Join-Path $Aqui0 'ventanas.ps1') -SoloFunciones
$lv = ''; try { $lv = [IO.File]::ReadAllText((Join-Path $Aqui0 'ventanas.log'), $U8) } catch {}
$i = $lv.LastIndexOf(' arranca (sucursal'); $u = $(if ($i -ge 0) { $lv.Substring($i) } else { '' })
Ve 'cuadros' { @(($u -match 'listo para ventas' -and $u -notmatch 'NO PUDO ABRIR'), $(if ($u -match 'listo para ventas') { 'dibujados y en espera' } else { 'no terminaron de prender' })) }
Ve 'agencia' { @((@($Datos.activas) -contains $Suc), "$Suc $(if (@($Datos.activas) -contains $Suc) { 'prendida' } else { 'apagada' }), $(@(ListaDe 'vendedores').Count) vendedores, $(@(ListaDe 'origenes').Count) origenes") }
Ve 'conexion de los cuadros con el CRM' { @(($u -match 'el CRM ya recibe los cuadros'), $(if ($u -match 'el CRM ya recibe los cuadros') { 'si' } else { 'todavia no' })) }
$script:vt = $null
Ve 'ventas de SICAR' {
  $f = Join-Path $Base 'sicar-trabajo\ventas-locales.json'; if (-not (Test-Path $f)) { return @($false, 'no existe ventas-locales.json') }
  $j = LeeJson $f; $m = @($j.ventas | Where-Object { $_.es_moto -and $_.factura -and $_.factura.serie_folio }); $min = [int]((Get-Date) - (Get-Item $f).LastWriteTime).TotalMinutes
  if ($m.Count) { $script:vt = $m | Sort-Object { [string]$_.factura.fecha } | Select-Object -Last 1 }
  @(($m.Count -gt 0), "$($m.Count) motos facturadas, archivo de hace $min min")
}
Ve 'datos de una venta' {   # los mismos calculos que hacen los cuadros, con la ultima factura real y sin mandarla
  $x = $script:vt; if (-not $x) { return @($false, 'sin factura con que probar') }
  $tot = Num $x.factura.total; $vale = Num $x.sugerido.nota_credito_vales; if ($vale -gt 0 -and $vale -lt $tot * 0.5) { $tot -= $vale }; $eng = Num $x.sugerido.enganche; if ((-not $eng -and -not (Num $x.sugerido.financiera)) -or $eng -gt $tot) { $eng = $tot }
  @(($tot -gt 0 -and ($eng -gt 0 -or (Num $x.sugerido.financiera) -gt 0) -and ([string]$x.serie_vin).Length -eq 17 -and [int]$x.ticket -gt 0), "$($x.factura.serie_folio), precio $(Pesos $tot), enganche $(Pesos $eng), serie $(if (([string]$x.serie_vin).Length -eq 17) { 'completa' } else { 'INCOMPLETA' })")
}
Ve 'factura en PDF' { $fo = [string]$script:vt.factura.serie_folio; $f = Join-Path $Base "sicar-trabajo\pdf\$fo factura.pdf"; $ya = Join-Path $Base 'descargas-ya.txt'; $d = (Test-Path $ya) -and ([IO.File]::ReadAllText($ya) -match [regex]::Escape("$fo factura.pdf")); @((Test-Path $f), "$fo $(if (Test-Path $f) { 'lista' } else { 'no esta' })$(if ($d) { ', ya copiada a Descargas' })") }
Ve 'impresora de hojas' {
  $n = ImpHojas; if (-not $n) { return @($false, 'no encontre') }; $p = Get-CimInstance Win32_Printer | Where-Object { $_.Name -eq $n } | Select-Object -First 1; $q = @(Get-CimInstance Win32_PrintJob -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "$n,*" }).Count
  @((-not $p.WorkOffline -and @(7) -notcontains [int]$p.PrinterStatus -and $q -lt 5), "$n$(if ($p.WorkOffline -or [int]$p.PrinterStatus -eq 7) { ' DESCONECTADA' } else { ' en linea' }), $q trabajos en espera$(if ($q) { ': ' + (@(Get-CimInstance Win32_PrintJob -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "$n,*" } | Select-Object -First 4 | ForEach-Object { '«' + ([string]$_.Document -replace '[^\w. -]', '').Substring(0, [math]::Min(40, ([string]$_.Document -replace '[^\w. -]', '').Length)) + '» de las ' + ([datetime]$_.TimeSubmitted).ToString('HH:mm') + ', ' + $_.TotalPages + ' hojas, ' + $(if ($_.JobStatus) { $_.JobStatus } else { 'sin error' }) }) -join ' / ') }); estado $([int]$p.PrinterStatus)/$([int]$p.DetectedErrorState)")
}
Ve 'programa para imprimir' { $s = Join-Path $Base 'SumatraPDF.exe'; @((Test-Path $s), $(if (Test-Path $s) { 'esta' } else { 'falta SumatraPDF' })) }
Ve 'Descargas' { $d = Descargas; $f = Join-Path $d ('nm-' + [guid]::NewGuid().ToString('N') + '.tmp'); [IO.File]::WriteAllText($f, 'x'); Remove-Item $f -Force; @($true, 'se puede guardar') }
Ve 'Excel para el reporte' { $c = ''; try { $c = [string](Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.xlsx\UserChoice' -ErrorAction Stop).ProgId } catch {}; if (-not $c) { try { $c = [string](Get-ItemProperty 'Registry::HKEY_CLASSES_ROOT\.xlsx' -ErrorAction Stop).'(default)' } catch {} }; @([bool]$c, $(if ($c) { "abre con $c" } else { 'nada abre los xlsx' })) }
Ve 'respuesta del CRM' {
  $t = [Diagnostics.Stopwatch]::StartNew(); $r = & $Pide @{ url = $Url; req = @{ op = 'vta_on'; impr = [string]$Cfg.tok } }; $ms = $t.ElapsedMilliseconds
  $fo = [string]$script:vt.factura.serie_folio; if (-not $fo) { $fo = 'NAD-1' }; $q = & $Pide @{ url = $Url; req = @{ op = 'vta_rep'; folio = $fo; i = 0; impr = [string]$Cfg.tok } }   # pregunta por un reporte ya hecho: no pide ni cambia nada
  @(($r.ok -and $r.vta -and $q.ok), "contesta en $([math]::Round($ms / 1000.0, 1)) s; ventas $(if ($r.vta) { 'si' } else { 'NO' }), reporte $(if ($q.ok) { 'si' } else { 'NO ' + $q.err })")
}
# (Fer 27-dic: que las 17 compus tengan la barra de tareas como la del gerente de Lerma, menos los iconos fijados) solo lee los ajustes de la barra, no cambia nada ni mira que hay abierto
try {
  $o = [ordered]@{}; $r0 = 'Software\Microsoft\Windows\CurrentVersion'
  foreach ($k in @(@("HKCU:\$r0\Explorer\Advanced", 'TaskbarAl,TaskbarSi,TaskbarSmallIcons,TaskbarSizeMove,TaskbarGlomLevel,MMTaskbarEnabled,MMTaskbarMode,MMTaskbarGlomLevel,ShowTaskViewButton,TaskbarDa,TaskbarMn,ShowCopilotButton,ShowCortanaButton,TaskbarBadges,TaskbarFlashing,TaskbarSd,ShowSecondsInSystemClock,TaskbarAnimations,DontUsePowerShellOnWinX,DisablePreviewDesktop'), @("HKCU:\$r0\Search", 'SearchboxTaskbarMode,SearchboxTaskbarModeCache'), @("HKCU:\$r0\Feeds", 'ShellFeedsTaskbarViewMode,ShellFeedsTaskbarOpenOnHover'), @("HKCU:\$r0\Explorer", 'EnableAutoTray'), @('HKCU:\Software\Microsoft\TabletTip\1.7', 'TipbandDesiredVisibility'), @("HKCU:\$r0\PenWorkspace", 'PenWorkspaceButtonDesiredVisibility'), @("HKCU:\$r0\Explorer\Advanced\People", 'PeopleBand'), @("HKCU:\$r0\Policies\Explorer", 'HideSCAMeetNow,HideSCAVolume,HideSCANetwork,HideSCAPower,TaskbarNoPinnedList'), @("HKCU:\$r0\Themes\Personalize", 'SystemUsesLightTheme,ColorPrevalence,EnableTransparency'), @('HKLM:\SOFTWARE\Policies\Microsoft\Dsh', 'AllowNewsAndInterests'), @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion', 'CurrentBuild,UBR'))) {
    $x = Get-ItemProperty -LiteralPath $k[0] -ErrorAction SilentlyContinue; foreach ($n in $k[1] -split ',') { if ($x -and $null -ne $x.$n) { $o[$n] = $x.$n } }
  }
  $s = (Get-ItemProperty -LiteralPath "HKCU:\$r0\Explorer\StuckRects3" -ErrorAction SilentlyContinue).Settings; if ($s) { $o.stuck = ([BitConverter]::ToString($s) -replace '-', '') }   # lado de la pantalla y si se esconde sola
  Nota "barra $($o | ConvertTo-Json -Compress)"
} catch { Nota "barra: no se pudo leer ($($_.Exception.Message))" }
Nota "RESULTADO $script:bien bien, $script:mal mal"
$rm = Join-Path $Base 'sicar-trabajo\registro-subido.txt'; if (Test-Path $rm) { Remove-Item $rm -Force -ErrorAction SilentlyContinue }   # que el registro suba en la siguiente vuelta y no hasta la otra hora
