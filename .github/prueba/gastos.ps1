$ErrorActionPreference='Stop'; $script:mal=0; $R=$env:GITHUB_WORKSPACE; $T=$env:RUNNER_TEMP; $B=Join-Path $T 'gas'; $P=Join-Path $B 'programa'; $C=Join-Path $T 'MimosaSergio'; $L=Join-Path $T 'g.log'; $E=Join-Path $T 'g.json'
function Ok($c,$t){ if($c){Write-Host "OK    $t"}else{Write-Host "FALLA $t";$script:mal++} }
function Hasta([scriptblock]$c,$s=60){ $t=Get-Date; while(((Get-Date)-$t).TotalSeconds -lt $s){ try{ if(& $c){return $true} }catch{}; Start-Sleep -Milliseconds 400 }; return $false }
function Lg { if(Test-Path $L){@([IO.File]::ReadAllLines($L)|ForEach-Object{$_|ConvertFrom-Json}|Where-Object{$_.op -eq 'pnd_gastos'})}else{@()} }
function Corre { $env:NM_GASTOS=$C; return Start-Process powershell.exe -ArgumentList @('-NoProfile','-Sta','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',(Join-Path $P 'gastos.ps1')) -WindowStyle Hidden -PassThru }
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Drawing,System.Windows.Forms; $AE=[Windows.Automation.AutomationElement]
function Ven($n){ $AE::RootElement.FindFirst('Children',(New-Object Windows.Automation.PropertyCondition($AE::NameProperty,$n))) }
function Pica($v,$n){ $v.FindFirst('Descendants',(New-Object Windows.Automation.PropertyCondition($AE::NameProperty,$n))).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }
New-Item -ItemType Directory -Force $P,$C,(Join-Path $R 'salida')|Out-Null; Copy-Item (Join-Path $R 'programa\*') $P -Recurse -Force; Copy-Item (Join-Path $P 'agente.ps1') (Join-Path $B 'agente.ps1')
pip install --quiet openpyxl; $X=Join-Path $C 'PROYECTO NOVAMOTOS 2026 (limpio).xlsx'; python (Join-Path $R '.github\prueba\gastos-libro.py') $X (Join-Path $T 'esp.json'); (Get-Item $X).LastWriteTime=(Get-Date).AddHours(-1); [IO.File]::WriteAllText((Join-Path $C 'PROYECTO NOVAMOTOS 2026 viejo.xlsx'),'x'); (Get-Item (Join-Path $C 'PROYECTO NOVAMOTOS 2026 viejo.xlsx')).LastWriteTime=(Get-Date).AddDays(-9)
[IO.File]::WriteAllText($E,'{"perm":1}'); [IO.File]::WriteAllText((Join-Path $B 'cfg.json'),'{"prueba":true,"suc":"lerma","rol":"gerente","puerto":47398,"url":"http://127.0.0.1:8127/","pagina":"http://127.0.0.1:8127/crm-nm/"}')
$py=Start-Process python -ArgumentList @((Join-Path $R '.github\prueba\gastos.py'),$L,$E,$R) -WindowStyle Hidden -PassThru; Start-Sleep 2; $h0=(Get-FileHash $X).Hash
$q=Corre; [void]$q.WaitForExit(60000); Ok (@(Lg).Count -eq 0) 'sin llave de oficina no hace nada'; [IO.File]::WriteAllText((Join-Path $B 'oficina.txt'),('k'*40))
$q=Corre; [void]$q.WaitForExit(60000); Ok (@(Lg).Count -eq 1 -and -not (Ven 'Gastos al Ejecutivo')) 'si no es la compu de Sergio: ni cuadro ni datos'; $q=Corre; [void]$q.WaitForExit(60000); Ok (@(Lg).Count -eq 1) 'y no insiste ese dia'
[IO.File]::WriteAllText($E,'{}'); Remove-Item (Join-Path $P 'gastos-espera.txt')
$q=Corre; Ok (Hasta { [bool](Ven 'Gastos al Ejecutivo') }) 'le pregunta'; Start-Sleep 1; $pan=[Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object Drawing.Bitmap $pan.Width,$pan.Height; [Drawing.Graphics]::FromImage($i).CopyFromScreen(0,0,0,0,$i.Size); $z=(Ven 'Gastos al Ejecutivo').Current.BoundingRectangle; $m=New-Object IO.MemoryStream; $i.Clone((New-Object Drawing.Rectangle ([int]$z.X),([int]$z.Y),([int]$z.Width),([int]$z.Height)),$i.PixelFormat).Save($m,[Drawing.Imaging.ImageFormat]::Png)
$f64=[Convert]::ToBase64String($m.ToArray()); for($k=0;$k -lt $f64.Length;$k+=4000){ Write-Host ('FOTO|'+$f64.Substring($k,[math]::Min(4000,$f64.Length-$k))) }
Stop-Process -Id $q.Id -Force; Start-Sleep 1; [IO.File]::WriteAllText((Join-Path $P 'gastos-espera.txt'),(Get-Date).AddMinutes(55).ToString('s')); $q=Corre; [void]$q.WaitForExit(20000); Ok (-not (Ven 'Gastos al Ejecutivo')) 'ya se uso la vez: respeta la hora de espera'
Remove-Item (Join-Path $P 'gastos-otra.txt'); $q=Corre; Ok (Hasta { [bool](Ven 'Gastos al Ejecutivo') }) 'nadie contesto antes: con esta version sale ya, sin esperar la hora'
Pica (Ven 'Gastos al Ejecutivo') 'Ahora no'; [void]$q.WaitForExit(20000); Ok (-not @(Lg|Where-Object{$_.j}).Count) 'ahora no: no manda nada'; $q=Corre; [void]$q.WaitForExit(30000); Ok (-not (Ven 'Gastos al Ejecutivo')) 'y no vuelve a preguntar hasta manana'; Remove-Item (Join-Path $P 'gastos-otra.txt'); $q=Corre; [void]$q.WaitForExit(30000); Ok (-not (Ven 'Gastos al Ejecutivo')) 'si dijo que ahora no, esta version tampoco insiste'
Remove-Item (Join-Path $P 'gastos-espera.txt'); $ab=[IO.File]::Open($X,'Open','ReadWrite','Read')   # como lo deja Excel cuando esta abierto
$q=Corre; [void](Hasta { [bool](Ven 'Gastos al Ejecutivo') }); $t0=Get-Date; Pica (Ven 'Gastos al Ejecutivo') 'Conectar'; Ok ($q.WaitForExit(120000)) "termina ($([int]((Get-Date)-$t0).TotalSeconds) s)"; $ab.Close()
$m=@(Lg|Where-Object{$_.j}); Ok ($m.Count -eq 1) 'manda una vez, con el libro abierto en Excel'; [IO.File]::WriteAllText((Join-Path $T 'j.json'),[string]$m[0].j,(New-Object Text.UTF8Encoding $false))
$pr=@'
import json,sys
j=json.load(open(sys.argv[1],encoding='utf-8')); e=json.load(open(sys.argv[2])); mal=0
print(j['archivo'],j['guardado'],len(json.dumps(j)))
for h,x in e.items():
    y=j['hojas'].get(h); ok=y and sorted(y['m'])==x if y else False
    if y and not ok:
        a={tuple(q[:3]):q[3:] for q in y['m']}; b={tuple(q[:3]):q[3:] for q in x}; ok=set(a)==set(b) and all(a[k][0]==b[k][0] and abs(a[k][1]-b[k][1])<.02 for k in a)
    print('OK   ' if ok else 'FALLA',h,y and (y['col'],y['hasta'],y['n'],y['cuadra'],y['sinmes'])); mal+=not ok
mal+='PRIVADO' in json.dumps(j); print('sin conceptos','PRIVADO' not in json.dumps(j)); sys.exit(mal)
'@
[IO.File]::WriteAllText((Join-Path $T 'c.py'),$pr); python (Join-Path $T 'c.py') (Join-Path $T 'j.json') (Join-Path $T 'esp.json'); Ok ($LASTEXITCODE -eq 0) 'las 7 hojas suman igual que el libro'
$q=Corre; [void]$q.WaitForExit(60000); Ok (@(Lg|Where-Object{$_.j}).Count -eq 1) 'sin cambios no vuelve a mandar'; (Get-Item $X).LastWriteTime=(Get-Date).AddMinutes(-5); $h1=(Get-FileHash $X).Hash; Ok ($h0 -eq $h1) 'el libro quedo igual'
Ok (@(Get-ChildItem $env:TEMP -Filter 'nm-gastos-*').Count -eq 0) 'no deja copias'
Write-Host '== con el agente de verdad'; $n0=@(Lg|Where-Object{$_.j}).Count; $env:NM_GASTOS=$C
$ag=Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $B 'agente.ps1')) -WindowStyle Hidden -PassThru; Ok (Hasta { @(Lg|Where-Object{$_.j}).Count -gt $n0 } 150) 'el agente lo prende y manda el libro nuevo'
Get-Content (Join-Path $B 'registro.txt') | Select-String 'gastos|ERROR|REGRESO|se cerro' | ForEach-Object { "  $_" }
Stop-Process -Id $ag.Id,$py.Id -Force -EA SilentlyContinue; Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'gas\\programa' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -EA SilentlyContinue }; Write-Host "FALLAS: $script:mal"; exit $script:mal
