# Arma el paquete de programas que necesitan las compus para hacer los papeles ahi mismo: Python, LibreOffice y poppler. Todo de su pagina oficial; aqui no va ningun dato de ventas ni formatos.
$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol='Tls12'
$W=Join-Path $env:RUNNER_TEMP 'w'; $M=Join-Path $env:RUNNER_TEMP 'motor'; New-Item -ItemType Directory -Force $W,$M|Out-Null
Write-Host '== python'; $pv='3.12.7'; Invoke-WebRequest "https://www.python.org/ftp/python/$pv/python-$pv-embed-amd64.zip" -OutFile "$W\py.zip"; Expand-Archive "$W\py.zip" "$M\py"
$pth=(Get-ChildItem "$M\py\python*._pth").FullName; [IO.File]::WriteAllText($pth,"python312.zip`r`n.`r`nlib`r`n"); python -m pip install -q --target "$M\py\lib" --only-binary=:all: --python-version 3.12 --platform win_amd64 python-docx python-pptx pikepdf reportlab lxml openpyxl; if($LASTEXITCODE){throw 'pip'}
Get-ChildItem "$M\py\lib" -Recurse -Directory -Include '__pycache__','tests','test'|Remove-Item -Recurse -Force -EA SilentlyContinue
Write-Host '== libreoffice'; $lo=((Invoke-WebRequest 'https://download.documentfoundation.org/libreoffice/stable/' -UseBasicParsing).Links.href|Where-Object{$_ -match '^\d+\.\d+\.\d+/$'}|Sort-Object {[version]$_.Trim('/')}|Select-Object -Last 1).Trim('/'); $u="https://download.documentfoundation.org/libreoffice/stable/$lo/win/x86_64/LibreOffice_${lo}_Win_x86-64.msi"; Write-Host $u
Invoke-WebRequest $u -OutFile "$W\lo.msi"; $sh=((Invoke-WebRequest "$u.sha256" -UseBasicParsing).Content); if($sh -is [byte[]]){$sh=[Text.Encoding]::ASCII.GetString($sh)}; if((Get-FileHash "$W\lo.msi").Hash -ne ($sh -split '\s')[0].ToUpper()){throw 'sha lo'}
$sg=Get-AuthenticodeSignature "$W\lo.msi"; Write-Host "firma: $($sg.Status) $($sg.SignerCertificate.Subject)"; if($sg.Status -ne 'Valid'){throw 'firma lo'}
$p=Start-Process msiexec.exe -ArgumentList "/a `"$W\lo.msi`" /qn TARGETDIR=`"$W\lo`"" -Wait -PassThru; Write-Host "extraer $($p.ExitCode)"; $src=(Get-ChildItem "$W\lo" -Recurse -Filter soffice.exe|Select-Object -First 1).Directory.Parent.FullName; Write-Host "de $src"
New-Item -ItemType Directory "$M\lo"|Out-Null; foreach($d in 'program','share'){ robocopy "$src\$d" "$M\lo\$d" /E /NFL /NDL /NJH /NJS /NP|Out-Null }; if(Test-Path "$src\presets"){robocopy "$src\presets" "$M\lo\presets" /E /NFL /NDL /NJH /NJS /NP|Out-Null}
function T($x){[math]::Round((Get-ChildItem $x -Recurse -File|Measure-Object Length -Sum).Sum/1MB)}; Write-Host "LO entero $(T "$M\lo") MB"
$D1=Join-Path $W 'p1.docx'; python -m pip install -q python-docx; python -c "import docx,sys; d=docx.Document(); d.add_heading('Prueba',1); d.add_paragraph('Hoja de prueba con acentos: áéíóú ñ'); d.save(sys.argv[1])" $D1
function Prueba($q){ $o="$W\o"; Remove-Item $o -Recurse -Force -EA SilentlyContinue; $t=Get-Date; $p=Start-Process "$M\lo\program\soffice.com" -ArgumentList "-env:UserInstallation=file:///$(("$W\perfil$(Get-Random)") -replace '\\','/') --headless --norestore --convert-to pdf --outdir `"$o`" `"$D1`"" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$W\so.txt" -RedirectStandardError "$W\se.txt"; if(-not $p.WaitForExit(120000)){$p.Kill()}; $ok=Test-Path "$o\p1.pdf"; if(-not $ok){ Write-Host "FALLA $q codigo $($p.ExitCode) $(Get-Content "$W\so.txt","$W\se.txt" -EA SilentlyContinue|Select-Object -First 4)" }else{ Write-Host "bien $q $([math]::Round(((Get-Date)-$t).TotalSeconds,1)) s" }; $ok }
foreach($d in 'msvcp140.dll','msvcp140_1.dll','msvcp140_2.dll','vcruntime140.dll','vcruntime140_1.dll','concrt140.dll'){ foreach($t in "$M\lo\program","$M\py"){ if((Test-Path "$env:WINDIR\System32\$d") -and -not(Test-Path "$t\$d")){ Copy-Item "$env:WINDIR\System32\$d" $t } } }
if(-not (Prueba 'entero')){ throw 'LibreOffice entero no convierte' }
# se quita pieza por pieza lo que no se usa para pasar a PDF; si con eso deja de convertir, se regresa
$A=Join-Path $W 'aparte'
function Quita($q,$rutas){ $rutas=@($rutas|Where-Object{$_ -and (Test-Path $_)}); if(-not $rutas.Count){return}; Remove-Item $A -Recurse -Force -EA SilentlyContinue; New-Item -ItemType Directory $A|Out-Null; $n=0; $mv=@(foreach($r in $rutas){ $n++; Move-Item $r "$A\$n"; ,@($r,"$A\$n") }); if(-not (Prueba "sin $q")){ foreach($x in $mv){ Move-Item $x[1] $x[0] }; Write-Host "se queda $q" } }
$L="$M\lo"
foreach($x in 'share\gallery','share\template','share\wizards','share\tipoftheday','share\extensions','share\Scripts','share\basic','share\labels','share\autotext','share\autocorr','program\wizards','program\classes','program\opengl','share\xslt','share\firebird','share\theme_definitions'){ Quita $x "$L\$x" }
Quita 'python' (Get-ChildItem "$L\program" -Filter 'python-core-*').FullName
Quita 'skia' (Get-ChildItem "$L\program" -Filter 'skia*').FullName
Quita 'iconos' (Get-ChildItem "$L\share\config" -Filter 'images_*.zip'|Where-Object{$_.Name -ne 'images_colibre.zip'}).FullName
Quita 'idiomas' (Get-ChildItem "$L\program\resource" -Directory|Where-Object{$_.Name -ne 'es'}).FullName
Quita 'idiomas2' (Get-ChildItem "$L\share\registry" -File|Where-Object{$_.Name -match '^(Langpack|fcfg_langpack)' -and $_.Name -notmatch '_(es|en-US)\.xcd$'}).FullName
Quita 'idiomas3' (Get-ChildItem "$L\share\registry\res" -EA SilentlyContinue|Where-Object{$_.Name -notmatch '(_|-)(es|en-US)\.xcd$'}).FullName
if(-not (Prueba 'final')){ throw 'recortado no convierte' }
Write-Host "LO recortado $(T "$M\lo") MB, python $(T "$M\py") MB"
Write-Host '== poppler'; $r=Invoke-RestMethod 'https://api.github.com/repos/oschwartz10612/poppler-windows/releases/latest' -Headers @{Authorization="Bearer $env:GH_TOKEN"}; $a=$r.assets|Where-Object{$_.name -match '\.zip$'}|Select-Object -First 1; Invoke-WebRequest $a.browser_download_url -OutFile "$W\pp.zip"; Expand-Archive "$W\pp.zip" "$W\pp"; $b=(Get-ChildItem "$W\pp" -Recurse -Filter pdftotext.exe|Select-Object -First 1).Directory.FullName; New-Item -ItemType Directory "$M\pp"|Out-Null; Copy-Item "$b\*.dll","$b\pdftotext.exe" "$M\pp"; Write-Host "poppler $($r.tag_name) $(T "$M\pp") MB"
[IO.File]::WriteAllText("$M\motor.txt","1|python $pv|libreoffice $lo|$($r.tag_name)")

$z=Join-Path $env:RUNNER_TEMP 'motor-1.zip'; & "$env:ProgramFiles\7-Zip\7z.exe" a -tzip -mx=7 $z "$M\*" | Select-Object -Last 2; $h=(Get-FileHash $z).Hash.ToLower(); Write-Host "MOTOR $([math]::Round((Get-Item $z).Length/1MB)) MB $h"; [IO.File]::WriteAllText("$env:RUNNER_TEMP\motor-1.sha256",$h)
