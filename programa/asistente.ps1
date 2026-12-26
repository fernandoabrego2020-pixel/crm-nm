# asistente.ps1 - Novamotos: al empezar una consulta en una financiera abre las otras dos en PESTANAS de la misma ventana y regresa a donde estaban;
# en cuanto alguien entra a una de esas pestanas, la llena con lo que ya se escribio y sigue solo hasta donde le toca a una persona. (Fer 24-dic: «sin abrir otro Edge, solo otras pestanas»)
# Reglas: solo lee y llena la pestana que se esta viendo, nunca pisa lo que alguien escribio, y espera cuando piden sesion, contrasena, codigo, captcha o fotos.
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
$SUCN = @{ lerma = 'Lerma'; atlacomulco = 'Atlacomulco'; santiago = 'Santiago'; tenancingo = 'Tenancingo'; valle = 'Valle'; aodes = 'Aodes'; almoloya = 'Almoloya' }   # el link de Atrato ya no trae agencia fija (24-dic: a todas les salia Lerma); se elige la de esta compu
$DEF.comercio = 'Novamotos'; $sn = $SUCN[[string]$Cfg.suc]; if ($sn) { $DEF.sucursal = "Novamotos $sn" }
$ApaF = Join-Path $Aqui 'asistente-apagado.txt'; $ActF = Join-Path $Aqui 'asistente-activo.txt'   # el cuadro para apagarlo lo pone ventanas.ps1
function Vivo { try { if ($script:S) { [IO.File]::WriteAllText($ActF, $script:S.id) } } catch {} }
function Apagado { return [IO.File]::Exists($ApaF) }
$SITIOS = [ordered]@{ MAXIKASH = '(^|\.)maxikash-app\.com$'; GALGO = '(^|\.)galgo\.com$'; ATRATO = '(^|\.)atratopago\.com$' }
$ABRE = @{ MAXIKASH = 'https://maxikash-app.com/MaxiKash/'; GALGO = 'https://www.galgo.com/mx/dealer/deals'; ATRATO = 'https://app.atratopago.com/v3/accounts/register' }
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
  if ($e -match '\bsucursal\b') { return 'sucursal' }; if ($e -match '\bcomercio\b') { return 'comercio' }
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
    if ($tx -match 'Empezar solicitud') { return @{ id = 'empezar'; inicio = $true; avanza = 'empezar solicitud' } }
    if ($tx -match 'Negocio est[aá]ndar') { return @{ id = 'tipo'; inicio = $true; avanza = 'negocio est[aá]ndar' } }
    if ($tx -match 'Crear negocio') { return @{ id = 'tablero'; avanza = 'crear negocio\s*$' } }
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
 public static string T(IntPtr h){var s=new StringBuilder(400);GetWindowText(h,s,400);return s.ToString();}[DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetWindowText(IntPtr h,StringBuilder s,int n);public static bool Es(IntPtr h){var c=new StringBuilder(99);GetClassName(h,c,99);return c.ToString()=="Chrome_WidgetWin_1";}
 public static bool Vuelve(IntPtr h){uint x;var f=GetForegroundWindow();if(f==h)return true;var a=GetWindowThreadProcessId(f,out x);var y=GetCurrentThreadId();AttachThreadInput(y,a,true);SetForegroundWindow(h);AttachThreadInput(y,a,false);return GetForegroundWindow()==h;}
 public static double Quieto(){var l=new L{s=8};GetLastInputInfo(ref l);return unchecked((uint)Environment.TickCount-l.t)/1000.0;}
 public static void Parpadea(IntPtr h){var f=new F{s=(uint)Marshal.SizeOf(typeof(F)),h=h,f=2,n=2,t=0};FlashWindowEx(ref f);}
}
'@ }
if (-not ('NmF' -as [type])) { Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;using System.Drawing;using System.Windows.Forms;using System.Runtime.InteropServices;
public class NmF:Form{
 struct R{public int l,t,r,b;}[DllImport("user32.dll")]static extern bool GetWindowRect(IntPtr h,out R r);[DllImport("dwmapi.dll")]static extern int DwmGetWindowAttribute(IntPtr h,int a,out R r,int n);
 [DllImport("user32.dll")]static extern bool SetWindowPos(IntPtr h,IntPtr a,int x,int y,int w,int t,uint f);[DllImport("user32.dll")]static extern bool SetProcessDPIAware();[DllImport("user32.dll")]static extern bool SetProcessDpiAwarenessContext(IntPtr c);
 public static void Dpi(){try{if(SetProcessDpiAwarenessContext((IntPtr)(-4)))return;}catch{}try{SetProcessDPIAware();}catch{}}
 Bitmap B;protected override bool ShowWithoutActivation{get{return true;}}
 protected override CreateParams CreateParams{get{var c=base.CreateParams;c.ExStyle|=0x08000000|0x80|0x8;return c;}}
 protected override void OnPaintBackground(PaintEventArgs e){}
 protected override void OnPaint(PaintEventArgs e){e.Graphics.DrawImageUnscaled(B,0,0);}
 protected override void WndProc(ref Message m){if(m.Msg==0x21){m.Result=(IntPtr)4;return;}base.WndProc(ref m);}
 protected override void Dispose(bool d){base.Dispose(d);if(B!=null){B.Dispose();B=null;}}
 public static NmF Pon(IntPtr h){R r;if(DwmGetWindowAttribute(h,9,out r,16)!=0)GetWindowRect(h,out r);var v=SystemInformation.VirtualScreen;int x=Math.Max(r.l,v.Left),y=Math.Max(r.t,v.Top),w=Math.Min(r.r,v.Right)-x,t=Math.Min(r.b,v.Bottom)-y;if(w<200||t<200)return null;
  var b=new Bitmap(w,t,System.Drawing.Imaging.PixelFormat.Format32bppRgb);b.SetResolution(96,96);using(var g=Graphics.FromImage(b))g.CopyFromScreen(x,y,0,0,new Size(w,t));
  var f=new NmF{FormBorderStyle=FormBorderStyle.None,ShowInTaskbar=false,StartPosition=FormStartPosition.Manual,AutoScaleMode=AutoScaleMode.None,Text="",B=b};f.Opacity=0.998;
  SetWindowPos(f.Handle,(IntPtr)(-1),x,y,w,t,0x10);f.Show();SetWindowPos(f.Handle,(IntPtr)(-1),x,y,w,t,0x10|0x40);f.Refresh();Application.DoEvents();return f;}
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
    else { if ($n) { [void]$sb.AppendLine($n) }; if ($t -ne $CT::CheckBox) { $p.botones += @{ e = $e; n = $n; si = $c.IsEnabled; fuera = $c.IsOffscreen } } }
  }
  foreach ($c in $p.campos) { if (-not $c.pw) { $c.k = Clave $c; if ($fin -ne 'ATRATO' -and @('sucursal', 'comercio') -contains $c.k) { $c.k = '' } } }
  $p.textos = $sb.ToString(); $p.paso = Paso $fin $p.ruta $p.textos; return $p
}
function Barra-Dice($h) {   # cual financiera es segun la barra de direcciones, si la pagina no se pudo leer
  try { foreach ($e in $AE::FromHandle($h).FindAll($DE, (Con $CT::Edit))) { $v = ''; try { $v = [string]$e.GetCurrentPattern($VP::Pattern).Current.Value } catch {}; if ($v -match '^(https?://)?[\w.-]+\.\w{2,}(:\d+)?(/|$)') { return (Que $(if ($v -match '^https?://') { $v } else { "https://$v" })) } } } catch {}; return ''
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
$TITULO = '^seller\b|galgo|maxi ?web|maxi ?kash|atrato'
$TITS = @{ MAXIKASH = 'maxi ?(web|kash)'; GALGO = 'galgo|^seller\b'; ATRATO = 'atrato' }; $AbriF = Join-Path $Aqui 'asistente-abri.json'
$script:S = $null; $script:Abri = @(); $script:Vistas = @(); $script:AbreT = @(); $script:LlegaId = ''; $script:VistaAt = Get-Date
function Termina { $script:S = $null }
function Nuevo { return @{ puse = @{}; mal = @{}; pico = @{}; antes = @{}; aviso = ''; paso = '' } }
function Pestanas($h) { try { return @($AE::FromHandle($h).FindAll($DE, (Con $CT::TabItem))) } catch { return @() } }
function Actual($h) {   # la pestana que se esta viendo
  $n = [NmA]::T($h); $o = $null
  foreach ($e in (Pestanas $h)) { try { if (-not $e.GetCurrentPattern($SI::Pattern).Current.IsSelected) { continue }; if (-not $o) { $o = $e }; $x = [string]$e.Current.Name; if ($x.Length -gt 3 -and $n.StartsWith($x.Substring(0, [math]::Min(12, $x.Length)))) { return $e } } catch {} }
  return $o
}
function Nombre($e) { try { return ($e.GetRuntimeId() -join '.') } catch { return '' } }
# tapa: mientras se abren las pestanas se deja encima una foto de la misma ventana, para que no se vea el brinco (Fer 24-dic: «que solo abra discretamente»)
function Tapa($h) { try { return [NmF]::Pon($h) } catch { Log "tapa: $($_.Exception.Message)"; return $null } }
function Destapa($t) { if ($t) { try { $t.Close(); $t.Dispose() } catch {} } }
function Guarda-Abri { try { [IO.File]::WriteAllText($AbriF, (@{ abri = @($script:Abri); vistas = @($script:Vistas | Select-Object -Last 40) } | ConvertTo-Json -Depth 4 -Compress), $Utf8) } catch {} }
function Lee-Abri { try { if ([IO.File]::Exists($AbriF)) { $j = [IO.File]::ReadAllText($AbriF, $Utf8) | ConvertFrom-Json; $script:Abri = @($j.abri | Where-Object { $_ } | ForEach-Object { @{ fin = [string]$_.fin; id = [string]$_.id; vista = [bool]$_.vista } }); $script:Vistas = @($j.vistas | ForEach-Object { [string]$_ }) } } catch {} }
function Abre($h, $fins) {   # abre esas financieras juntas, atras, y deja al frente la que se estaba usando
  $fins = @($fins); if (-not $fins.Count -or (Apagado)) { return $true }; $ya = @($script:AbreT | Where-Object { ((Get-Date) - $_).TotalSeconds -lt 60 })
  if ($ya.Count -ge 3) { Log 'ya abrio varias en este minuto: no abre mas'; return $false }; $script:AbreT = $ya + (Get-Date)   # candado: nunca se quedan abriendose solas
  $exe = ''; try { $exe = (Get-Process -Id ([NmA]::Pid($h))).Path } catch {}; if (-not $exe) { Log 'no se cual navegador es'; return $false }
  $mia = Actual $h; if (-not $mia) { Log 'no encontre las pestanas: no abre nada'; return $false }
  $casa = Nombre $mia; $an = @(Pestanas $h | ForEach-Object { Nombre $_ }); $t = Get-Date; $tapa = Tapa $h; $tp = [bool]$tapa; $nu = @(); $bien = $false
  try {
    Start-Process $exe -ArgumentList @($fins | ForEach-Object { $ABRE[$_] })
    while (((Get-Date) - $t).TotalSeconds -lt 9) {
      if ($tapa -and ((Get-Date) - $t).TotalSeconds -gt 4) { Destapa $tapa; $tapa = $null }   # nunca se queda congelada
      Start-Sleep -Milliseconds 40; $nu = @(Pestanas $h | Where-Object { $q = Nombre $_; $q -and $an -notcontains $q })
      if ($nu.Count) { if ((Nombre (Actual $h)) -ne $casa) { Regresa $mia } elseif ($nu.Count -ge $fins.Count) { $bien = $true; break } }
    }
    if ($bien) { Start-Sleep -Milliseconds 150; if ((Nombre (Actual $h)) -ne $casa) { Regresa $mia; Start-Sleep -Milliseconds 120 } } else { Regresa $mia }
  } finally { Destapa $tapa }
  for ($i = 0; $i -lt [math]::Min($nu.Count, $fins.Count); $i++) { $script:Abri += @{ fin = $fins[$i]; id = (Nombre $nu[$i]); vista = $false }; $script:Vistas += (Nombre $nu[$i]) }
  Guarda-Abri; Log ("abri {0} atras y regrese ({1:N1} s{2}): {3}" -f $nu.Count, ((Get-Date) - $t).TotalSeconds, $(if ($tp) { ', tapado' }), ((Nombre (Actual $h)) -eq $casa)); return $true
}
function Regresa($e) { try { $e.GetCurrentPattern($SI::Pattern).Select() } catch { try { [void](Pica $e) } catch {} } }
function Llega($h, $fin) {   # apenas entran a una financiera quedan listas las que falten, una sola vez por pestana: si cierran una, no vuelve
  $e = Actual $h; $id = Nombre $e; if (-not $id -or $script:Vistas -contains $id) { return }
  if ($script:LlegaId -ne $id) { $script:LlegaId = $id; $script:LlegaAt = Get-Date }; if ([NmA]::Quieto() -lt 0.7 -and ((Get-Date) - $script:LlegaAt).TotalSeconds -lt 8) { return }   # no a media tecleada
  $L = @(Pestanas $h); $fal = @(); foreach ($k in $SITIOS.Keys) { if ($k -ne $fin -and -not @($L | Where-Object { try { [string]$_.Current.Name -match $TITS[$k] } catch { $false } }).Count) { $fal += $k } }
  if (Abre $h $fal) { $script:Vistas += $id; if (-not @($script:Abri | Where-Object { $_.id -eq $id }).Count) { $script:Abri += @{ fin = $fin; id = $id; vista = $false } }; Guarda-Abri }
}
function Empieza($p) {
  $script:S = @{ id = (Get-Date).ToString('s'); at = (Get-Date); fin = $p.fin; D = @{}; V = @{} }; foreach ($k in $SITIOS.Keys) { $script:S.V[$k] = Nuevo }; $script:S.V[$p.fin].paso = $p.paso.id; Log "empieza una consulta en $($p.fin)"; Deta 'fin' "$($script:S.id.Substring(11, 5))|$($p.fin)|empieza aqui"; Vivo
  $mi = Nombre (Actual $p.h); $hay = @(Pestanas $p.h | ForEach-Object { Nombre $_ }); $script:Vistas += $mi
  $script:Abri = @($script:Abri | Where-Object { -not $_.vista -and $_.id -ne $mi -and $_.fin -ne $p.fin -and $hay -contains $_.id })   # las que nadie ha usado con otro cliente se aprovechan
  $fal = @($SITIOS.Keys | Where-Object { $k = $_; $k -ne $p.fin -and -not @($script:Abri | Where-Object { $_.fin -eq $k }).Count })
  if ($fal.Count) { [void](Abre $p.h $fal) } else { Log 'ya estaban abiertas las otras dos' }; Guarda-Abri; $script:S.at = Get-Date
}
function Junta($p, $w) {   # aprende lo que alguien escribio en la ventana que se esta usando
  $D = $script:S.D
  foreach ($c in $p.campos) {
    if (-not $c.k) { continue }; $v = Norma $c.k $c.v; $id = "$($c.k)|$($c.v)"; $es = ($w.antes[$c.k] -eq $id -or [NmA]::Quieto() -gt 1); $w.antes[$c.k] = $id   # se espera a verlo dos veces igual, o a que dejen de teclear un segundo: ya acabo de escribirlo
    if (-not $v -or -not $es -or ($w.puse[$c.k] -and (Igual $c.k $w.puse[$c.k] $v)) -or ($D[$c.k] -and (Igual $c.k $D[$c.k] $v))) { continue }
    if ($c.k -eq 'curp' -and $D.curp -and $D.curp.Substring(0, 10) -ne $v.Substring(0, 10)) { Log 'es otro cliente: olvido los datos del anterior'; $D.Clear() }
    Guarda $D $c.k $v; $script:S.at = Get-Date; Log "$($p.fin): dato nuevo ($($c.k))"
  }
}
function Llena($p, $w) {   # da cuantos campos cambio
  $n = 0; $q = [NmA]::Quieto()
  foreach ($c in $p.campos) {
    if (-not $c.k -or -not $c.si -or ($c.foco -and $q -lt 2)) { continue }
    if ($p.fin -eq $script:S.fin -and -not $script:S.D[$c.k] -and $q -lt 3) { continue }   # donde estan escribiendo, sin estorbar
    $v = Dato $script:S.D $c.k; if (-not $v -or [int]$w.mal[$c.k] -ge 3) { continue }
    $hay = Norma $c.k $c.v; if (-not $hay -and $c.v -and $c.v -match '[1-9A-Za-z]' -and -not $c.lista) { continue }   # hay algo a medio escribir
    if ($hay) { if ((Igual $c.k $hay $v) -or -not $w.puse[$c.k] -or -not (Igual $c.k $hay $w.puse[$c.k])) { continue } }   # ya esta, o lo puso una persona
    $ok = $false; try { $ok = Pon $p $c $v } catch { }; $w.mal[$c.k] = [int]$w.mal[$c.k] + 1
    if ($ok) { $w.puse[$c.k] = $v; $n++; Log "$($p.fin): puse $($c.k)" } elseif ([int]$w.mal[$c.k] -eq 3) { Log "$($p.fin): no pude poner $($c.k); lo pone una persona" }
  }
  if ($p.radios.Count -and -not @($p.radios | Where-Object { $_.s -and (Es-Def $_.n) }).Count) { foreach ($k in 'cuando', 'uso') { if ($w.puse["r$k"]) { continue }; foreach ($r in $p.radios) { if (-not $r.s -and ((Llano $r.n) -replace '\W', '') -eq ((Llano $DEF[$k]) -replace '\W', '')) { if (Pica $r.e) { $w.puse["r$k"] = 1; $n++; Log "$($p.fin): elegi $k" } } } } }
  return $n
}
function Es-Def($n) { return @('cuando', 'uso' | ForEach-Object { (Llano $DEF[$_]) -replace '\W', '' }) -contains ((Llano $n) -replace '\W', '') }
function Lista($p) {   # ya no falta nada en esta pantalla?
  foreach ($c in $p.campos) { if ($c.pw) { return $false }; if (-not $c.si -or ($c.ro -and -not $c.lista)) { continue }; if ((Llano "$($c.n) $($c.id)") -match 'opcional|interior|\bint\b') { continue }; if (-not (([string]$c.v).Trim()) -or $c.v -match '^\s*(selecciona|elige|seleccione|--)') { return $false }; if ($c.k -eq 'curp' -and -not (Norma 'curp' $c.v)) { return $false } }
  return $true
}
# (Fer 24-dic: «que yo me entere cuando usen cada uno de los sistemas»): solo cual sistema y a que hora; nada del cliente. El agente lo manda al CRM
function Uso($k) { $f = Join-Path $Aqui ('uso-' + (Get-Date).ToString('yyyy-MM-dd') + '.txt'); for ($i = 0; $i -lt 4; $i++) { try { [IO.File]::AppendAllText($f, (Get-Date).ToString('HH:mm') + "|$k`r`n"); return } catch { Start-Sleep -Milliseconds 40 } } }
# (Fer 26-dic: «que cuente uso como que se activo y que internamente registren como se uso, si mandaron el codigo o que paso»): hora, sistema y que paso; nada del cliente. Sube con el registro de cada hora
function Deta($k, $x) { $f = Join-Path $Aqui ('detalle-' + (Get-Date).ToString('yyyy-MM-dd') + '.txt'); for ($i = 0; $i -lt 4; $i++) { try { [IO.File]::AppendAllText($f, (Get-Date).ToString('HH:mm:ss') + "|$k|$x`r`n", $Utf8); return } catch { Start-Sleep -Milliseconds 40 } } }
$DICE = @{ fotos = 'fotos de la INE'; datos = 'datos del cliente'; registro = 'datos del cliente'; curp = 'datos del cliente'; sesion = 'pide iniciar sesion'; mapa = 'mapa: falta mandar el codigo'; domicilio = 'domicilio: falta mandar el codigo' }
function Cuenta($p, $w, $ps, $antes) {   # cada cosa se anota una vez por consulta y por financiera
  $que = @(); $w.vio = @($w.vio)
  if ($ps.id -eq 'nip') { $que += 'se le mando el codigo al cliente' } elseif ($DICE[$ps.id]) { $que += $DICE[$ps.id] } elseif ($ps.id -eq 'otra' -and $ps.espera -eq 'iniciar sesion') { $que += 'pide iniciar sesion' }
  if ($antes -eq 'nip' -and $ps.id -ne 'nip') { if ($ps.id -eq 'tablero' -or $ps.espera -match 'sesion') { $que += 'salieron de la pantalla del codigo' } elseif (-not $DICE[$ps.id] -and $ps.espera -notmatch 'codigo') { $w.paso2 = 1; $que += 'paso la pantalla del codigo' } }
  if ($w.paso2 -and $ps.id -ne 'tablero') { $t = Llano $p.textos; $si = $t -match '\b(aprobad[oa]|autorizad[oa]|felicidades)\b'; $no = $t -match '\b(rechazad[oa]|no (fue|es|pudo ser) (aprobad|autorizad|posible)|no aprobad[oa])'; if ($no) { $que += 'la pagina dice que no' } elseif ($si) { $que += 'la pagina dice aprobado' } }
  foreach ($x in $que) { if ($w.vio -notcontains $x) { $w.vio += $x; Deta 'fin' "$($script:S.id.Substring(11, 5))|$($p.fin)|$x" } }
}
function Vuelta {
  $f = [NmA]::GetForegroundWindow(); if ($script:S -and ((Get-Date) - $script:S.at).TotalMinutes -gt 45) { Log 'se acabo el tiempo de la consulta: olvido los datos'; Termina }
  if (-not [NmA]::Es($f) -or (-not $script:S -and [NmA]::T($f) -notmatch $TITULO)) { return }   # las demas paginas ni se tocan (con una consulta en curso solo se ve la direccion: Galgo les pone titulos que no dicen Galgo)
  $script:VistaAt = Get-Date; $p = Mira $f; if (-not $p) { if (-not $script:S) { $k = Barra-Dice $f; if ($k) { if (-not $script:DijeBarra) { $script:DijeBarra = 1; Log 'la pagina no se deja leer; por la direccion si se cual es' }; Llega $f $k } }; return }; $ps = $p.paso
  if ($ps.inicio) { if (-not $script:S -or ($p.fin -eq $script:S.fin -and $script:S.V[$p.fin].paso -eq 'otra-vez')) { Empieza $p; return } }
  elseif ($script:S -and $p.fin -eq $script:S.fin -and $ps.id -eq 'tablero') { $script:S.V[$p.fin].paso = 'otra-vez' }   # regreso al tablero: lo que empiece despues es otro cliente
  if (-not $script:S) { Llega $f $p.fin; return }; Vivo; $w = $script:S.V[$p.fin]; $mia = ($p.fin -eq $script:S.fin)
  if (-not $mia) { foreach ($a in $script:Abri) { if ($a.fin -eq $p.fin -and -not $a.vista) { $a.vista = $true; Guarda-Abri } } }
  Cuenta $p $w $ps ([string]$w.lug -replace '^.*\|', ''); Junta $p $w
  $lug = "$($p.fin)|$($p.ruta)|$($ps.id)"; if ($w.lug -ne $lug) { if ($w.lug -match '\|tablero$' -and [int]$w.pico.n) { $w.arranco = $true }; $w.lug = $lug; $w.mal = @{}; $w.puse = @{}; $w.antes = @{}; $w.pico = @{}; $w.aviso = ''; Log "$($p.fin): pantalla $($ps.id)$(if ($ps.llena) { ' [' + ((@($p.campos | ForEach-Object { $(if ($_.pw) { 'contrasena' } elseif ($_.k) { $_.k } else { '?' + $_.n.Substring(0, [math]::Min(40, $_.n.Length)) }) }) + @($p.radios | ForEach-Object { 'o:' + $_.n.Substring(0, [math]::Min(30, $_.n.Length)) })) -join ', ') + ']' })"; if ($mia) { return } }
  $n = 0; if ($ps.llena) { $n = [int](Llena $p $w); if ($n -and -not $mia -and -not $script:S.uso) { $script:S.uso = $true; Uso 'fin'; Deta 'fin' "$($script:S.id.Substring(11, 5))|$($p.fin)|la lleno el asistente" } }; if ($n -or $mia) { return }   # donde empezo la persona, ella le pica
  $toca = $ps.espera; if ($ps.id -eq 'tablero' -and $w.arranco) { $toca = 'ya empezo una con este cliente' }   # si regresan al tablero a ver otra cosa, no crea otro negocio
  if ($ps.avanza -and -not $toca) {
    $falta = $ps.pideAntes -and -not $script:S.D[$ps.pideAntes]
    if (-not $falta -and [NmA]::Quieto() -gt 1.5 -and (-not $ps.llena -or (Lista $p))) {
      if ([int]$w.pico.n -lt 2 -and (-not $w.pico.t -or ((Get-Date) - $w.pico.t).TotalSeconds -gt 8)) {
        $b = $p.botones | Where-Object { $_.si -and (Llano $_.n) -match (Llano $ps.avanza) } | Sort-Object { [int]$_.fuera } | Select-Object -First 1
        if ($b) { $w.pico.n = [int]$w.pico.n + 1; $w.pico.t = Get-Date; Log "$($p.fin): $($ps.id), sigo"; try { [void](Pica $b.e) } catch { Log "$($p.fin): $($_.Exception.Message)" } }
      } elseif ([int]$w.pico.n -ge 2 -and ((Get-Date) - $w.pico.t).TotalSeconds -gt 12) { $toca = 'revisar esta pantalla' }
    }
  }
  if ($toca -and $w.aviso -ne $toca) { $w.aviso = $toca; Log "$($p.fin): espera a una persona ($toca)" }
}
if (-not $SoloFunciones) {
  $mx = New-Object Threading.Mutex($false, ('Local\Asistente-' + (Split-Path -Leaf $Base))); try { if (-not $mx.WaitOne(0)) { exit 0 } } catch [Threading.AbandonedMutexException] { }
  if (Apagado) { exit 0 }; [NmF]::Dpi(); Lee-Abri; Log 'arranca'; $err = ''; try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch {}
  while ($true) {
    if (Apagado) { Log 'lo apagaron desde el cuadro'; Deta 'fin' 'apagaron el asistente'; exit 0 }
    if (-not $script:S -and ((Get-Date) - $script:VistaAt).TotalMinutes -gt 3) { Log 'ya no hay financieras a la vista: se apaga'; exit 0 }
    $ms = $(if ($script:S) { 600 } else { 1500 })
    try { $sw = [Diagnostics.Stopwatch]::StartNew(); Vuelta; if ($sw.ElapsedMilliseconds -gt 500) { $ms = [math]::Min($(if ($script:S) { 2000 } else { 6000 }), $sw.ElapsedMilliseconds * 3) } }   # pagina pesada: se mira menos seguido
    catch { $m = $_.Exception.Message; if ($m -ne $err) { $err = $m; Log "aviso: $m (linea $($_.InvocationInfo.ScriptLineNumber))" }; $ms = 4000 }
    Start-Sleep -Milliseconds $ms
  }
}
