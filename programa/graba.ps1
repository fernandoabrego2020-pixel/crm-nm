# graba.ps1 - Novamotos: graba la ventana de la financiera mientras el asistente ayuda (Fer 2-ene: «Asistente de financieras: solo graba la pantalla cuando se active, no es necesario Claude»)
# Solo esa ventana y solo con una consulta en curso. Tapa contrasenas y codigos, no graba donde se inicia sesion, y el cuadro dice «grabando».
# Se queda en esta compu, en «grabaciones»: 7 dias o 1 GB, lo que pase primero. No se manda a ningun lado. Si algo falla, el asistente sigue igual.
if (-not ('NmG' -as [type])) { Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;using System.Collections.Generic;using System.Drawing;using System.Drawing.Imaging;using System.IO;using System.Runtime.InteropServices;
public class NmG{
 struct R{public int l,t,r,b;}[DllImport("user32.dll")]static extern bool GetWindowRect(IntPtr h,out R r);[DllImport("dwmapi.dll")]static extern int DwmGetWindowAttribute(IntPtr h,int a,out R r,int n);[DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();
 FileStream f;BinaryWriter w;List<uint> pos=new List<uint>(),tam=new List<uint>();int W,H;ulong ult=0;public string Ruta;public int Cuadros{get{return tam.Count;}}public long Bytes{get{return f==null?0:f.Length;}}
 static ImageCodecInfo J=Array.Find(ImageCodecInfo.GetImageEncoders(),x=>x.MimeType=="image/jpeg");
 void T(string s){foreach(char c in s)w.Write((byte)c);}
 public NmG(string ruta,int ancho,int alto){Ruta=ruta;W=ancho;H=alto;f=new FileStream(ruta,FileMode.Create,FileAccess.ReadWrite,FileShare.Read);w=new BinaryWriter(f);
  T("RIFF");w.Write(0);T("AVI ");T("LIST");w.Write(192);T("hdrl");T("avih");w.Write(56);w.Write(500000);w.Write(0);w.Write(0);w.Write(0x10);w.Write(0);w.Write(0);w.Write(1);w.Write(W*H);w.Write(W);w.Write(H);for(int i=0;i<4;i++)w.Write(0);
  T("LIST");w.Write(116);T("strl");T("strh");w.Write(56);T("vids");T("MJPG");w.Write(0);w.Write(0);w.Write(0);w.Write(1);w.Write(2);w.Write(0);w.Write(0);w.Write(W*H);w.Write(-1);w.Write(0);w.Write((short)0);w.Write((short)0);w.Write((short)W);w.Write((short)H);
  T("strf");w.Write(40);w.Write(40);w.Write(W);w.Write(H);w.Write((short)1);w.Write((short)24);T("MJPG");w.Write(W*H*3);for(int i=0;i<4;i++)w.Write(0);T("LIST");w.Write(4);T("movi");w.Flush();}
 void Cuenta(){long p=f.Position;f.Seek(4,0);w.Write((uint)(p-8));f.Seek(48,0);w.Write(tam.Count);f.Seek(140,0);w.Write(tam.Count);f.Seek(216,0);w.Write((uint)(fin-220));f.Seek(p,0);w.Flush();}
 long fin=224;
 public static Rectangle Donde(IntPtr h){R r;if(DwmGetWindowAttribute(h,9,out r,16)!=0)GetWindowRect(h,out r);return Rectangle.FromLTRB(r.l,r.t,r.r,r.b);}
 public bool Pon(IntPtr h,Rectangle[] tapa,string letrero){   // true si guardo un cuadro; si la pantalla no cambio no guarda nada
  if(f==null||GetForegroundWindow()!=h)return false;var d=Donde(h);if(d.Width<200||d.Height<200)return false;
  using(var b=new Bitmap(W,H,PixelFormat.Format24bppRgb))using(var c=new Bitmap(d.Width,d.Height,PixelFormat.Format24bppRgb)){
   using(var g=Graphics.FromImage(c)){g.CopyFromScreen(d.Left,d.Top,0,0,d.Size);foreach(var t in tapa??new Rectangle[0]){if(t.Width>0&&t.Height>0)g.FillRectangle(Brushes.Black,t.X-d.Left-3,t.Y-d.Top-3,t.Width+6,t.Height+6);}}
   if(GetForegroundWindow()!=h)return false;
   double k=Math.Min((double)W/d.Width,(double)(H-22)/d.Height);using(var g=Graphics.FromImage(b)){g.Clear(Color.Black);g.InterpolationMode=System.Drawing.Drawing2D.InterpolationMode.HighQualityBilinear;g.DrawImage(c,new Rectangle(0,0,(int)(d.Width*k),(int)(d.Height*k)));}
   ulong s=1469598103934665603;for(int y=0;y<H;y+=7)for(int x=0;x<W;x+=7){var p=b.GetPixel(x,y);s=(s^(ulong)((p.R>>4)<<8|(p.G>>4)<<4|p.B>>4))*1099511628211;}if(s==ult)return false;ult=s;
   using(var g=Graphics.FromImage(b))using(var l=new Font("Arial",11))g.DrawString(DateTime.Now.ToString("dd/MM HH:mm:ss")+"  "+letrero,l,Brushes.White,6,H-20);
   using(var m=new MemoryStream())using(var q=new EncoderParameters(1)){q.Param[0]=new EncoderParameter(System.Drawing.Imaging.Encoder.Quality,45L);b.Save(m,J,q);var z=m.ToArray();
    f.Seek(fin,0);pos.Add((uint)(fin-220));tam.Add((uint)z.Length);T("00dc");w.Write(z.Length);w.Write(z);if((z.Length&1)==1)w.Write((byte)0);fin=f.Position;Cuenta();}
   return true;}}
 public void Cierra(){if(f==null)return;f.Seek(fin,0);T("idx1");w.Write(tam.Count*16);for(int i=0;i<tam.Count;i++){T("00dc");w.Write(0x10);w.Write(pos[i]);w.Write(tam[i]);}Cuenta();w.Close();f=null;}
}
'@ }
$GraD = Join-Path $Base 'grabaciones'; $script:Gra = $null; $script:GraMal = $false; $script:GraAt = [datetime]::MinValue
function GrabaLimpia {   # 7 dias o 1 GB
  try { $l = @(Get-ChildItem $GraD -Filter *.avi -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending); $s = 0; foreach ($x in $l) { $s += $x.Length; if ($x.LastWriteTime -lt (Get-Date).AddDays(-7) -or $s -gt 1GB) { Remove-Item -LiteralPath $x.FullName -Force -ErrorAction SilentlyContinue } } } catch {}
}
function GrabaFin { if ($script:Gra) { $g = $script:Gra; $script:Gra = $null; try { $g.Cierra(); if ($g.Cuadros) { Log "grabacion: $(Split-Path -Leaf $g.Ruta) ($($g.Cuadros) cuadros)" } else { Remove-Item -LiteralPath $g.Ruta -Force -ErrorAction SilentlyContinue } } catch {} } }
function Graba($p) {
  if ($script:GraMal -or -not $script:S -or (Get-Date) -lt $script:GraAt) { return }
  try {
    if ($p.paso.espera -match 'iniciar sesion') { return }   # donde se escribe la contrasena no se graba
    if (-not $script:Gra) {
      [void][IO.Directory]::CreateDirectory($GraD); GrabaLimpia; if ((New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($GraD))).AvailableFreeSpace -lt 3GB) { $script:GraMal = $true; Log 'grabacion: queda poco espacio, no se graba'; return }
      $script:Gra = New-Object NmG ((Join-Path $GraD ((Get-Date).ToString('yyyy-MM-dd HHmmss') + " $($p.fin.ToLower()).avi")), 1280, 742)
    }
    $t = New-Object 'Collections.Generic.List[Drawing.Rectangle]'
    foreach ($c in $p.campos) { if ($c.pw -or $p.paso.id -eq 'nip' -or (Llano "$($c.n) $($c.id)") -match 'nip|codigo|otp|\bpin\b|contrasena|password') { try { $r = $c.e.Current.BoundingRectangle; if (-not $r.IsEmpty) { $t.Add((New-Object Drawing.Rectangle ([int]$r.X), ([int]$r.Y), ([int]$r.Width), ([int]$r.Height))) } } catch { return } } }   # si no se sabe donde tapar, no se guarda
    [void]$script:Gra.Pon($p.h, $t.ToArray(), "$($p.fin) $($p.paso.id)"); $script:GraAt = (Get-Date).AddMilliseconds(900)
    if ($script:Gra.Bytes -gt 150MB) { GrabaFin }
  } catch { $script:GraMal = $true; Log "grabacion: no se pudo ($($_.Exception.Message)); el asistente sigue"; GrabaFin }
}
