# gastos.ps1 - Novamotos: gastos del Proyecto Novamotos para el Ejecutivo (Fer 27-dic: «que se jalen solos los gastos en la compu de Sergio para el ejecutivo»)
# Solo trabaja en la compu de Sergio (el CRM no acepta otra) y solo si el dice que si en su pantalla, una vez.
# Lee una COPIA de «C:\MimosaSergio\PROYECTO NOVAMOTOS AAAA*.xlsx», nada mas las hojas que terminan en BAZ. No abre Excel, no cambia el archivo, no entra al banco.
# Manda sumas por mes, tipo y rubro. No manda conceptos, nombres, cuentas ni saldos. Para apagarlo: borrar gastos-si.txt y crear gastos-no.txt en esta carpeta.
param([switch]$SoloFunciones)
$ErrorActionPreference = 'Stop'
$Aqui = Split-Path -Parent $MyInvocation.MyCommand.Path; $Base = Split-Path -Parent $Aqui; $Utf8 = New-Object Text.UTF8Encoding $false
$Carpeta = $(if ($env:NM_GASTOS) { $env:NM_GASTOS } else { 'C:\MimosaSergio' })
function Anota($t) { try { [IO.File]::AppendAllText((Join-Path $Base 'registro.txt'), (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " gastos: $t`r`n", $Utf8) } catch {} }
$RuF = Join-Path $Aqui 'gastos-ruta.txt'
function Mejor($d, $hondo) {   # el que se guardo al ultimo en esa carpeta
  if (-not $d -or -not (Test-Path -LiteralPath $d)) { return $null }
  return Get-ChildItem -LiteralPath $d -File -Recurse -Depth $hondo -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\s*PROYECTO NOVAMOTOS \d{4}.*\.xls[xm]$' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
function Libro {   # (Fer 27-dic: «no veo el cuadro en la pc de Sergio») si no estaba en C:\MimosaSergio se quedaba callado. Ahora: su carpeta, la que ya se eligio, y si no, escritorio, documentos, descargas y lo que abrio hace poco. Solo se ven nombres
  $f = Mejor $Carpeta 2; if ($f) { return $f }
  if (Test-Path $RuF) { $r = ([IO.File]::ReadAllText($RuF, $Utf8)).Trim(); if ($r) { $f = Mejor (Split-Path -Parent $r) 0; if ($f) { return $f }; if (Test-Path -LiteralPath $r) { return Get-Item -LiteralPath $r } } }
  $l = @(); if ($env:NM_LUGARES) { $l = @($env:NM_LUGARES -split ';') } else {
    try { $l += @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { Join-Path $_.Name 'MimosaSergio' }) } catch {}
    $l += [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), (Join-Path $env:USERPROFILE 'Downloads'), $env:OneDrive
    try { $w = New-Object -ComObject WScript.Shell; $l += @(Get-ChildItem (Join-Path $env:APPDATA 'Microsoft\Windows\Recent') -Filter 'PROYECTO NOVAMOTOS*.lnk' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | ForEach-Object { Split-Path -Parent ($w.CreateShortcut($_.FullName).TargetPath) }) } catch {}
  }
  return @($l | Where-Object { $_ } | Select-Object -Unique | ForEach-Object { Mejor $_ 3 }) | Where-Object { $_ } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
$script:NoLee = ''
try {
Add-Type -ReferencedAssemblies System.Xml, System.IO.Compression, System.IO.Compression.FileSystem -TypeDefinition @'
using System;using System.Collections.Generic;using System.Globalization;using System.IO;using System.IO.Compression;using System.Text;using System.Xml;
public static class NmGas{
 static XmlReader Abre(ZipArchive z,string p){var e=z.GetEntry(p);if(e==null)return null;return XmlReader.Create(e.Open(),new XmlReaderSettings{IgnoreWhitespace=false,DtdProcessing=DtdProcessing.Prohibit,CloseInput=true});}
 static int Col(string r){int n=0;foreach(char c in r){if(c<'A'||c>'Z')break;n=n*26+c-64;}return n-1;}
 static string Lim(string s){return string.Join(" ",(s??"").Replace('\u00a0',' ').Split(new[]{' ','\t','\r','\n'},StringSplitOptions.RemoveEmptyEntries));}
 static bool Num(string s,out double d){d=0;s=Lim(s);if(s=="")return false;if(double.TryParse(s,NumberStyles.Float,CultureInfo.InvariantCulture,out d))return true;bool neg=s.Contains("(")||s.Contains("-");s=s.Replace("$","").Replace(",","").Replace("(","").Replace(")","").Replace("-","").Replace(" ","");if(double.TryParse(s,NumberStyles.Float,CultureInfo.InvariantCulture,out d)){if(neg)d=-d;return true;}return false;}
 static readonly string[] ES={"ene","feb","mar","abr","may","jun","jul","ago","sep","oct","nov","dic"},EN={"jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"};
 public static DateTime Fecha(string s){   // numero de Excel o texto: 2026-12-01, 01/12/2026, dic-26, 5-dic-26, diciembre 2026
  double d;s=Lim(s);if(s=="")return DateTime.MinValue;if(double.TryParse(s,NumberStyles.Float,CultureInfo.InvariantCulture,out d)){if(d>30000&&d<80000)return DateTime.FromOADate(d).Date;return DateTime.MinValue;}
  var p=s.ToLowerInvariant().Split(new[]{'-','/',' ','.'},StringSplitOptions.RemoveEmptyEntries);var l=new List<string>(p);l.RemoveAll(x=>x=="de"||x=="del");int m=0,im=-1;
  for(int i=0;i<l.Count&&im<0;i++)if(l[i].Length>=3)for(int k=0;k<12;k++)if(l[i].StartsWith(ES[k])||l[i].StartsWith(EN[k])){m=k+1;im=i;break;}
  int a=0,q=1,x1,x2,x3;try{
   if(im>=0){if(im+1>=l.Count||!int.TryParse(l[im+1],out a))return DateTime.MinValue;if(im>0&&int.TryParse(l[im-1],out x1))q=x1;}
   else if(l.Count>=3&&int.TryParse(l[0],out x1)&&int.TryParse(l[1],out x2)&&int.TryParse(l[2].Split('t')[0],out x3)){if(x1>1900){a=x1;m=x2;q=x3;}else{q=x1;m=x2;a=x3;}}else return DateTime.MinValue;
   if(a<100)a+=2000;return new DateTime(a,m,q);}catch{return DateTime.MinValue;}
 }
 static string J(string s){var b=new StringBuilder("\"");foreach(char c in s??""){if(c=='"'||c=='\\')b.Append('\\').Append(c);else if(c<32)b.Append(' ');else b.Append(c);}return b.Append('"').ToString();}
 static string N(double d){return Math.Round(d,2).ToString("0.##",CultureInfo.InvariantCulture);}
 class F{public string t,r;public DateTime mes,fec;public double[] v=new double[12];public bool[] h=new bool[12];}
 public static string Lee(string ruta,int anio,string archivo,string guardado){
  using(var z=ZipFile.OpenRead(ruta)){
   var rel=new Dictionary<string,string>();using(var x=Abre(z,"xl/_rels/workbook.xml.rels"))while(x.Read())if(x.NodeType==XmlNodeType.Element&&x.LocalName=="Relationship"){var t=x.GetAttribute("Target");rel[x.GetAttribute("Id")]=t.StartsWith("/")?t.Substring(1):"xl/"+t;}
   var hojas=new List<KeyValuePair<string,string>>();using(var x=Abre(z,"xl/workbook.xml"))while(x.Read())if(x.NodeType==XmlNodeType.Element&&x.LocalName=="sheet"){var n=Lim(x.GetAttribute("name"));if(n.ToUpperInvariant().EndsWith("BAZ"))hojas.Add(new KeyValuePair<string,string>(n,rel[x.GetAttribute("id","http://schemas.openxmlformats.org/officeDocument/2006/relationships")]));}
   var ss=new List<string>();var xs=Abre(z,"xl/sharedStrings.xml");if(xs!=null)using(xs){StringBuilder b=null;bool fon=false;while(xs.Read()){if(xs.NodeType==XmlNodeType.Element){if(xs.LocalName=="si"){b=new StringBuilder();if(xs.IsEmptyElement)ss.Add("");}else if(xs.LocalName=="rPh")fon=true;}else if(xs.NodeType==XmlNodeType.EndElement){if(xs.LocalName=="si")ss.Add(b.ToString());else if(xs.LocalName=="rPh")fon=false;}else if((xs.NodeType==XmlNodeType.Text||xs.NodeType==XmlNodeType.SignificantWhitespace||xs.NodeType==XmlNodeType.Whitespace)&&b!=null&&!fon)b.Append(xs.Value);}}
   var o=new StringBuilder("{\"v\":1,\"archivo\":"+J(archivo)+",\"guardado\":"+J(guardado)+",\"hojas\":{");bool ph=true;
   foreach(var kv in hojas){
    int cT=-1,cR=-1,cF=-1,cM=-1,cI=-1;var L=new List<F>();var fila=new string[12];
    using(var x=Abre(z,kv.Value)){int col=-1;string ty=null;bool enV=false;var tx=new StringBuilder();
     Action cierra=()=>{
      if(cT<0){int t=-1,r=-1,f=-1,m=-1,i=-1;for(int k=0;k<12;k++){var q=Lim(fila[k]).ToUpperInvariant();if(q=="TIPO")t=k;else if(q=="RUBRO")r=k;else if(q=="FECHA")f=k;else if(q=="MES")m=k;else if(q=="IMPORTE")i=k;}if(t>=0&&r>=0&&f>=0){cT=t;cR=r;cF=f;cM=m;cI=i;}}
      else{var w=new F{t=Lim(fila[cT]),r=Lim(fila[cR])};w.fec=Fecha(fila[cF]);w.mes=cM>=0?Fecha(fila[cM]):DateTime.MinValue;bool algo=false;for(int k=0;k<12;k++){if(k==cT||k==cR||k==cF||k==cM)continue;double d;if(Num(fila[k],out d)){w.v[k]=d;w.h[k]=true;algo=true;}}if(algo&&(w.t!=""||w.r!=""||w.fec!=DateTime.MinValue||w.mes!=DateTime.MinValue))L.Add(w);}
     };
     while(x.Read()){
      if(x.NodeType==XmlNodeType.Element){
       if(x.LocalName=="row"){if(!x.IsEmptyElement)Array.Clear(fila,0,12);}
       else if(x.LocalName=="c"){col=Col(x.GetAttribute("r")??"");ty=x.GetAttribute("t");tx.Length=0;if(x.IsEmptyElement)col=-1;}
       else if(x.LocalName=="v"||(x.LocalName=="t"&&ty=="inlineStr"))enV=!x.IsEmptyElement;
      }else if(x.NodeType==XmlNodeType.EndElement){
       if(x.LocalName=="v"||x.LocalName=="t")enV=false;
       else if(x.LocalName=="c"){if(col>=0&&col<12&&tx.Length>0){var q=tx.ToString();int k;fila[col]=ty=="s"&&int.TryParse(q,out k)&&k<ss.Count?ss[k]:ty=="e"?"":q;}col=-1;}
       else if(x.LocalName=="row")cierra();else if(x.LocalName=="sheetData")break;
      }else if(enV)tx.Append(x.Value);
     }}
    if(cT<0)continue;
    // la columna del importe: la que cuadra con el saldo de la siguiente (en unas hojas es la I y en otras la H). Si ninguna cuadra, la del encabezado
    int mej=-1,mc=0,mt=1;for(int c=cR+1;c<11;c++){int ok=0,tot=0;for(int i=1;i<L.Count;i++){var a=L[i-1];var b=L[i];if(!b.h[c]||!b.h[c+1]||!a.h[c+1]||Math.Abs(b.v[c])<0.005)continue;tot++;if(Math.Abs(b.v[c+1]-a.v[c+1]-b.v[c])<0.02)ok++;}if(ok>mc){mc=ok;mt=tot;mej=c;}}
    int ci=mej>=0&&mc>=5?mej:cI;if(ci<0)continue;
    var S=new SortedDictionary<string,double[]>(StringComparer.Ordinal);int n=0,sin=0;var hasta=DateTime.MinValue;var tope=DateTime.Today.AddDays(1);
    foreach(var w in L){if(!w.h[ci])continue;var m=w.mes;if(m==DateTime.MinValue){m=w.fec;if(m!=DateTime.MinValue&&m.Year==anio)sin++;}if(m==DateTime.MinValue||m.Year!=anio)continue;n++;if(w.fec<=tope&&w.fec>hasta)hasta=w.fec;var k=m.ToString("yyyy-MM",CultureInfo.InvariantCulture)+"\u0001"+w.t.ToUpperInvariant()+"\u0001"+w.r.ToUpperInvariant();double[] q;if(!S.TryGetValue(k,out q))S[k]=q=new double[2];q[0]++;q[1]+=w.v[ci];}
    if(!ph)o.Append(',');ph=false;o.Append(J(kv.Key)+":{\"hasta\":"+J(hasta==DateTime.MinValue?"":hasta.ToString("yyyy-MM-dd",CultureInfo.InvariantCulture))+",\"n\":"+n+",\"sinmes\":"+sin+",\"cuadra\":"+(mt>0?(int)Math.Round(100.0*mc/mt):0)+",\"col\":"+J(((char)(65+ci)).ToString())+",\"m\":[");
    bool pr=true;foreach(var q in S){var p=q.Key.Split('\u0001');if(!pr)o.Append(',');pr=false;o.Append("["+J(p[0])+","+J(p[1])+","+J(p[2])+","+(int)q.Value[0]+","+N(q.Value[1])+"]");}o.Append("]}");
   }
   return o.Append("}}").ToString();
  }}
}
'@
} catch { $script:NoLee = $_.Exception.Message }
function LeeLibro($f) {   # sobre una copia: funciona aunque lo tenga abierto en Excel (se lee lo ultimo que guardo)
  $t = Join-Path $env:TEMP ('nm-gastos-' + [guid]::NewGuid().ToString('N') + '.tmp')
  try {
    $e = [IO.File]::Open($f.FullName, 'Open', 'Read', [IO.FileShare]'ReadWrite, Delete'); try { $s = [IO.File]::Create($t); try { $e.CopyTo($s) } finally { $s.Close() } } finally { $e.Close() }
    return [NmGas]::Lee($t, $(if ($f.Name -match '20\d\d') { [int]$Matches[0] } else { (Get-Date).Year }), $f.Name, $f.LastWriteTime.ToString('s'))
  } finally { Remove-Item -LiteralPath $t -Force -ErrorAction SilentlyContinue }
}
if ($SoloFunciones) { return }
$si = Join-Path $Aqui 'gastos-si.txt'; $no = Join-Path $Aqui 'gastos-no.txt'; $ya = Join-Path $Aqui 'gastos-enviado.txt'; $es = Join-Path $Aqui 'gastos-espera.txt'
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch {}
try {
  if (Test-Path $no) { exit 0 }; $k = Join-Path $Base 'oficina.txt'; if (-not (Test-Path $k)) { exit 0 }; $tk = [IO.File]::ReadAllText($k).Trim(); if (-not $tk) { exit 0 }
  # «lo activas ahora el cuadro» (Fer 27-dic): una sola vez por version, si nadie lo contesto no espera la hora. Si Sergio pico «Ahora no» (espera de un dia), se respeta
  $ot = Join-Path $Aqui 'gastos-otra.txt'; if (-not (Test-Path $ot) -or [IO.File]::ReadAllText($ot) -ne '27dic-b') { [IO.File]::WriteAllText($ot, '27dic-b'); if (-not (Test-Path $si) -and (Test-Path $es) -and ([datetime][IO.File]::ReadAllText($es) - (Get-Item $es).LastWriteTime).TotalHours -lt 2) { Remove-Item $es -Force } }
  if ((Test-Path $es) -and (Get-Date) -lt [datetime]([IO.File]::ReadAllText($es))) { exit 0 }
  $f = Libro
  if ($f) {
    $fi = "$($f.Name)|$($f.LastWriteTimeUtc.Ticks)|$($f.Length)"; if ((Test-Path $ya) -and [IO.File]::ReadAllText($ya) -eq $fi) { exit 0 }   # nada nuevo
    if (((Get-Date) - $f.LastWriteTime).TotalSeconds -lt 20) { exit 0 }   # lo esta guardando: a la siguiente vuelta
  }
  $U = 'https://script.google.com/macros/s/AKfycbwSnmGi3-HdNg8AXigUZjpg-gmk5oiy2_CaB6BtMCpOVSK8HNMDojkvSoykQBWkakCN/exec'; try { $c = [IO.File]::ReadAllText((Join-Path $Base 'cfg.json'), $Utf8) | ConvertFrom-Json; if ($c.url) { $U = [string]$c.url } } catch {}
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  function Pide($o) {
    $o.op = 'pnd_gastos'; $o.impr = $tk; $o.pc = $env:COMPUTERNAME; $b = [Text.Encoding]::UTF8.GetBytes((@{ crm = 1; req = $o } | ConvertTo-Json -Compress -Depth 4))
    $q = [Net.WebRequest]::Create($U); $q.Method = 'POST'; $q.ContentType = 'text/plain;charset=utf-8'; $q.AllowAutoRedirect = $false; $q.Timeout = 90000; $q.ContentLength = $b.Length; $w = $q.GetRequestStream(); $w.Write($b, 0, $b.Length); $w.Close()
    $p = $q.GetResponse(); $l = $p.Headers['Location']; if ([int]$p.StatusCode -ge 300 -and $l) { $p.Close(); $q = [Net.WebRequest]::Create($l); $q.Timeout = 90000; $p = $q.GetResponse() }
    $r = New-Object IO.StreamReader($p.GetResponseStream(), [Text.Encoding]::UTF8); $t = $r.ReadToEnd(); $r.Close(); $p.Close(); return ($t | ConvertFrom-Json)
  }
  function Espera($h) { [IO.File]::WriteAllText($es, (Get-Date).AddHours($h).ToString('s')) }
  function Cuadro($texto, $bs, $bn) {   # 'si', 'no' o '' si nadie contesto en 20 min
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    [xml]$x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Gastos al Ejecutivo" Width="420" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True" Background="Transparent" Topmost="True" ShowActivated="False" ShowInTaskbar="True" FontFamily="Segoe UI">
 <Border Background="White" CornerRadius="16" BorderBrush="#D9DEE3" BorderThickness="1" Margin="8" Padding="22,20">
  <StackPanel>
   <TextBlock Text="Gastos al Ejecutivo" FontSize="19" FontWeight="SemiBold" Foreground="#1F2A33"/>
   <TextBlock x:Name="tx" TextWrapping="Wrap" FontSize="15" Foreground="#3E4C59" Margin="0,10,0,16" LineHeight="22"/>
   <Grid><Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="10"/><ColumnDefinition/></Grid.ColumnDefinitions>
    <Button x:Name="n" Grid.Column="0" Height="42" FontSize="15" Background="#EEF2F5" BorderThickness="0" Foreground="#1F2A33" Content="Ahora no"/>
    <Button x:Name="s" Grid.Column="2" Height="42" FontSize="15" FontWeight="SemiBold" Background="#1B9DDA" BorderThickness="0" Foreground="White" Content="Conectar"/>
   </Grid>
  </StackPanel>
 </Border>
</Window>
"@
    $v = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $x)); $script:R = ''; $v.FindName('tx').Text = $texto; $v.FindName('s').Content = $bs
    if ($bn) { $v.FindName('n').Content = $bn } else { $v.FindName('n').Visibility = 'Hidden' }
    $v.FindName('s').Add_Click({ $script:R = 'si'; $v.Close() }); $v.FindName('n').Add_Click({ $script:R = 'no'; $v.Close() })
    $v.Add_Loaded({ $a = [Windows.SystemParameters]::WorkArea; $v.Left = $a.Left + ($a.Width - $v.ActualWidth) / 2; $v.Top = $a.Top + ($a.Height - $v.ActualHeight) / 3 })
    $tm = New-Object Windows.Threading.DispatcherTimer; $tm.Interval = [TimeSpan]::FromMinutes(20); $tm.Add_Tick({ $tm.Stop(); $v.Close() }); $tm.Start(); [void]$v.ShowDialog(); $tm.Stop(); return $script:R
  }
  $o1 = [char]243; $i1 = [char]237; $script:Hab = $false
  if (-not $f -or -not (Test-Path $si)) {
    $r = Pide @{ hola = 1 }; if (-not $r.ok) { Espera $(if ($r.err -eq 'perm') { 24 } else { 1 }); exit 0 }   # no es la compu de Sergio (o el CRM todavia no lo conoce)
    if ($f) {
      $d = $(if ($f.DirectoryName -ne $Carpeta) { "`n`nEs $($f.Name), en $($f.DirectoryName)." } else { '' })
      $z = Cuadro "Soy Ana. Fer pidi$o1 que los gastos de su Proyecto Novamotos salgan solos en el Ejecutivo.`n`nSolo leo las hojas BAZ y mando los totales por rubro. No cambio su Excel ni entro al banco.$d`n`n$([char]191)Lo conecto?" 'Conectar' 'Ahora no'
    } else {
      Anota 'no encontre el Proyecto Novamotos; se le pide que lo elija'
      $z = Cuadro "Soy Ana. Fer pidi$o1 que los gastos de su Proyecto Novamotos salgan solos en el Ejecutivo.`n`nNo encontr$([char]233) ese Excel en esta compu. Si me dice cu$([char]225)l es, solo leo las hojas BAZ y mando los totales por rubro. No lo cambio." 'Elegir Excel' 'Ahora no'
      if ($z -eq 'si') {
        $g = New-Object Microsoft.Win32.OpenFileDialog; $g.Title = 'Elija su Proyecto Novamotos'; $g.Filter = 'Excel|*.xlsx;*.xlsm'
        if ($g.ShowDialog()) { [IO.File]::WriteAllText($RuF, $g.FileName, $Utf8); $f = Get-Item -LiteralPath $g.FileName; $fi = "$($f.Name)|$($f.LastWriteTimeUtc.Ticks)|$($f.Length)" } else { $z = '' }
      }
    }
    if ($z -ne 'si') { Espera $(if ($z -eq 'no') { 24 } else { 1 }); Anota $(if ($z -eq 'no') { 'dijo que ahora no; se le pregunta manana' } else { 'nadie contesto el cuadro' }); exit 0 }
    [IO.File]::WriteAllText($si, (Get-Date).ToString('s')); Anota 'Sergio dijo que si'; $script:Hab = $true
  }
  if ($script:NoLee) { throw $script:NoLee }
  $j = LeeLibro $f; $o = $j | ConvertFrom-Json; $h = @($o.hojas.PSObject.Properties); if (-not $h.Count) { Anota "$($f.Name): no encontre hojas BAZ"; Espera 6; if ($script:Hab) { Remove-Item $si, $RuF -Force -ErrorAction SilentlyContinue; [void](Cuadro "Ese Excel no tiene hojas BAZ. En la siguiente vuelta le pregunto otra vez." 'Entendido' ''); Espera 1 }; exit 0 }
  $r = Pide @{ j = $j }; if ($r.ok) { [IO.File]::WriteAllText($ya, $fi); Anota "enviado $($f.Name), $($h.Count) hojas: $(@($h | ForEach-Object { "$($_.Name) $($_.Value.n) al $($_.Value.hasta) col $($_.Value.col) cuadra $($_.Value.cuadra)%" }) -join ', ')" } else { Anota "el CRM no lo recibio: $($r.err)"; Espera 1 }
  if ($script:Hab) { [void](Cuadro $(if ($r.ok) { "Listo, ya mand$([char]233) los totales. De aqu$i1 en adelante van solos cada vez que guarde su Excel." } else { 'El CRM no los recibi' + $o1 + '. Lo intento otra vez en una hora.' }) 'Entendido' '') }
} catch { $m = $_.Exception.Message; Anota "ERROR $m"; if ($script:Hab) { try { [void](Cuadro "No pude leer su Excel: $m`n`nLo intento otra vez en una hora." 'Entendido' '') } catch {} }; try { [IO.File]::WriteAllText($es, (Get-Date).AddHours(1).ToString('s')) } catch {}; exit 0 }
exit 0
