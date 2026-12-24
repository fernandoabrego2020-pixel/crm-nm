# asistente.ps1 - Novamotos: al empezar una consulta en una financiera abre las otras dos ATRAS y les va copiando lo que se escribe
# Reglas: nunca quita la ventana que se esta usando, nunca pisa lo que alguien escribio, y espera cuando piden sesion, contrasena, codigo, captcha o fotos.
# Nunca pica el ultimo boton (el que manda el codigo al cliente), ni acepta terminos, ni autoriza el buro: eso lo hace una persona. No inventa datos del cliente.
# Lo que copia (CURP, domicilio...) vive solo en la memoria de este programa mientras dura la consulta: no se guarda, no se anota en el registro y no se manda a ningun lado.
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui
$Utf8 = New-Object Text.UTF8Encoding $false
function Log($t) { try { $f = Join-Path $Aqui 'asistente.log'; if ((Test-Path $f) -and (Get-Item $f).Length -gt 1MB) { Move-Item $f "$f.1" -Force }; [IO.File]::AppendAllText($f, (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + ' ' + $t + "`r`n", $Utf8) } catch {} }
$Cfg = New-Object psobject; $fc = Join-Path $Base 'cfg.json'; if (Test-Path $fc) { try { $Cfg = [IO.File]::ReadAllText($fc, $Utf8) | ConvertFrom-Json } catch {} }
$DEF = @{ precio = '36400'; enganche = '4000'; cuando = 'Entre una semana y un mes'; uso = 'Para generar ingresos' }   # solo preferencias de compra; se pueden cambiar en datos.json
try { $j = [IO.File]::ReadAllText((Join-Path $Aqui 'datos.json'), $Utf8) | ConvertFrom-Json; foreach ($k in @($DEF.Keys)) { if ($j.asistente.$k) { $DEF[$k] = [string]$j.asistente.$k } } } catch {}
$SITIOS = [ordered]@{ MAXIKASH = '(^|\.)maxikash-app\.com$'; GALGO = '(^|\.)galgo\.com$'; ATRATO = '(^|\.)atratopago\.com$' }
$ABRE = @{ MAXIKASH = 'https://maxikash-app.com/MaxiKash/'; GALGO = 'https://www.galgo.com/mx/dealer/deals'; ATRATO = 'https://app.atratopago.com/v3/accounts/register?com=2023&suc=4246&advisorId=9697&origin=link' }
if ($Cfg.asis_urls) { foreach ($k in @($ABRE.Keys)) { if ($Cfg.asis_urls.$k) { $ABRE[$k] = [string]$Cfg.asis_urls.$k } } }

# ---------- que dato es cada campo ----------
function Llano($s) { $x = ([string]$s).Normalize([Text.NormalizationForm]::FormD); return ([regex]::Replace($x, '\p{Mn}', '')).ToLower() }
$PROHIBIDO = '\b(nip|contrasena|password|pass|usuario|clabe|cuenta|tarjeta|token|otp|verificacion|clave|busca|buscar|search|rfc|serie|vin|ocr|cic|referencias?|familiar|aval|emergencias?|alterno|recados?|empresa|empleador)\b'
$PORID = @{ formulariosolicitudtelefonocelular = 'tel'; email = 'correo'; inputdireccion = 'direccion'; curp = 'curp'; cp = 'cp' }
function Clave($c) {   # $c = @{ n; id }
  $id = ([string]$c.id).ToLower(); if ($PORID[$id]) { return $PORID[$id] }; if ($id -match 'alterno|digit-\d') { return '' }
  $n = ([string]$c.n).Trim(); if ($n -match '^\d{3}[ -]\d{3}[ -]\d{4}$') { return 'tel' }; if ($n -match '^[\w.]+@\w+\.\w+$') { return 'correo' }   # Atrato pone un ejemplo en vez de etiqueta
  $e = ([regex]::Replace((Llano "$n"), '[^a-z0-9]+', ' ')).Trim(); if (-not $e) { return '' }
  if ($e -match '\b(codigo postal|c p|cp)\b') { return 'cp' }
  if ($e -match $PROHIBIDO -or $e -match '\bcodigo\b') { return '' }
  if ($e -match '\bcurp\b') { return 'curp' }
  if ($e -match '\b(correo|email|e mail|mail)\b') { return 'correo' }
  if ($e -match '\b(tel|telefono|cel|celular|movil|whatsapp)\b') { return 'tel' }
  if ($e -match '\b(paterno|primer apellido)\b') { return 'paterno' }; if ($e -match '\b(materno|segundo apellido)\b') { return 'materno' }
  if ($e -match '\bnombres?\b' -and $e -notmatch 'segundo|calle|colonia|completo') { return 'nombres' }
  if ($e -match '\bcolonia\b') { return 'colonia' }; if ($e -match '\bcalle y numero\b|^direccion$') { return 'direccion' }; if ($e -match '\bcalle\b') { return 'calle' }
  if ($e -match '\b(interior|int)\b') { return 'numint' }; if ($e -match '\b(exterior|ext)\b|^numero$') { return 'numext' }
  if ($e -match '\b(municipio|ciudad|alcaldia|delegacion)\b') { return 'municipio' }; if ($e -match '^(estado|entidad)( de residencia)?$') { return 'estado' }
  if ($e -match '\b(cuando)\b.*\benganche\b|\benganche\b.*\bcuando\b') { return '' }
  if ($e -match '\bcuando\b.*\bcompra') { return 'cuando' }; if ($e -match '\b(uso|para que)\b') { return 'uso' }
  if ($e -match '\benganche\b') { return 'enganche' }; if ($e -match '\b(valor|precio|monto)\b' -and $e -notmatch 'credito|financia') { return 'precio' }
  if ($e -match '\bocupacion\b') { return 'ocupacion' }; if ($e -match '\bactividad\b') { return 'actividad' }; if ($e -match '\bingresos?\b' -and $e -notmatch 'otro|extra|comprob') { return 'ingreso' }
  if ($e -match '\bmarca\b') { return 'marca' }; if ($e -match '\bmodelo\b') { return 'modelo' }
  return ''
}
$PESOS = '0123456789ABCDEFGHIJKLMNÑOPQRSTUVWXYZ'
function CurpBien($c) { if ($c -notmatch '^[A-Z][AEIOUX][A-Z]{2}\d{6}[HMX][A-Z]{2}[B-DF-HJ-NP-TV-ZÑ]{3}[0-9A-Z]\d$') { return $false }; $s = 0; for ($i = 0; $i -lt 17; $i++) { $s += $PESOS.IndexOf($c[$i]) * (18 - $i) }; return ([string]((10 - $s % 10) % 10)) -eq [string]$c[17] }
function Norma($k, $v) {   # deja el dato limpio; '' si esta a medias o no sirve
  $v = (([string]$v) -replace '\s+', ' ').Trim(); if (-not $v -or $v -match '^(selecciona|elige|seleccione|--)' ) { return '' }
  switch ($k) {
    'tel' { $d = $v -replace '\D', ''; if ($d.Length -gt 10 -and $d.StartsWith('52')) { $d = $d.Substring($d.Length - 10) }; if ($d.Length -eq 10 -and $d -notmatch '^(\d)\1+$') { return $d }; return '' }
    'curp' { $c = ($v -replace '[^A-Za-z0-9Ññ]', '').ToUpper(); if (CurpBien $c) { return $c }; return '' }
    'correo' { if ($v -match '^[^\s@]+@[^\s@]+\.[A-Za-z]{2,}$') { return $v.ToLower() }; return '' }
    'cp' { if ($v -match '^\d{5}$') { return $v }; return '' }
    { @('precio', 'enganche', 'ingreso') -contains $_ } { $m = [regex]::Match(($v -replace ',', ''), '\d+'); if ($m.Success -and [double]$m.Value -gt 0) { return $m.Value }; return '' }
  }
  if ($v.Length -gt 90) { return '' }; return $v
}
function Igual($k, $a, $b) { if (@('tel', 'precio', 'enganche', 'ingreso', 'cp') -contains $k) { return ((Norma $k $a) -eq (Norma $k $b)) }; return ((Llano $a) -replace '\W', '') -eq ((Llano $b) -replace '\W', '') }
function Dato($D, $k) {   # lo que se sabe del cliente; si no, lo de siempre
  if ($D[$k]) { return $D[$k] }
  if ($k -eq 'direccion' -and $D.calle) { return ("$($D.calle) $($D.numext)" + $(if ($D.numint) { " INT $($D.numint)" })).Trim() }
  if ($DEF[$k]) { return $DEF[$k] }; return ''
}
function Guarda($D, $k, $v) {   # viene de lo que alguien escribio
  if ($k -eq 'direccion') { $m = [regex]::Match($v, '^(?<c>.*?\D)\s*#?\s*(?:NO\.?|NUM\.?)?\s*(?<n>\d+[A-Za-z]?)\s*(?:INT\.?\s*(?<i>\w+))?$', 'IgnoreCase'); if ($m.Success) { $D.calle = $m.Groups['c'].Value.Trim(); $D.numext = $m.Groups['n'].Value; if ($m.Groups['i'].Success) { $D.numint = $m.Groups['i'].Value } } }
  $D[$k] = $v
}

# ---------- en que paso va cada pagina ----------
# da: inicio (se reconoce que empieza una consulta), llena, avanza (boton que si se puede picar) y espera (le toca a una persona)
function Paso($fin, $ruta, $tx) {
  if ($fin -eq 'MAXIKASH') {
    if ($tx -match 'Toma una foto de tu INE') { return @{ id = 'fotos'; inicio = $true; espera = 'fotos de la INE' } }
    if ($tx -match 'Verifica tu informaci') { return @{ id = 'datos'; inicio = $true; llena = $true; espera = 'revisar y picar Siguiente' } }
    if ($tx -match 'Enviamos el NIP|coloca los 6 d') { return @{ id = 'nip'; espera = 'el NIP del cliente' } }
    if ($tx -match '\bNueva solicitud\b') { return @{ id = 'tablero'; avanza = '^\s*nueva solicitud\s*$' } }
    return @{ id = 'otra'; espera = $(if ($tx -match 'VAMOS!') { 'iniciar sesion' } else { '' }) }
  }
  if ($fin -eq 'GALGO') {
    if ($ruta -match 'enter-pin') { return @{ id = 'nip'; espera = 'el codigo del cliente' } }
    if ($ruta -match 'enter-address-in-map') { return @{ id = 'mapa'; espera = 'confirmar el mapa (al seguir sale el codigo al cliente)' } }
    if ($ruta -match 'enter-dni') { return @{ id = 'curp'; inicio = $true; llena = $true; pide = 'curp'; avanza = '^(continuar|siguiente)$' } }
    if ($ruta -match 'enter-(person-info|lead-info|product-preferences)|labor-info|confirm-address') { return @{ id = $matches[0]; llena = $true; avanza = '^(continuar|siguiente|confirmar)$' } }
    if ($ruta -match '/checkout-dealer/') { return @{ id = 'otra'; espera = 'revisar' } }
    if ($ruta -match '/dealer/(auth|login)') { return @{ id = 'sesion'; espera = 'iniciar sesion' } }
    if ($tx -match 'Empezar solicitud') { return @{ id = 'empezar'; pideAntes = 'curp'; avanza = '^empezar solicitud$' } }
    if ($tx -match 'Negocio est[aá]ndar') { return @{ id = 'tipo'; pideAntes = 'curp'; avanza = '^negocio est[aá]ndar' } }
    if ($tx -match 'Crear negocio') { return @{ id = 'tablero'; pideAntes = 'curp'; avanza = '^crear negocio$' } }
    return @{ id = 'otra' }
  }
  if ($tx -match 'Autoriza para continuar') { return @{ id = 'nip'; espera = 'el codigo del cliente' } }
  if ($ruta -match '/accounts/register') { return @{ id = 'registro'; inicio = $true; llena = $true; espera = 'poner una contrasena y crear la cuenta' } }
  if ($tx -match 'Detalles de (tu |la )?compra') { return @{ id = 'compra'; llena = $true; avanza = '^(continuar|siguiente)$' } }
  if ($tx -match 'C[oó]mo quieres llenar') { return @{ id = 'forma'; avanza = '^(manualmente|llenar manualmente|manual)\b' } }
  if ($tx -match 'Ingresa tu domicilio') { return @{ id = 'domicilio'; llena = $true; espera = 'revisar y picar Continuar (sigue el codigo del cliente)' } }
  if ($tx -match 'Tus datos son correctos') { return @{ id = 'confirma'; avanza = '^(s[ií].{0,25}|confirmar|continuar)$' } }
  if ($tx -match 'Completa tu perfil') { return @{ id = 'perfil'; llena = $true; pide = 'curp'; avanza = '^(continuar|siguiente)$' } }
  return @{ id = 'otra'; espera = $(if ($tx -match 'c[oó]digo') { 'el codigo' } elseif ($tx -match 'Inicia sesi') { 'iniciar sesion' } else { '' }) }
}

# ---------- ventanas del navegador ----------
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, WindowsBase
if (-not ('NmA' -as [type])) { Add-Type -TypeDefinition @'
using System;using System.Collections.Generic;using System.Text;using System.Runtime.InteropServices;
public static class NmA{
 delegate bool E(IntPtr h,IntPtr l);[DllImport("user32.dll")]static extern bool EnumWindows(E e,IntPtr l);[DllImport("user32.dll")]static extern bool IsWindowVisible(IntPtr h);[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetClassName(IntPtr h,StringBuilder s,int n);[DllImport("user32.dll")]static extern int GetWindowTextLength(IntPtr h);[DllImport("user32.dll")]static extern IntPtr GetWindow(IntPtr h,uint c);
 [DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();[DllImport("user32.dll")]public static extern bool IsWindow(IntPtr h);[DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")]static extern bool SetForegroundWindow(IntPtr h);[DllImport("user32.dll")]static extern bool AttachThreadInput(uint a,uint b,bool f);[DllImport("kernel32.dll")]static extern uint GetCurrentThreadId();[DllImport("user32.dll")]static extern bool SetWindowPos(IntPtr h,IntPtr a,int x,int y,int w,int t,uint f);
 [DllImport("user32.dll")]public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 struct L{public uint s,t;}[DllImport("user32.dll")]static extern bool GetLastInputInfo(ref L l);
 struct F{public uint s;public IntPtr h;public uint f,n,t;}[DllImport("user32.dll")]static extern bool FlashWindowEx(ref F f);
 public static IntPtr[] Todas(){var r=new List<IntPtr>();EnumWindows((h,l)=>{if(IsWindowVisible(h)&&GetWindowTextLength(h)>0&&GetWindow(h,4)==IntPtr.Zero){var c=new StringBuilder(99);GetClassName(h,c,99);if(c.ToString()=="Chrome_WidgetWin_1")r.Add(h);}return true;},IntPtr.Zero);return r.ToArray();}
 public static int Pid(IntPtr h){uint p;GetWindowThreadProcessId(h,out p);return (int)p;}
 [DllImport("user32.dll",EntryPoint="GetWindowLongPtrW")]static extern IntPtr GL(IntPtr h,int i);[DllImport("user32.dll",EntryPoint="SetWindowLongPtrW")]static extern IntPtr SL(IntPtr h,int i,IntPtr v);[DllImport("user32.dll")]static extern bool SetLayeredWindowAttributes(IntPtr h,uint c,byte a,uint f);
 // Chrome duerme las ventanas tapadas por otra 100% opaca y ahi no se puede leer ni llenar. A 254 de 255 se ve igual y ya no cuenta como tapada.
 public static void Clara(IntPtr h,bool si){long x=GL(h,-20).ToInt64();bool l=(x&0x80000)!=0;if(si){if(!l)SL(h,-20,new IntPtr(x|0x80000));SetLayeredWindowAttributes(h,0,254,2);}else if(l){SetLayeredWindowAttributes(h,0,255,2);SL(h,-20,new IntPtr(x&~0x80000L));}}
 public static void Atras(IntPtr h){SetWindowPos(h,new IntPtr(1),0,0,0,0,0x13);}
 public static bool Vuelve(IntPtr h){uint x;var f=GetForegroundWindow();if(f==h)return true;var a=GetWindowThreadProcessId(f,out x);var y=GetCurrentThreadId();AttachThreadInput(y,a,true);SetForegroundWindow(h);AttachThreadInput(y,a,false);return GetForegroundWindow()==h;}
 public static double Quieto(){var l=new L{s=8};GetLastInputInfo(ref l);return unchecked((uint)Environment.TickCount-l.t)/1000.0;}
 public static void Parpadea(IntPtr h){var f=new F{s=(uint)Marshal.SizeOf(typeof(F)),h=h,f=2,n=2,t=0};FlashWindowEx(ref f);}
}
'@ }
$AE = [Windows.Automation.AutomationElement]; $CT = [Windows.Automation.ControlType]; $VP = [Windows.Automation.ValuePattern]; $SI = [Windows.Automation.SelectionItemPattern]; $TG = [Windows.Automation.TogglePattern]; $DE = [Windows.Automation.TreeScope]::Descendants
function Con($t) { return (New-Object Windows.Automation.PropertyCondition ($AE::ControlTypeProperty, $t)) }
$TODO = New-Object Windows.Automation.OrCondition ([Windows.Automation.Condition[]]@((Con $CT::Edit), (Con $CT::ComboBox), (Con $CT::Button), (Con $CT::RadioButton), (Con $CT::CheckBox), (Con $CT::Text), (Con $CT::Hyperlink), (Con $CT::ListItem)))
$CR = New-Object Windows.Automation.CacheRequest; foreach ($prop in $AE::NameProperty, $AE::HelpTextProperty, $AE::AutomationIdProperty, $AE::ControlTypeProperty, $AE::IsEnabledProperty, $AE::IsPasswordProperty, $AE::HasKeyboardFocusProperty, $AE::IsOffscreenProperty, $VP::ValueProperty, $VP::IsReadOnlyProperty, $SI::IsSelectedProperty) { $CR.Add($prop) }
function Que($url) { $h = ''; try { $h = ([Uri]$url).Host.ToLower() } catch { return '' }; foreach ($k in $SITIOS.Keys) { if ($h -match $SITIOS[$k]) { return $k } }; return '' }
function Mira($h) {   # la pestana al frente de esa ventana; $null si no es de una financiera
  $d = $null; try { $d = $AE::FromHandle($h).FindFirst($DE, (Con $CT::Document)) } catch {}; if (-not $d) { return $null }
  $u = ''; try { $u = [string]$d.GetCurrentPattern($VP::Pattern).Current.Value } catch {}; $fin = Que $u; if (-not $fin) { return $null }
  $a = $CR.Activate(); try { $L = $d.FindAll($DE, $TODO) } finally { $a.Dispose() }
  $p = @{ h = $h; url = $u; fin = $fin; ruta = ([Uri]$u).AbsolutePath; doc = $d; campos = @(); botones = @(); radios = @(); textos = '' }; $sb = New-Object Text.StringBuilder; $ult = ''   # muchas paginas ponen la etiqueta arriba, sin ligarla al cuadro (Maxikash la pone abajo: ahi solo cuentan los id)
  foreach ($e in $L) {
    $c = $e.Cached; $t = $c.ControlType; $n = ([string]$c.Name).Trim()
    if ($t -eq $CT::Text) { if ($n) { [void]$sb.AppendLine($n); if ($n.Length -gt 2 -and $n -match '[A-Za-z]{2}') { $ult = $n } } }
    elseif ($t -eq $CT::Edit -or $t -eq $CT::ComboBox) {
      if (-not $n) { $n = ([string]$c.HelpText).Trim() }; if (-not $n -and $fin -ne 'MAXIKASH' -and $ult.Length -lt 60) { $n = $ult }; $ult = ''; $v = ''; try { $v = [string]$e.GetCachedPropertyValue($VP::ValueProperty) } catch {}; $ro = $false; try { $ro = [bool]$e.GetCachedPropertyValue($VP::IsReadOnlyProperty) } catch {}
      $p.campos += @{ e = $e; n = $n; id = [string]$c.AutomationId; v = $v; lista = ($t -eq $CT::ComboBox); ro = $ro; si = $c.IsEnabled; pw = $c.IsPassword; foco = $c.HasKeyboardFocus; k = '' }
    }
    elseif ($t -eq $CT::RadioButton) { $s = $false; try { $s = [bool]$e.GetCachedPropertyValue($SI::IsSelectedProperty) } catch {}; $p.radios += @{ e = $e; n = $n; s = $s } }
    elseif ($t -eq $CT::ListItem) { }
    else { if ($n) { [void]$sb.AppendLine($n) }; if ($t -ne $CT::CheckBox) { $p.botones += @{ e = $e; n = $n; si = $c.IsEnabled } } }
  }
  foreach ($c in $p.campos) { if (-not $c.pw) { $c.k = Clave $c } }
  $p.textos = $sb.ToString(); $p.paso = Paso $fin $p.ruta $p.textos; return $p
}
function Pica($e) {
  foreach ($pt in [Windows.Automation.InvokePattern]::Pattern, $SI::Pattern) { $o = $null; if ($e.TryGetCurrentPattern($pt, [ref]$o)) { if ($pt -eq $SI::Pattern) { $o.Select() } else { $o.Invoke() }; return $true } }
  return $false
}
function Opcion($raiz, $v) {   # la opcion que dice eso (primero igual, luego la que empieza igual)
  $a = $CR.Activate(); try { $L = $raiz.FindAll($DE, (Con $CT::ListItem)) } finally { $a.Dispose() }; $x = (Llano $v) -replace '\W', ''
  foreach ($e in $L) { if (((Llano $e.Cached.Name) -replace '\W', '') -eq $x) { return $e } }; foreach ($e in $L) { $n = (Llano $e.Cached.Name) -replace '\W', ''; if ($x.Length -ge 4 -and $n.StartsWith($x)) { return $e } }; return $null
}
function Pon($p, $c, $v) {
  if ($c.lista) {
    $o = Opcion $c.e $v; if ($o) { return (Pica $o) }   # lista normal de la pagina
    if (-not $c.ro) { try { $c.e.GetCurrentPattern($VP::Pattern).SetValue($v) } catch {} }   # lista donde se escribe y salen opciones
    $o = Opcion $p.doc $v
    if (-not $o) { $x = $null; if ($c.e.TryGetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$x)) { try { if ($x.Current.ExpandCollapseState -eq 'Collapsed') { $x.Expand() } } catch {} }; for ($i = 0; $i -lt 6 -and -not $o; $i++) { Start-Sleep -Milliseconds 250; $o = Opcion $p.doc $v } ; if (-not $o -and $x) { try { $x.Collapse() } catch {} } }
    if ($o) { return (Pica $o) }; return $false
  }
  if ($c.ro) { return $false }; $c.e.GetCurrentPattern($VP::Pattern).SetValue([string]$v); return $true
}

# ---------- la consulta en curso ----------
$script:S = $null; $script:Mias = @{}; $script:Tocada = @{}; $script:Claras = @{}
function Aclara($h) { $k = [long]$h; if ($k -and -not $script:Claras[$k]) { $script:Claras[$k] = $true; [NmA]::Clara([IntPtr]$k, $true) } }
function Termina { foreach ($k in @($script:Claras.Keys)) { if ([NmA]::IsWindow([IntPtr]$k)) { [NmA]::Clara([IntPtr]$k, $false) } }; $script:Claras = @{}; $script:S = $null }
function Nuevo($h) { return @{ h = $h; puse = @{}; mal = @{}; pico = @{}; antes = @{}; aviso = ''; paso = '' } }
function Empieza($p) {
  foreach ($h in @($script:Mias.Keys)) { if (-not [NmA]::IsWindow([IntPtr]$h)) { $script:Mias.Remove($h); $script:Tocada.Remove($h) } elseif (-not $script:Tocada[$h]) { [void][NmA]::PostMessage([IntPtr]$h, 0x10, [IntPtr]::Zero, [IntPtr]::Zero); $script:Mias.Remove($h) } }   # las que abrio este programa y nadie uso se cierran; las usadas se quedan
  $o = [long]$p.h; $script:S = @{ at = (Get-Date); origen = $o; fin = $p.fin; D = @{}; V = @{} }; $script:S.V[$o] = Nuevo $o; $script:S.V[$o].paso = $p.paso.id
  Log "empieza una consulta en $($p.fin)"; Aclara $p.h
  $exe = ''; try { $exe = (Get-Process -Id ([NmA]::Pid($p.h))).Path } catch {}; if (-not $exe) { Log 'no se cual navegador es'; return }
  foreach ($k in $SITIOS.Keys) {
    if ($k -eq $p.fin) { continue }
    $ya = @([NmA]::Todas() | ForEach-Object { [long]$_ }); Start-Process $exe -ArgumentList @('--new-window', $ABRE[$k]); $n = 0; $t = Get-Date
    while (-not $n -and ((Get-Date) - $t).TotalSeconds -lt 12) { foreach ($h in [NmA]::Todas()) { if ($ya -notcontains [long]$h) { $n = [long]$h; break } }; if (-not $n) { Start-Sleep -Milliseconds 40 } }
    if (-not $n) { Log "${k}: no abrio"; continue }
    for ($i = 0; $i -lt 12; $i++) { [NmA]::Atras([IntPtr]$n); $f = [long][NmA]::GetForegroundWindow(); if ($f -eq $n -or $f -eq 0) { [void][NmA]::Vuelve($p.h) }; Start-Sleep -Milliseconds 60 }   # atras, y el teclado regresa a donde estaban
    Aclara $n; $script:Mias[$n] = $k; $script:S.V[$n] = Nuevo $n; Log ("${k}: abierta atras ({0:N1} s)" -f ((Get-Date) - $t).TotalSeconds)
  }
}
function Junta($p, $w) {   # aprende lo que alguien escribio en la ventana que se esta usando
  $D = $script:S.D
  foreach ($c in $p.campos) {
    if (-not $c.k) { continue }; $v = Norma $c.k $c.v; $id = "$($c.k)|$($c.v)"; $es = ($w.antes[$c.k] -eq $id); $w.antes[$c.k] = $id   # se espera a verlo dos veces igual: ya acabo de escribirlo
    if (-not $v -or -not $es -or ($w.puse[$c.k] -and (Igual $c.k $w.puse[$c.k] $v)) -or ($D[$c.k] -and (Igual $c.k $D[$c.k] $v))) { continue }
    Guarda $D $c.k $v; $script:S.at = Get-Date; Log "$($p.fin): dato nuevo ($($c.k))"
  }
}
function Llena($p, $w, $frente) {   # da cuantos campos cambio
  $n = 0
  foreach ($c in $p.campos) {
    if (-not $c.k -or -not $c.si -or ($c.foco -and $frente)) { continue }
    if ([long]$p.h -eq $script:S.origen -and -not $script:S.D[$c.k] -and $frente -and [NmA]::Quieto() -lt 3) { continue }   # donde estan escribiendo, sin estorbar
    $v = Dato $script:S.D $c.k; if (-not $v -or [int]$w.mal[$c.k] -ge 3) { continue }
    $hay = Norma $c.k $c.v; if (-not $hay -and $c.v -and $c.v -match '[1-9A-Za-z]' -and -not $c.lista) { continue }   # hay algo a medio escribir
    if ($hay) { if ((Igual $c.k $hay $v) -or -not $w.puse[$c.k] -or -not (Igual $c.k $hay $w.puse[$c.k])) { continue } }   # ya esta, o lo puso una persona
    $ok = $false; if (-not $frente -and [NmA]::Quieto() -lt 1.5) { return ($n + 1) }; try { $ok = Pon $p $c $v } catch { }; if (-not $frente) { Cuida $script:Frente $p.h }; $w.mal[$c.k] = [int]$w.mal[$c.k] + 1
    if ($ok) { $w.puse[$c.k] = $v; $n++; Log "$($p.fin): puse $($c.k)" } elseif ([int]$w.mal[$c.k] -eq 3) { Log "$($p.fin): no pude poner $($c.k); lo pone una persona" }
  }
  if ($p.radios.Count -and -not @($p.radios | Where-Object { $_.s -and (Es-Def $_.n) }).Count) { foreach ($k in 'cuando', 'uso') { if ($w.puse["r$k"]) { continue }; foreach ($r in $p.radios) { if (-not $r.s -and ((Llano $r.n) -replace '\W', '') -eq ((Llano $DEF[$k]) -replace '\W', '')) { if (Pica $r.e) { if (-not $frente) { Cuida $script:Frente $p.h }; $w.puse["r$k"] = 1; $n++; Log "$($p.fin): elegi $k" } } } } }
  return $n
}
function Es-Def($n) { return @('cuando', 'uso' | ForEach-Object { (Llano $DEF[$_]) -replace '\W', '' }) -contains ((Llano $n) -replace '\W', '') }
function Lista($p) {   # ya no falta nada en esta pantalla?
  foreach ($c in $p.campos) { if ($c.pw) { return $false }; if (-not $c.si -or ($c.ro -and -not $c.lista)) { continue }; if ((Llano "$($c.n) $($c.id)") -match 'opcional|interior|\bint\b') { continue }; if (-not (([string]$c.v).Trim()) -or $c.v -match '^\s*(selecciona|elige|seleccione|--)') { return $false }; if ($c.k -eq 'curp' -and -not (Norma 'curp' $c.v)) { return $false } }
  return $true
}
function Cuida($f, $h) {   # si al escribir en una ventana de atras Windows la paso al frente, se regresa a donde estaban
  if ($f -eq $h -or $f -eq [IntPtr]::Zero) { return }
  for ($i = 0; $i -lt 4; $i++) { if ([NmA]::GetForegroundWindow() -eq $h) { $ok = [NmA]::Vuelve($f); [NmA]::Atras($h); if (-not $ok) { Log 'no se pudo regresar al frente' }; return }; Start-Sleep -Milliseconds 40 }
}
function Vuelta {
  $f = [NmA]::GetForegroundWindow(); $script:Frente = $f; $fl = [long]$f; if ($script:Mias.ContainsKey($fl)) { $script:Tocada[$fl] = $true }
  if ($script:S -and ((Get-Date) - $script:S.at).TotalMinutes -gt 60) { Log 'se acabo el tiempo de la consulta: olvido los datos'; Termina }
  $pf = $null; if (@([NmA]::Todas()) -contains $f) { $pf = Mira $f }
  if ($pf -and $pf.paso.inicio) {
    $w = $null; if ($script:S) { $w = $script:S.V[$fl] }
    if ((-not $w -and -not $script:Mias.ContainsKey($fl)) -or ($w -and $fl -eq $script:S.origen -and $w.paso -eq 'otra-vez')) { Empieza $pf }
  } elseif ($pf -and $script:S -and $fl -eq $script:S.origen) { $script:S.V[$fl].paso = 'otra-vez' }   # la usaron para otra cosa: si vuelve al inicio es otro cliente
  if (-not $script:S) { return }
  if (@([NmA]::Todas()) -contains $f) { Aclara $f }
  foreach ($k in @($script:S.V.Keys)) {
    $h = [IntPtr]$k; if (-not [NmA]::IsWindow($h)) { $script:S.V.Remove($k); continue }
    $w = $script:S.V[$k]; $fr = ($h -eq $f); $p = $(if ($fr) { $pf } else { Mira $h }); if (-not $p) { continue }
    if ($fr) { Junta $p $w }
    $ps = $p.paso; $lug = "$($p.fin)|$($p.ruta)|$($ps.id)"; if ($w.lug -ne $lug) { $w.lug = $lug; $w.mal = @{}; $w.puse = @{}; $w.antes = @{}; $w.pico = @{}; $w.aviso = ''; Log "$($p.fin): pantalla $($ps.id)$(if ($ps.llena) { ' [' + ((@($p.campos | ForEach-Object { $(if ($_.pw) { 'contrasena' } elseif ($_.k) { $_.k } else { '?' + $_.n.Substring(0, [math]::Min(40, $_.n.Length)) }) }) + @($p.radios | ForEach-Object { 'o:' + $_.n.Substring(0, [math]::Min(30, $_.n.Length)) })) -join ', ') + ']' })"; continue }   # pantalla nueva: primero se deja cargar
    if (-not $fr -and [NmA]::Quieto() -lt 1.5) { continue }   # estan tecleando: atras no se mueve nada para no comerse ni una letra
    $n = 0; if ($ps.llena) { $n = [int](Llena $p $w $fr) }; if ($n) { Cuida $f $h; continue }
    if ($k -eq $script:S.origen) { continue }   # donde esta la persona, ella le pica
    $toca = $ps.espera
    if ($ps.avanza -and -not $toca) {
      $falta = $ps.pideAntes -and -not $script:S.D[$ps.pideAntes]
      if (-not $falta -and (-not $fr -or [NmA]::Quieto() -gt 4) -and (-not $ps.llena -or (Lista $p))) {
        if ([int]$w.pico.n -lt 2 -and (-not $w.pico.t -or ((Get-Date) - $w.pico.t).TotalSeconds -gt 8)) {
          $b = $p.botones | Where-Object { $_.si -and (Llano $_.n) -match (Llano $ps.avanza) } | Select-Object -First 1
          if ($b) { $w.pico.n = [int]$w.pico.n + 1; $w.pico.t = Get-Date; Log "$($p.fin): $($ps.id), sigo"; try { [void](Pica $b.e); Cuida $f $h } catch { Log "$($p.fin): $($_.Exception.Message)" } }
        } elseif ([int]$w.pico.n -ge 2 -and ((Get-Date) - $w.pico.t).TotalSeconds -gt 12) { $toca = 'revisar esta pantalla' }
      }
    }
    if ($toca -and $w.aviso -ne $toca -and -not $fr) { $w.aviso = $toca; Log "$($p.fin): espera a una persona ($toca)"; [NmA]::Parpadea($h) }   # solo parpadea su icono en la barra; no sale nada encima
  }
}
if (-not $SoloFunciones) {
  $mx = New-Object Threading.Mutex($false, ('Local\Asistente-' + (Split-Path -Leaf $Base))); try { if (-not $mx.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }
  Log 'arranca'; $err = ''; try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch {}
  while ($true) {
    $ms = $(if ($script:S) { 1200 } else { 2500 })
    try { $sw = [Diagnostics.Stopwatch]::StartNew(); Vuelta; if ($sw.ElapsedMilliseconds -gt 1500) { $ms = [math]::Min(9000, $sw.ElapsedMilliseconds * 2) } }
    catch { $m = $_.Exception.Message; if ($m -ne $err) { $err = $m; Log "aviso: $m (linea $($_.InvocationInfo.ScriptLineNumber))" }; $ms = 4000 }
    Start-Sleep -Milliseconds $ms
  }
}
