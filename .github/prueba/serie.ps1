# (26-dic, AODESV-53) la serie se lee de los conceptos, nunca del sello digital. Datos inventados.
$ErrorActionPreference = 'Stop'; $script:F = 0; function Ok($c, $t) { if ($c) { "OK  $t" } else { "FALLA  $t"; $script:F++ } }
$s = [IO.File]::ReadAllText((Resolve-Path 'sicar-subir.ps1'), [Text.Encoding]::UTF8); $er = $null
[void][Management.Automation.Language.Parser]::ParseInput($s, [ref]$null, [ref]$er); Ok (-not $er.Count) 'sicar-subir.ps1 sin errores de escritura'
$VIN = New-Object Text.RegularExpressions.Regex ([regex]::Match($s, "VIN = New-Object Text\.RegularExpressions\.Regex '([^']+)'").Groups[1].Value)
. ([scriptblock]::Create(([regex]::Match($s, '(?m)^\s*(function ConceptosDe.*)$').Groups[1].Value)))
$l1 = [regex]::Match($s, '(?m)^\s*(\$textos = .*)$').Groups[1].Value; $l2 = [regex]::Match($s, '(?m)^\s*(foreach \(\$tx in \$textos\).*)$').Groups[1].Value
Ok ($l1 -and $l2) 'encontro las lineas de la serie'
function Serie($its, $xml) { $fac = @{ xml = $xml }; $serie = $null; . ([scriptblock]::Create("$l1`n$l2")); return $serie }
$malo = 'Ab+3XwnnCpsh0yXJ343w=='; $malo2 = 'Zz+3XWNNCPSH0YXJ3431=='
function X($sello, $desc) { '<?xml version="1.0"?><cfdi:Comprobante Sello="' + $sello + '" Certificado="' + $sello + '"><cfdi:Conceptos><cfdi:Concepto NoIdentificacion="9999MOTOPRUEBA" Descripcion="' + $desc + '"/></cfdi:Conceptos><cfdi:Complemento SelloSAT="' + $sello + '"/></cfdi:Comprobante>' }
$i = @(@{ clave = '9999MOTOPRUEBA'; descripcion = 'MOTO PRUEBA' })
Ok ((Serie $i (X $malo 'MOTO Numeros de serie: LXYZTE5P7SA009999 Motor AB12')) -eq 'LXYZTE5P7SA009999') 'sello con letras de 17: gana la serie de la moto'
Ok ((Serie $i (X $malo2 'MOTO Numeros de serie: LXYZTE5P7SA009999')) -eq 'LXYZTE5P7SA009999') 'sello que hasta acaba en 4 numeros: gana la serie de la moto'
Ok (-not (Serie $i (X $malo2 'MOTO sin numero'))) 'factura sin serie: queda vacia y la busca en Caracteristicas, no la inventa'
Ok (-not (Serie $i '')) 'sin factura: vacia'
Ok ((Serie @(@{ clave = 'LXYZTE5P7SA009999'; descripcion = 'x' }) '') -eq 'LXYZTE5P7SA009999') 'serie en la clave: se sigue leyendo'
$r = New-Object Random 7; $ch = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'; $mal = 0
for ($k = 0; $k -lt 3000; $k++) { $z = -join (1..344 | ForEach-Object { $ch[$r.Next(64)] }); if ((Serie $i (X $z 'MOTO Numeros de serie: LXYZTE5P7SA009999')) -ne 'LXYZTE5P7SA009999') { $mal++ } }
Ok ($mal -eq 0) "3000 facturas con sellos al azar: $mal mal leidas"
"FALLAS $script:F"; exit $script:F
