$ErrorActionPreference='Stop'; $script:mal=0
[IO.File]::WriteAllText((Join-Path $env:LOCALAPPDATA 'novamotos-sin-crm.txt'),'x')
function Ok($c,$t){ if($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
function Hasta([scriptblock]$c,$s=40){ $t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt $s){ try{ if(& $c){return $true} }catch{}; Start-Sleep -Milliseconds 400 }; return $false }
function Lee($f){ if(Test-Path $f){return [IO.File]::ReadAllText($f)}; return '' }
$R=$env:GITHUB_WORKSPACE; $T=$env:RUNNER_TEMP; $B=Join-Path $T 'ofi'; $P=Join-Path $B 'programa'; New-Item -ItemType Directory -Force $P|Out-Null
# empieza con la version de hoy (programa/) y se debe actualizar sola a la de oficinas, igual que la compu de Fer
Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force; Copy-Item (Join-Path $P 'agente.ps1') (Join-Path $B 'agente.ps1'); [IO.File]::WriteAllText((Join-Path $B 'oficina.txt'),('k'*40))
$L=Join-Path $T 'srv.log'; $E=Join-Path $T 'pide.json'; $FMod=Join-Path $T 'modo.txt'; [IO.File]::WriteAllText($FMod,'normal')
Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\vigila.py'),$L,$E,$R) -WindowStyle Hidden; Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\claude-falso.py'),$FMod) -WindowStyle Hidden
$edge='C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe'; $ab=Join-Path $T 'abre.ps1'
[IO.File]::WriteAllText($ab,"param(`$u)`r`nStart-Process '$edge' -ArgumentList @('--no-first-run','--user-data-dir=$T\perfil',('--app=http://127.0.0.1:8125/c?u=' + [Uri]::EscapeDataString(`$u)))")
New-Item 'HKCU:\Software\Classes\claude\shell\open\command' -Force|Out-Null; Set-ItemProperty 'HKCU:\Software\Classes\claude' '(default)' 'URL:claude'; Set-ItemProperty 'HKCU:\Software\Classes\claude' 'URL Protocol' ''
Set-ItemProperty 'HKCU:\Software\Classes\claude\shell\open\command' '(default)' "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ab`" `"%1`""
[IO.File]::WriteAllText((Join-Path $B 'cfg.json'),'{"prueba":true,"suc":"lerma","rol":"gerente","puerto":47399,"claude_proc":"msedge","url":"http://127.0.0.1:8126/","pagina":"http://127.0.0.1:8126/crm-nm/"}')
Start-Sleep 2; $ag=Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $B 'agente.ps1')) -WindowStyle Hidden -PassThru
$ver=([IO.File]::ReadAllText((Join-Path $R 'programa-oficina\version.json'))|ConvertFrom-Json).version
Ok (Hasta { (Lee (Join-Path $P 'version.json')).Contains('"' + $ver + '"') } 180) "se actualiza sola a la $ver"
$s=Hasta { (Lee $L) -match '"vig": 1' } 150; Ok $s 'le dice al CRM que sabe vigilar'; if(-not $s){ Get-Content (Join-Path $B 'registro.txt'); exit 1 }
$enc=New-Object Text.UTF8Encoding $false
function Manda($id,$q,$s,$r,$x){ Get-Process msedge -EA SilentlyContinue|Stop-Process -Force -EA SilentlyContinue; Start-Sleep 1; [IO.File]::WriteAllText($E,(@{id=$id;q=$q;s=$s;r=$r;h='2027-01-02 11:00';x=$x}|ConvertTo-Json -Compress),$enc) }
function Dijo($id,$x){ (Lee $L) -split "`n" | Where-Object { $_ -match 'pnd_vgl' -and $_ -match $id -and $_ -match $x } }
$log="$FMod.log"
Manda 'V1798900000001' 'PAPELEO' 'tenancingo' 'TEN --748' ''; $t0=Get-Date
Ok (Hasta { Dijo 'V1798900000001' '"x": "enviado"' } 160) "papeleo: abre Claude, pega y manda ($([int]((Get-Date)-$t0).TotalSeconds) s)"
$g=Lee $log; Ok ($g -match 'VIGILA V1798900000001 \| PAPELEO \| SUC=tenancingo \| REF=TEN --748' -and $g -match 'instrucciones vigilante v1' -and $g -match 'sección PAPELEO') 'el texto dice que sistema y que tramite'
Ok ($g -match 'vgl_llegue_get, args \{"id":"V1798900000001"\}') 'pide confirmar la llegada en el CRM'
Ok (([regex]::Matches($g,'/enviado')).Count -eq 1) 'se manda una sola vez'
Manda 'V1798900000002' 'FALLA' '' '' "Robot Galgo, cel …1234: falla del robot.`nSantiago, factura SAN-557: los papeles se quedaron a medias."
Ok (Hasta { Dijo 'V1798900000002' '"x": "enviado"' } 160) 'falla: llega con su aviso'; $g=Lee $log; Ok ($g -match 'AVISO DEL SISTEMA' -and $g -match 'SAN-557') 'trae el texto de la falla'
Manda 'V1798900000003' 'PRUEBA' '' '' ''; Ok (Hasta { Dijo 'V1798900000003' '"x": "enviado"' } 160) 'prueba'; Ok ((Lee $log) -match 'Listo, sí llegué') 'la prueba solo pide contestar'
[IO.File]::WriteAllText($FMod,'nada'); Manda 'V1798900000004' 'PAPELEO' 'lerma' 'LER-9' ''; Ok (Hasta { Dijo 'V1798900000004' 'no-abre' } 260) 'si Claude no abre, se lo dice al CRM'
[IO.File]::WriteAllText($FMod,'normal'); Manda 'V1798900000005' 'BORRAR' 'lerma' 'x' ''; Ok (Hasta { (Lee (Join-Path $P 'compra.log')) -match 'vigila raro' } 90) 'un sistema que no conoce no se escribe'
# Claude abierto pero sin contenido que se pueda leer (como la compu de Fer el 1-ene)
Get-Process msedge -EA SilentlyContinue|Stop-Process -Force -EA SilentlyContinue; Start-Sleep 2; $fd=Join-Path $T 'falso'; New-Item -ItemType Directory -Force $fd|Out-Null; $fe=Join-Path $fd 'msedge.exe'
Add-Type -OutputAssembly $fe -OutputType WindowsApplication -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition 'public class Z{[System.STAThread]public static void Main(){var f=new System.Windows.Forms.Form();f.Text="Claude";f.Width=900;f.Height=600;f.KeyPreview=true;f.KeyDown+=(s,e)=>System.IO.File.AppendAllText(System.Reflection.Assembly.GetExecutingAssembly().Location+".txt",e.KeyCode+" ");System.Windows.Forms.Application.Run(f);}}'
[IO.File]::WriteAllText($ab,"param(`$u)`r`nif (Get-Process msedge -EA SilentlyContinue | Where-Object { `$_.Path -eq '$fe' }) { exit }`r`nStart-Process '$edge' -ArgumentList @('--no-first-run','--user-data-dir=$T\perfil',('--app=http://127.0.0.1:8125/c?u=' + [Uri]::EscapeDataString(`$u)))")
Start-Process $fe; Start-Sleep 5
[IO.File]::WriteAllText($E,(@{id='V1798900000006';q='PRUEBA';s='';r='';h='2027-01-02 11:00';x=''}|ConvertTo-Json -Compress),$enc)
Ok (Hasta { Dijo 'V1798900000006' 'a ciegas' } 300) 'ventana que no se puede leer: manda con Enter'; Ok ((Lee "$fe.txt") -match 'Return|Enter') 'y el Enter si le llega a Claude'; Ok ([bool](Get-Process msedge | Where-Object { $_.Path -eq $fe })) 'sin cerrar Claude la primera vez'
[IO.File]::WriteAllText($E,(@{id='V1798900000007';q='PRUEBA';s='';r='';h='2027-01-02 11:00';x='';z=1}|ConvertTo-Json -Compress),$enc)
Ok (Hasta { Dijo 'V1798900000007' '"x": "enviado"' } 300) 'segunda vez: lo reinicia y si manda'; Ok ((Lee (Join-Path $P 'compra.log')) -match 'Claude sin contenido: reiniciado') 'si fue por el reinicio'
# lo de antes sigue: la compra de prueba
Get-Process msedge -EA SilentlyContinue|Stop-Process -Force -EA SilentlyContinue; [IO.File]::WriteAllText((Join-Path $P 'probar-compra.txt'),'x'); Ok (Hasta { (Lee $log) -match 'PRUEBA C\d{12}' } 120) 'Comprar sigue abriendo igual'
(Lee $L) -split "`n" | Where-Object { $_ -match 'pnd_vgl' -and $_ -match 'no-abre' } | ForEach-Object { Write-Host "OK    $_" }
Get-Content (Join-Path $B 'registro.txt')|Select-Object -Last 40; Get-Content (Join-Path $P 'compra.log')|Select-Object -Last 40
Write-Host "FALLAS: $($script:mal)"; if($script:mal){exit 1}
