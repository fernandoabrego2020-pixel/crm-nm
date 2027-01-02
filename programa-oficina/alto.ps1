# alto.ps1 - Novamotos: lo unico del programa que corre como administrador en la compu de la agencia (Fer 28-dic: «que siempre Claude pueda usar sicar»)
# Vive en Archivos de programa\Novamotos, donde solo un administrador puede cambiarlo; lo pone equipo.ps1 -Alto cuando dan el «Si». Lo prenden dos tareas: «Novamotos - Claude» y «Novamotos - Comprar».
# Nunca corre un archivo de la carpeta del programa tal cual: revisa nuestra firma, copia aqui los que vienen firmados y corre esas copias.
param([string]$Que = 'claude', [string]$Base = '')
$ErrorActionPreference = 'Stop'; $env:PSModulePath = Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\Modules'
$Yo = Split-Path -Parent $MyInvocation.MyCommand.Path; $Prog = Join-Path $Base 'programa'; $Run = Join-Path $Yo 'run'; $Utf8 = New-Object Text.UTF8Encoding $false; $Proc = ''; $D = $Base
function Log($t) { try { [IO.File]::AppendAllText((Join-Path $Base 'registro.txt'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " claude: $t`r`n", $Utf8) } catch {} }
$FIRMAS = @('<RSAKeyValue><Modulus>0pf06yOHUjmmYbhT2/5D4eDkNXQXq9GpIwe9JpJjVHrir0oX09atDp5yAOAhyR87kd2hkAmO0ZlK2YsF+jSu74D09Z9Ieo4ZQP51+LQ5d02aclfIl/Mn77H9wWa740MTSd6vKI7We6W88odxcYp7q5O+mckPuoBLYEKRow81AzHRlaXZDHkDaoeDYP2YZ0lgyxX03INpXXSvdFeo3EnaDhOcvNcgZUYsxmitIawGZeFsnLKijpmmdxvy36GfokNivMWfOUiB1qtbD6JuD7+7md/PMYGADgzrYybYF6CucxERVtAyNAgaRY2jdz/9/owwGqP7FYEcVuXST7tMmJVoOoRHA8nO49YR/54MxEOeGVCk9Nny4BYqtW933S/v7D0PaAeuEAXQ8gH3UL7sSh9J74hPApQcFU3trP+1CCGccPeSdgjrkZJuNOFzj06/t0GglN6d9BGP6E5CARNFPtWk0aKQqU0hpxY4tltjWF7AS62z9ZRNGCyLkAaSrUPBDvVv</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>')
function Firmada($b, $f) {
  if (-not $b -or -not $f) { return $false }; try { $x = [Convert]::FromBase64String(([string]$f).Trim()) } catch { return $false }
  foreach ($k in $FIRMAS) { $c = New-Object Security.Cryptography.RSACryptoServiceProvider; try { $c.PersistKeyInCsp = $false; $c.FromXmlString($k); if ($c.VerifyData([byte[]]$b, 'SHA256', $x)) { return $true } } catch {} finally { $c.Dispose() } }
  return $false
}
try {
  $b = [IO.File]::ReadAllBytes((Join-Path $Prog 'version.json')); $f = [IO.File]::ReadAllText((Join-Path $Prog 'version.firma')); if (-not (Firmada $b $f)) { throw 'el programa de aqui no trae nuestra firma' }
  $v = $Utf8.GetString($b).TrimStart([char]0xFEFF) | ConvertFrom-Json; New-Item -ItemType Directory -Force $Run | Out-Null
  foreach ($n in $(if ($Que -eq 'compra') { 'compra.ps1', 'sicar-nivel.ps1' } else { , 'sicar-nivel.ps1' })) {
    $x = [IO.File]::ReadAllBytes((Join-Path $Prog $n)); $h = [Security.Cryptography.SHA256]::Create(); if ((([BitConverter]::ToString($h.ComputeHash($x)) -replace '-', '').ToLower()) -ne [string]$v.archivos.$n) { throw "$n no es el firmado" }
    [IO.File]::WriteAllBytes((Join-Path $Run "$Que-$n"), $x)
  }
  if ($Que -eq 'compra') { & (Join-Path $Run 'compra-compra.ps1') -En $Prog } else { . (Join-Path $Run 'claude-sicar-nivel.ps1'); $r = SnSube; if ($r -ne 'ya estaba') { Log "como administrador: $r" } }
} catch { Log "NO SE PUDO ($Que): $($_.Exception.Message)"; exit 1 }
