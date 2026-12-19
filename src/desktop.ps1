$ErrorActionPreference = 'Stop'
$cultureName=if ($env:BLUR_LANGUAGE -eq 'ru') {'ru-RU'} else {'en-US'}
[Threading.Thread]::CurrentThread.CurrentUICulture=[Globalization.CultureInfo]::GetCultureInfo($cultureName)
$translations=@{
    ru=@{
        Title='Настройки'
        Effect='Размытие обоев'
        EffectTip='Размывает обои во время работы. При бездействии обои снова становятся чёткими.'
        Strength='Интенсивность'
        StrengthName='Интенсивность размытия в процентах'
        StrengthTip='Задаёт силу размытия от 1 до 100%. Изменение сразу видно на обоях.'
        Delay='Время бездействия'
        DelayName='Время бездействия в секундах'
        DelayTip='Когда все окна свёрнуты или закрыты, обои становятся чёткими через указанное число секунд после последнего движения мыши или нажатия клавиши.'
        DelayRange='От 1 до 86 400 секунд'
        Seconds='с'
        AutoStart='Запускать при входе в Windows'
        AutoStartTip='Открывает Desktop Blur в трее при входе в твою учётную запись Windows.'
        On='Вкл.'
        Off='Выкл.'
        TrayOn='Desktop Blur — включён'
        TrayOff='Desktop Blur — выключен'
        Close='Закрыть'
        RefreshError='Не удалось обновить обои.'
        NoWallpaperLayer='Не удалось найти слой обоев Проводника.'
        InvalidDesktopBounds='Не удалось определить размеры рабочего стола.'
        NoDesktopIcons='Не удалось найти слой значков рабочего стола.'
        AutoStartError='Не удалось изменить автозапуск.'
    }
    en=@{
        Title='Settings'
        Effect='Wallpaper blur'
        EffectTip='Blurs the wallpaper while you work. The wallpaper becomes sharp again when the desktop is idle.'
        Strength='Blur strength'
        StrengthName='Blur strength in percent'
        StrengthTip='Adjusts the blur from 1% to 100%. Changes appear on the wallpaper immediately.'
        Delay='Idle time'
        DelayName='Idle time in seconds'
        DelayTip='When all windows are minimized or closed, the wallpaper becomes sharp after this many seconds without mouse or keyboard activity.'
        DelayRange='1 to 86,400 seconds'
        Seconds='s'
        AutoStart='Start when signing in to Windows'
        AutoStartTip='Starts Desktop Blur in the system tray when you sign in to Windows.'
        On='On'
        Off='Off'
        TrayOn='Desktop Blur — enabled'
        TrayOff='Desktop Blur — disabled'
        Close='Close'
        RefreshError='Could not refresh the wallpaper.'
        NoWallpaperLayer='Could not find the Explorer wallpaper layer.'
        InvalidDesktopBounds='Could not determine the desktop bounds.'
        NoDesktopIcons='Could not find the desktop icons layer.'
        AutoStartError='Could not change the startup setting.'
    }
}
$uiText=if ($env:BLUR_LANGUAGE -eq "ru") {$translations.ru} else {$translations.en}
function Write-Diagnostic([string]$text) {
    if (!$env:BLUR_LOG) { return }
    $line = '{0:yyyy-MM-dd HH:mm:ss.fff} renderer pid={1} {2}' -f [DateTime]::Now,$PID,$text
    if ($env:BLUR_LOG) { [IO.File]::AppendAllText($env:BLUR_LOG,$line+[Environment]::NewLine) }
}
trap {
    Write-Diagnostic ("ERROR {0} at {1}" -f $_.Exception.ToString(),$_.InvocationInfo.PositionMessage)
    break
}
Write-Diagnostic "Starting Windows=$([Environment]::OSVersion.Version) session=$([Diagnostics.Process]::GetCurrentProcess().SessionId)"
Add-Type -AssemblyName System.Drawing,System.Windows.Forms
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class DesktopHost {
    [DllImport("user32", CharSet=CharSet.Unicode)]
    static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    public static IntPtr Child(IntPtr parent,IntPtr after,string cls) {return FindWindowEx(parent,after,cls,null);}
    [DllImport("user32")] public static extern IntPtr SendMessageTimeout(IntPtr h,uint msg,IntPtr w,IntPtr l,uint flags,uint ms,out IntPtr result);
    [DllImport("user32")] public static extern bool SetWindowPos(IntPtr h, IntPtr after,int x,int y,int w,int height,uint flags);
    [DllImport("user32")] public static extern IntPtr GetParent(IntPtr window);
    [DllImport("user32")] public static extern bool GetClientRect(IntPtr h,out Rect rect);
    [DllImport("user32", EntryPoint="GetWindowLongW")] public static extern int GetStyle(IntPtr h,int index);
    [DllImport("user32")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [StructLayout(LayoutKind.Sequential)] public struct Rect {public int left,top,right,bottom;}
    [StructLayout(LayoutKind.Sequential)] struct Input { public uint size,tick; }
    [DllImport("user32")] static extern bool GetLastInputInfo(ref Input i);
    delegate bool WindowVisitor(IntPtr window, IntPtr state);
    [DllImport("user32")] static extern bool EnumWindows(WindowVisitor visit,IntPtr state);
    [DllImport("user32")] static extern bool IsIconic(IntPtr window);
    [DllImport("user32")] static extern bool GetWindowRect(IntPtr window,out Rect rect);
    [DllImport("user32")] static extern IntPtr MonitorFromWindow(IntPtr window,uint flags);
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr window,System.Text.StringBuilder name,int length);
    [DllImport("dwmapi")] static extern int DwmGetWindowAttribute(IntPtr window,int attribute,out int value,int size);
    [DllImport("user32")] static extern IntPtr GetAncestor(IntPtr window,uint flag);
    [DllImport("user32")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32")] static extern uint GetDpiForWindow(IntPtr h);
    static bool PassivePopup(IntPtr h,int ex,string cls,Rect bounds) {
        // Toast hosts can request APPWINDOW as well as NOACTIVATE.
        if ((ex & 0x08000000)!=0) return true;
        switch(cls) {
            case "ToastWnd": case "ToastWindow": case "ToastWindowClass":
            case "ToastChildWindowClass": case "NotificationCenterWindow":
                return true;
        }
        // Electron notifications share the main Chromium class. Exclude only
        // passive, small, topmost popups without a caption or resize frame.
        if (!cls.StartsWith("Chrome_WidgetWin_",StringComparison.Ordinal) ||
            (ex & 8)==0 || GetForegroundWindow()==h) return false;
        int style=GetStyle(h,-16);
        if ((style & unchecked((int)0x80000000))==0 || (style & 0x00c40000)!=0) return false;
        double scale=Math.Max(96u,GetDpiForWindow(h))/96.0;
        return bounds.right-bounds.left<=520*scale && bounds.bottom-bounds.top<=240*scale;
    }
    public static string VisibleApp(IntPtr shellView) {
        string found=null;
        IntPtr desktopRoot=GetAncestor(shellView,2);
        EnumWindows(delegate(IntPtr h,IntPtr unused) {
            if(h==desktopRoot && IsWindowVisible(h)) return false;
            if(!IsWindowVisible(h) || IsIconic(h)) return true;
            int ex=GetStyle(h,-20);
            if((ex&0x40000)==0 && (ex&(0x80|0x08000000))!=0) return true;
            int cloaked;
            if(DwmGetWindowAttribute(h,14,out cloaked,4)==0 && cloaked!=0) return true;
            Rect bounds;
            if(!GetWindowRect(h,out bounds) || bounds.right<=bounds.left || bounds.bottom<=bounds.top || MonitorFromWindow(h,0)==IntPtr.Zero) return true;
            var name=new System.Text.StringBuilder(256);
            GetClassName(h,name,name.Capacity);
            switch(name.ToString()) {
                case "Progman": case "WorkerW": case "Shell_TrayWnd": case "Shell_SecondaryTrayWnd":
                case "NotifyIconOverflowWindow": case "TopLevelWindowForOverflowXamlIsland":
                case "Windows.UI.Core.CoreWindow":
                case "#32768": case "tooltips_class32": return true;
            }
            if(PassivePopup(h,ex,name.ToString(),bounds)) return true;
            found=name.ToString();
            return false;
        },IntPtr.Zero);
        return found;
    }

    [DllImport("dwmapi")] static extern int DwmSetWindowAttribute(IntPtr h,int attribute,ref int value,int size);
    [StructLayout(LayoutKind.Sequential)] struct Margins {public int left,right,top,bottom;}
    [DllImport("dwmapi")] static extern int DwmExtendFrameIntoClientArea(IntPtr h,ref Margins m);
    public static bool Acrylic(IntPtr h){
        int material=3; // DWMSBT_TRANSIENTWINDOW (desktop acrylic).
        if(DwmSetWindowAttribute(h,38,ref material,4)!=0)return false;
        var m=new Margins{left=-1,right=-1,top=-1,bottom=-1};
        return DwmExtendFrameIntoClientArea(h,ref m)==0;
    }
    [DllImport("shell32",CharSet=CharSet.Unicode)] static extern int SetCurrentProcessExplicitAppUserModelID(string id);
    public static void IdentifyApplication() {
        Marshal.ThrowExceptionForHR(SetCurrentProcessExplicitAppUserModelID("DesktopBlur.Horizon"));
    }
    [DllImport("user32")] static extern IntPtr SendMessageW(IntPtr window,uint message,IntPtr w,IntPtr l);
    public static void SetWindowIcons(IntPtr window,IntPtr small,IntPtr large) {
        SendMessageW(window,0x80,IntPtr.Zero,small);
        SendMessageW(window,0x80,new IntPtr(1),large);
    }
    public static void SetCaptionTheme(IntPtr h,bool light) {
        int dark=light?0:1;
        int caption=light?0x00F3F3F3:0x00202020;
        DwmSetWindowAttribute(h,20,ref dark,4);
        DwmSetWindowAttribute(h,35,ref caption,4);
    }
    [DllImport("user32")] static extern uint MsgWaitForMultipleObjectsEx(uint count,IntPtr handles,uint timeout,uint mask,uint flags);
    public static void WaitForInput(uint ms){MsgWaitForMultipleObjectsEx(0,IntPtr.Zero,ms,0x04ff,4);}
    public static void DismissDesktopTip(IntPtr view) {
        if(view==IntPtr.Zero)return;
        IntPtr list=Child(view,IntPtr.Zero,"SysListView32");
        if(list==IntPtr.Zero)return;
        IntPtr tip,ignored;
        const uint LVM_GETTOOLTIPS=0x1000+78, TTM_POP=0x400+28;
        if(SendMessageTimeout(list,LVM_GETTOOLTIPS,IntPtr.Zero,IntPtr.Zero,2,40,out tip)==IntPtr.Zero ||
           tip==IntPtr.Zero || !IsWindowVisible(tip))return;
        SendMessageTimeout(tip,TTM_POP,IntPtr.Zero,IntPtr.Zero,2,40,out ignored);
    }
    public static uint Idle() {
        var i=new Input {size=8};
        if (!GetLastInputInfo(ref i)) throw new InvalidOperationException(Environment.GetEnvironmentVariable("BLUR_LANGUAGE")=="ru"?"Не удалось определить время бездействия.":"Could not read idle time.");
        return unchecked((uint)Environment.TickCount-i.tick);
    }
}
'@
[DesktopHost]::IdentifyApplication()
$zero=[IntPtr]::Zero
[void][DesktopHost]::SetThreadDpiAwarenessContext([IntPtr](-4))
function Find-Child($parent,$after,$class) {
    [DesktopHost]::Child($parent,$after,$class)
}
$prog=Find-Child $zero $zero 'Progman'
$result=$zero
[void][DesktopHost]::SendMessageTimeout($prog,0x052c,[IntPtr]13,[IntPtr]1,2,500,[ref]$result)
$view=Find-Child $prog $zero 'SHELLDLL_DefView'
$hostWindow=$zero
$after=$zero
if ($view -ne $zero -and (Find-Child $prog $zero 'WorkerW') -ne $zero) {
    # Raised desktop: insert between the shell view and its wallpaper sibling.
    $hostWindow=$prog
    $after=$view
} else {
    $owner=$prog
    if ($view -eq $zero) {
        $owner=$zero
        do {
            $owner=Find-Child $zero $owner 'WorkerW'
        } while ($owner -ne $zero -and (Find-Child $owner $zero 'SHELLDLL_DefView') -eq $zero)
    }
    if ($owner -ne $zero) {
        $hostWindow=Find-Child $zero $owner 'WorkerW'
        if ($hostWindow -eq $zero) {
            $hostWindow=$owner
            $after=Find-Child $owner $zero 'SHELLDLL_DefView'
        }
    }
}
Write-Diagnostic "Explorer Progman=$prog view=$view host=$hostWindow insertAfter=$after"
if ($hostWindow -eq $zero) {throw $uiText.NoWallpaperLayer}
$rect=New-Object DesktopHost+Rect
if (![DesktopHost]::GetClientRect($hostWindow,[ref]$rect) -or $rect.right -le 0) {throw $uiText.InvalidDesktopBounds}
Add-Type -ReferencedAssemblies System.Drawing,System.Windows.Forms -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.ComponentModel;

public static class CropMatch {
    [DllImport("user32")] static extern bool PrintWindow(IntPtr h,IntPtr dc,uint flags);
    public static string Detail;
    struct Sample { public int X,Y; public Color Pixel; }

    public static RectangleF Measure(IntPtr worker,string path,int width,int height) {
        using(var source=new Bitmap(path))
        using(var reference=new Bitmap(width,height)) {
            using(var graphics=Graphics.FromImage(reference)) {
                var dc=graphics.GetHdc();
                bool ok;
                try {ok=worker!=IntPtr.Zero && PrintWindow(worker,dc,2);}
                finally {graphics.ReleaseHdc(dc);}
                if(!ok){Detail="wallpaper surface unavailable";return RectangleF.Empty;}
            }
            return Match(source,reference);
        }
    }

    public static RectangleF Match(Bitmap source,Bitmap reference) {
        int width=reference.Width,height=reference.Height;
        float scale=Math.Max((float)width/source.Width,(float)height/source.Height);
        float w=source.Width*scale,h=source.Height*scale;
        var center=new RectangleF((width-w)/2,(height-h)/2,w,h);
        var points=new Sample[24*16];
        var colors=new System.Collections.Generic.HashSet<int>();
        int index=0;
        for(int y=0;y<16;y++) for(int x=0;x<24;x++){
            int px=(2*x+1)*width/48,py=(2*y+1)*height/32;
            Color pixel=reference.GetPixel(px,py);
            points[index++]=new Sample{X=px,Y=py,Pixel=pixel};
            colors.Add(pixel.ToArgb());
        }
        if(colors.Count<8){Detail="reference has too little detail";return RectangleF.Empty;}
        int[] errors=new int[points.Length];
        Func<RectangleF,double> score=delegate(RectangleF rect){
            for(int i=0;i<points.Length;i++){
                Sample p=points[i];
                int sx=Math.Min(source.Width-1,Math.Max(0,(int)((p.X+0.5-rect.X)*source.Width/rect.Width)));
                int sy=Math.Min(source.Height-1,Math.Max(0,(int)((p.Y+0.5-rect.Y)*source.Height/rect.Height)));
                Color c=source.GetPixel(sx,sy);
                errors[i]=Math.Abs(p.Pixel.R-c.R)+Math.Abs(p.Pixel.G-c.G)+Math.Abs(p.Pixel.B-c.B);
            }
            // Ignore the largest residuals: an icon or label may cover a sample.
            Array.Sort(errors);
            int count=points.Length*4/5,total=0;
            for(int i=0;i<count;i++)total+=errors[i];
            return total/(double)count;
        };
        RectangleF best=center; double baseline=score(center),cost=baseline;
        Action<RectangleF> consider=delegate(RectangleF r){double s=score(r);if(s<cost){cost=s;best=r;}};
        consider(new RectangleF(0,0,width,height));
        bool vertical=h-height>w-width;
        float excess=vertical?h-height:w-width;
        Func<float,RectangleF> crop=delegate(float shift){return new RectangleF(vertical?center.X:-shift,vertical?-shift:center.Y,w,h);};
        for(int i=0;i<=64;i++)consider(crop(excess*i/64));
        float anchor=vertical?-best.Y:-best.X;
        float reach=excess/64;
        for(int i=0;i<=32;i++)consider(crop(Math.Max(0,Math.Min(excess,anchor-reach+2*reach*i/32))));
        Detail=String.Format("centerError={0:F2} bestError={1:F2} bestRect={2}",baseline,cost,best);
        return cost<18 && baseline-cost>0.25 ? best : center;
    }
}

public sealed class LivePreview : IDisposable {
    readonly System.Diagnostics.Process process;
    readonly System.Threading.AutoResetEvent wake = new System.Threading.AutoResetEvent(false);
    readonly object gate = new object();
    readonly System.Threading.Thread thread;
    readonly Func<Image,IntPtr> render;
    int requested, sequence;
    bool stopped;
    IntPtr completed;
    string error;
    [DllImport("gdi32")] static extern bool DeleteObject(IntPtr image);
    public LivePreview(string exe,int width,int height,string style,bool tiled,Color background,RectangleF matched) {
        render=img=>WallpaperSurface.Render(width,height,img,style,tiled,background,matched);
        var start=new System.Diagnostics.ProcessStartInfo(exe,"--preview-worker");
        start.UseShellExecute=false;start.CreateNoWindow=true;
        start.RedirectStandardInput=true;start.RedirectStandardOutput=true;
        process=System.Diagnostics.Process.Start(start);
        thread=new System.Threading.Thread(Work);thread.IsBackground=true;thread.Start();
    }
    public void Request(int value,bool full) {
        lock(gate){requested=value+(full?100:0);sequence++;}
        wake.Set();
    }
    void Work() {
        try {
            using(var input=new System.IO.BinaryReader(process.StandardOutput.BaseStream)){
                int last=0;
                for(;;){
                    wake.WaitOne();
                    int cmd,version;
                    lock(gate){if(stopped)return;cmd=requested;version=sequence;}
                    if(version==last)continue;
                    last=version;
                    process.StandardInput.BaseStream.WriteByte((byte)cmd);
                    process.StandardInput.BaseStream.Flush();
                    int length=input.ReadInt32();
                    if(length<=0)throw new System.IO.InvalidDataException(Environment.GetEnvironmentVariable("BLUR_LANGUAGE")=="ru"?"Пустой кадр предпросмотра.":"Empty preview frame.");
                    byte[] bytes=input.ReadBytes(length);
                    if(bytes.Length!=length)throw new System.IO.EndOfStreamException();
                    using(var stream=new System.IO.MemoryStream(bytes,false))
                    using(var image=Image.FromStream(stream)){
                        IntPtr frame=render(image);
                        lock(gate){
                            if(stopped || (cmd>100 && version!=sequence)){DeleteObject(frame);continue;}
                            if(completed!=IntPtr.Zero)DeleteObject(completed);
                            completed=frame;
                        }
                    }
                }
            }
        }catch(Exception e){lock(gate){if(!stopped)error=e.Message;}}
    }
    public IntPtr Take(){lock(gate){if(error!=null)throw new InvalidOperationException(error);var frame=completed;completed=IntPtr.Zero;return frame;}}
    public void Dispose(){
        lock(gate){stopped=true;}
        wake.Set();
        if(!process.HasExited)process.Kill();
        thread.Join();process.Dispose();wake.Dispose();
        if(completed!=IntPtr.Zero)DeleteObject(completed);
    }
}

public sealed class CursorFade : System.Windows.Forms.Form {
    [StructLayout(LayoutKind.Sequential)] struct CursorInfo { public int size,flags; public IntPtr handle; public System.Drawing.Point point; }
    [StructLayout(LayoutKind.Sequential)] struct IconInfo { public int icon,x,y; public IntPtr mask,color; }
    [DllImport("user32")] static extern bool GetCursorInfo(ref CursorInfo info);
    [DllImport("user32")] static extern bool GetIconInfo(IntPtr h,out IconInfo info);
    [DllImport("user32")] static extern bool DrawIconEx(IntPtr dc,int x,int y,IntPtr h,int w,int height,uint step,IntPtr brush,uint flags);
    [DllImport("gdi32")] static extern bool DeleteObject(IntPtr h);
    [DllImport("user32")] static extern IntPtr WindowFromPoint(System.Drawing.Point point);
    [DllImport("user32")] static extern IntPtr GetAncestor(IntPtr h,uint flag);
    [DllImport("magnification")] static extern bool MagInitialize();
    [DllImport("magnification")] static extern bool MagUninitialize();
    [DllImport("magnification")] static extern bool MagShowSystemCursor(bool show);
    readonly string marker;
    bool initialized,hidden,unavailable,holding;
    System.Drawing.Point wakePoint;
    IntPtr sprite;
    System.Drawing.Point hotspot;
    public CursorFade(string marker) {
        this.marker=marker;
        FormBorderStyle=System.Windows.Forms.FormBorderStyle.None;
        ShowInTaskbar=false;TopMost=true;StartPosition=System.Windows.Forms.FormStartPosition.Manual;
        BackColor=System.Drawing.Color.Magenta;TransparencyKey=BackColor;
    }
    protected override bool ShowWithoutActivation {get{return true;}}
    protected override System.Windows.Forms.CreateParams CreateParams {get{
        var p=base.CreateParams;p.ExStyle|=0x080800A0;return p;
    }}
    protected override void OnPaint(System.Windows.Forms.PaintEventArgs e){
        base.OnPaint(e);
        if(sprite==IntPtr.Zero)return;
        var dc=e.Graphics.GetHdc();
        try{DrawIconEx(dc,0,0,sprite,ClientSize.Width,ClientSize.Height,0,IntPtr.Zero,3);}
        finally{e.Graphics.ReleaseHdc(dc);}
    }
    [DllImport("dwmapi")] static extern int DwmFlush();
    [DllImport("user32")] static extern bool GetCursorPos(out System.Drawing.Point p);
    [DllImport("user32")] static extern IntPtr SendMessageTimeoutW(IntPtr h,uint msg,IntPtr w,IntPtr l,uint flags,uint ms,out IntPtr result);

    void DrawAt(System.Drawing.Point p,int alpha) {
        Location=new System.Drawing.Point(p.X-hotspot.X,p.Y-hotspot.Y);
        Opacity=alpha/255.0;
        if(!Visible){Show();Refresh();}
    }
    void RefreshNativePointer() {
        System.Drawing.Point p;
        if(!GetCursorPos(out p))return;
        IntPtr h=WindowFromPoint(p),hit,unused;
        if(h==IntPtr.Zero || (IsHandleCreated && h==Handle))return;
        // Ask the actual window which cursor belongs at the current hit point.
        // This does not move the pointer or reset the Windows idle timer.
        int xy=(p.X&65535)|((p.Y&65535)<<16);
        if(SendMessageTimeoutW(h,0x84,IntPtr.Zero,new IntPtr(xy),2,40,out hit)==IntPtr.Zero)return;
        SendMessageTimeoutW(h,0x20,h,new IntPtr((0x200<<16)|((int)hit.ToInt64()&65535)),2,40,out unused);
    }
    public void Restore(){
        holding=false;
        if(hidden){
            if(!MagShowSystemCursor(true))return;
            RefreshNativePointer();
            DwmFlush();
            hidden=false;
            System.IO.File.Delete(marker);
            if(Visible)Hide();
            RefreshNativePointer();
        } else if(Visible)Hide();
    }
    public void UpdateFade(int alpha,IntPtr desktop,IntPtr taskbar,IntPtr trayOverflow){
        if(unavailable || (alpha==255 && !hidden && !holding))return;
        System.Drawing.Point point;
        if(!GetCursorPos(out point)){Restore();return;}
        // Keep the last opaque frame over the native pointer at rest. A real
        // move after enabling the native cursor lets Explorer take over.
        if(holding && alpha==255){
            var native=new CursorInfo();native.size=Marshal.SizeOf(native);
            if(point!=wakePoint || (GetCursorInfo(ref native) && native.handle!=IntPtr.Zero && native.handle!=sprite)){
                Restore();
                RefreshNativePointer();
            }
            return;
        }
        if(holding){
            // Idle again at the same point: reuse the visible sprite for the fade.
            System.IO.File.WriteAllText(marker,"1");
            if(!MagShowSystemCursor(false)){System.IO.File.Delete(marker);Restore();return;}
            hidden=true;holding=false;
        }
        var root=GetAncestor(WindowFromPoint(point),2);
        if(root!=desktop && root!=taskbar && !(trayOverflow!=IntPtr.Zero && root==trayOverflow) &&
            !(hidden && IsHandleCreated && root==Handle)){Restore();return;}
        if(!hidden){
            var ci=new CursorInfo();ci.size=Marshal.SizeOf(ci);
            if(!GetCursorInfo(ref ci) || ci.flags!=1 || ci.handle!=System.Windows.Forms.Cursors.Arrow.Handle)return;
            IconInfo info;
            if(!GetIconInfo(ci.handle,out info))return;
            try {
                using(var mask=System.Drawing.Image.FromHbitmap(info.mask)){
                    ClientSize=new System.Drawing.Size(mask.Width,info.color==IntPtr.Zero?mask.Height/2:mask.Height);
                }
            }finally{DeleteObject(info.mask);if(info.color!=IntPtr.Zero)DeleteObject(info.color);}
            hotspot=new System.Drawing.Point(info.x,info.y);
            sprite=ci.handle;
            if(!initialized)initialized=MagInitialize();
            if(!initialized){unavailable=true;return;}
            System.IO.File.WriteAllText(marker,"1");
            DrawAt(point,255);
            DwmFlush();
            if(!MagShowSystemCursor(false)){Hide();System.IO.File.Delete(marker);unavailable=true;return;}
            hidden=true;
        }
        DrawAt(point,alpha);
        if(alpha==255 && MagShowSystemCursor(true)){
            RefreshNativePointer();
            DwmFlush();
            hidden=false;
            holding=true;
            wakePoint=point;
            System.IO.File.Delete(marker);
        }
    }
    protected override void Dispose(bool disposing){
        if(disposing){Restore();if(initialized){MagUninitialize();initialized=false;}}
        base.Dispose(disposing);
    }
}

public sealed class TrayMenuColors : System.Windows.Forms.ProfessionalColorTable {
    readonly Color background, border, hover;
    public TrayMenuColors(bool light) {
        UseSystemColors=false;
        background=light ? Color.FromArgb(249,249,249) : Color.FromArgb(39,39,39);
        border=light ? Color.FromArgb(205,205,205) : Color.FromArgb(65,65,65);
        hover=light ? Color.FromArgb(232,232,232) : Color.FromArgb(60,60,60);
    }
    public override Color ToolStripDropDownBackground { get { return background; } }
    public override Color MenuBorder { get { return border; } }
    public override Color MenuItemBorder { get { return hover; } }
    public override Color MenuItemSelected { get { return hover; } }
    public override Color MenuItemSelectedGradientBegin { get { return hover; } }
    public override Color MenuItemSelectedGradientEnd { get { return hover; } }
    public override Color SeparatorDark { get { return border; } }
    public override Color SeparatorLight { get { return background; } }
}

public sealed class WallpaperSurface : IDisposable {
    IntPtr window, bitmap, previous;
    [DllImport("user32",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern IntPtr CreateWindowEx(int ex,string cls,string title,int style,int x,int y,int width,int height,IntPtr parent,IntPtr menu,IntPtr instance,IntPtr param);
    [DllImport("user32")] static extern IntPtr SendMessageW(IntPtr h,int msg,IntPtr w,IntPtr l);
    [DllImport("user32",SetLastError=true)] static extern bool SetLayeredWindowAttributes(IntPtr h,uint key,byte alpha,int flags);
    [DllImport("user32",SetLastError=true)] static extern bool GetLayeredWindowAttributes(IntPtr h,out uint key,out byte alpha,out uint flags);
    [DllImport("user32",SetLastError=true)] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,int flags);
    [DllImport("user32")] static extern bool DestroyWindow(IntPtr h);
    [DllImport("gdi32")] static extern bool DeleteObject(IntPtr obj);
    [StructLayout(LayoutKind.Sequential)] struct Bounds {public int left,top,right,bottom;}
    [DllImport("user32",CharSet=CharSet.Unicode)] static extern IntPtr FindWindow(string cls,string title);
    [DllImport("user32")] static extern bool GetWindowRect(IntPtr h,out Bounds b);
    [DllImport("user32")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("gdi32")] static extern IntPtr CreateRectRgn(int l,int t,int r,int b);
    [DllImport("user32",SetLastError=true)] static extern int SetWindowRgn(IntPtr h,IntPtr region,bool redraw);
    [DllImport("user32")] static extern IntPtr GetWindow(IntPtr h,uint cmd);
    [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint process);
    [DllImport("dwmapi")] static extern int DwmGetWindowAttribute(IntPtr h,int attribute,out int value,int size);
    [DllImport("gdi32")] static extern int CombineRgn(IntPtr dest,IntPtr first,IntPtr second,int mode);

    IntPtr taskbar;
    public IntPtr TrayOverflow { get; private set; }
    Rectangle? lastTaskbarClip, lastTrayClip;

    static Rectangle VisibleBounds(IntPtr handle) {
        Bounds bounds;
        if(handle==IntPtr.Zero || !IsWindowVisible(handle) || !GetWindowRect(handle,out bounds))
            return Rectangle.Empty;
        return Rectangle.FromLTRB(bounds.left,bounds.top,bounds.right,bounds.bottom);
    }

    static IntPtr FindTrayOverflow(IntPtr bar) {
        if(bar==IntPtr.Zero)return IntPtr.Zero;
        uint explorer;
        if(GetWindowThreadProcessId(bar,out explorer)==0)return IntPtr.Zero;
        foreach(string cls in new[]{"TopLevelWindowForOverflowXamlIsland","NotifyIconOverflowWindow"}){
            IntPtr popup=FindWindow(cls,null);
            if(popup==IntPtr.Zero || !IsWindowVisible(popup))continue;
            uint owner;
            int cloaked;
            if(GetWindowThreadProcessId(popup,out owner)!=0 && owner==explorer &&
                (DwmGetWindowAttribute(popup,14,out cloaked,4)!=0 || cloaked==0))return popup;
        }
        return IntPtr.Zero;
    }

    public void KeepAboveTaskbar() {
        // The taskbar or opened tray can move above the cover. Find the highest
        // of those two windows without raising the cover over unrelated windows.
        IntPtr highest=IntPtr.Zero;
        for(IntPtr h=GetWindow(window,3); h!=IntPtr.Zero; h=GetWindow(h,3)){
            if(h==taskbar || h==TrayOverflow)highest=h;
        }
        if(highest==IntPtr.Zero)return;
        IntPtr above=GetWindow(highest,3);
        SetWindowPos(window,above==IntPtr.Zero?new IntPtr(-1):above,0,0,0,0,0x13);
    }

    static IntPtr CreateCoverRegion(Rectangle bar,Rectangle tray) {
        IntPtr region=CreateRectRgn(bar.Left,bar.Top,bar.Right,bar.Bottom);
        if(region==IntPtr.Zero)throw new Win32Exception();
        if(tray.IsEmpty)return region;
        IntPtr popup=CreateRectRgn(tray.Left,tray.Top,tray.Right,tray.Bottom);
        try {
            if(popup==IntPtr.Zero || CombineRgn(region,region,popup,2)==0)
                throw new Win32Exception();
            return region;
        } catch {
            DeleteObject(region);
            throw;
        } finally {
            if(popup!=IntPtr.Zero)DeleteObject(popup);
        }
    }

    public void ClipToTaskbar() {
        taskbar=FindWindow("Shell_TrayWnd",null);
        TrayOverflow=FindTrayOverflow(taskbar);
        Rectangle bar=VisibleBounds(taskbar), tray=VisibleBounds(TrayOverflow);
        // The cover bitmap and both screen rectangles share the primary screen origin.
        if(lastTaskbarClip==bar && lastTrayClip==tray)return;
        IntPtr region=CreateCoverRegion(bar,tray);
        if(SetWindowRgn(window,region,true)==0){DeleteObject(region);throw new Win32Exception();}
        // Windows owns the region after SetWindowRgn succeeds.
        lastTaskbarClip=bar;
        lastTrayClip=tray;
    }

    public IntPtr Handle { get {return window;} }
    public byte Alpha() {
        uint key, flags; byte value;
        if(!GetLayeredWindowAttributes(window,out key,out value,out flags)) throw new Win32Exception();
        return value;
    }
    public void SetAlpha(byte a) {
        if(!SetLayeredWindowAttributes(window,0,a,2)) throw new Win32Exception();
    }
    static IntPtr Render(int width,int height,string path,string style,bool tiled,Color background,RectangleF matched) {
            using(var src=Image.FromFile(path)) return Render(width,height,src,style,tiled,background,matched);
    }
    public static IntPtr Render(int width,int height,Image src,string style,bool tiled,Color background,RectangleF matched) {
            using(var frame=new Bitmap(width,height,System.Drawing.Imaging.PixelFormat.Format24bppRgb))
            using(var g=Graphics.FromImage(frame)) {
                g.Clear(background);
                if(tiled) {
                    using(var texture=new TextureBrush(src,WrapMode.Tile)) g.FillRectangle(texture,0,0,width,height);
                } else {
                    float sx=(float)width/src.Width, sy=(float)height/src.Height;
                    float k=style=="0"?1:style=="6"?Math.Min(sx,sy):Math.Max(sx,sy);
                    float w=style=="2"?width:src.Width*k, h=style=="2"?height:src.Height*k;
                    g.InterpolationMode=InterpolationMode.HighQualityBicubic;
                    RectangleF dest=matched.IsEmpty?new RectangleF((width-w)/2,(height-h)/2,w,h):matched;
                    g.DrawImage(src,dest,new RectangleF(0,0,src.Width,src.Height),GraphicsUnit.Pixel);
                }
                return frame.GetHbitmap();
            }
    }
    public void Present(IntPtr next) {
        var old=SendMessageW(window,0x172,IntPtr.Zero,next);
        if(old!=IntPtr.Zero && old!=bitmap) DeleteObject(old);
        DeleteObject(bitmap);
        bitmap=next;
    }
    public WallpaperSurface(IntPtr parent,IntPtr after,int width,int height,string path,string style,bool tiled,Color background,RectangleF matched) : this(parent,after,width,height,path,style,tiled,background,matched,false) {}
    public WallpaperSurface(IntPtr parent,IntPtr after,int width,int height,string path,string style,bool tiled,Color background,RectangleF matched,bool taskbarCover) {
        try {
            bitmap=Render(width,height,path,style,tiled,background,matched);
            window=CreateWindowEx(taskbarCover?0x080800A0:0x08080020,"STATIC",null,taskbarCover?unchecked((int)0x8000010E):0x4000010E,0,0,width,height,parent,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero);
            if(window==IntPtr.Zero) throw new Win32Exception();
            previous=SendMessageW(window,0x172,IntPtr.Zero,bitmap);
            if(SendMessageW(window,0x173,IntPtr.Zero,IntPtr.Zero)==IntPtr.Zero) throw new InvalidOperationException(Environment.GetEnvironmentVariable("BLUR_LANGUAGE")=="ru"?"Не удалось подключить изображение к слою рабочего стола.":"Could not attach the image to the desktop layer.");
            SetAlpha(0);
            if(taskbarCover)ClipToTaskbar();
            if(!SetWindowPos(window,after,0,0,width,height,0x50)) throw new Win32Exception();
        } catch {Dispose();throw;}
    }
    public void Dispose() {
        if(window!=IntPtr.Zero) {
            var detached=SendMessageW(window,0x172,IntPtr.Zero,previous);
            DestroyWindow(window); window=IntPtr.Zero;
            if(detached!=IntPtr.Zero && detached!=bitmap) DeleteObject(detached);
        }
        if(bitmap!=IntPtr.Zero){DeleteObject(bitmap);bitmap=IntPtr.Zero;}
    }
}
'@
$style=Get-ItemProperty 'HKCU:\Control Panel\Desktop'
$rgb=(Get-ItemProperty 'HKCU:\Control Panel\Colors').Background.Split(' ')
$background=[Drawing.Color]::FromArgb([int]$rgb[0],[int]$rgb[1],[int]$rgb[2])
# Render both endpoints with exactly the same destination rectangle and interpolation.
$nextLayers=$null
function Remove-WallpaperLayers($layers) {
    if ($layers) {foreach ($layer in $layers.Values) {$layer.Dispose()}}
}
$taskbarCover=$null
$iconCover=$null
$baseLayer=$null
$surface=$null
try {
    $matched=[Drawing.RectangleF]::Empty
    if ($style.WallpaperStyle -eq "10" -and $style.TileWallpaper -ne "1") {
        $worker=Find-Child $prog $zero "WorkerW"
        $matched=[CropMatch]::Measure($worker,$env:BLUR_INPUT,$rect.right,$rect.bottom)
        Write-Diagnostic "Wallpaper registration: $([CropMatch]::Detail)"
    }
    Write-Diagnostic "Startup source: original wallpaper file; delayed base reveal"
    $baseLayer=[WallpaperSurface]::new($hostWindow,$after,$rect.right,$rect.bottom,$env:BLUR_INPUT,$style.WallpaperStyle,($style.TileWallpaper -eq '1'),$background,$matched)
    $surface=[WallpaperSurface]::new($hostWindow,$after,$rect.right,$rect.bottom,$env:BLUR_OUTPUT,$style.WallpaperStyle,($style.TileWallpaper -eq '1'),$background,$matched)
    $baseReady=$false
    Write-Diagnostic "Aligned layers base=$($baseLayer.Handle) blur=$($surface.Handle) style=$($style.WallpaperStyle) bounds=0,0,$($rect.right),$($rect.bottom)"
    Write-Diagnostic "READY native bitmap hwnd=$($surface.Handle) size=$($rect.right)x$($rect.bottom) source=$env:BLUR_INPUT"
    Write-Host 'READY | native bitmap animation | Ctrl+C to exit'
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $last=$watch.Elapsed.TotalSeconds
    $progress=0.0
    $alpha=0
    $previousTarget=-1
    $nextTipCheck=0.0
    $nextWindowCheck=0.0
    $visibleApp=$null
    $windowView=$view
    if ($windowView -eq $zero -and $owner -ne $zero) { $windowView=Find-Child $owner $zero "SHELLDLL_DefView" }
    # The top click-through wallpaper copy fades the real icons visually. Explorer retains
    # ownership of their visibility, positions and hit testing, including after a crash.
    if ($windowView -eq $zero) {throw $uiText.NoDesktopIcons}
    $iconParent=[DesktopHost]::GetParent($windowView)
    $iconCover=[WallpaperSurface]::new($iconParent,$zero,$rect.right,$rect.bottom,$env:BLUR_INPUT,$style.WallpaperStyle,($style.TileWallpaper -eq '1'),$background,$matched)
    $taskbarCover=[WallpaperSurface]::new($zero,[IntPtr](-1),$rect.right,$rect.bottom,$env:BLUR_INPUT,$style.WallpaperStyle,($style.TileWallpaper -eq '1'),$background,$matched,$true)
    $iconProgress=1.0
    $coverAlpha=0
    Write-Diagnostic "Icon fade ready cover=$($iconCover.Handle) parent=$iconParent view=$windowView"
    $control=@{Enabled=$true;Exit=$false}
    $menu=[Windows.Forms.ContextMenuStrip]::new()
    $quit=$menu.Items.Add($uiText.Close)
    $menu.ShowImageMargin=$false
    $menu.ShowCheckMargin=$false
    $menu.add_Opening({
        if ([Windows.Forms.SystemInformation]::HighContrast) {
            $menu.RenderMode='System'
            $menu.BackColor=[Drawing.SystemColors]::Menu
            $text=[Drawing.SystemColors]::MenuText
        } else {
            $themeKey='HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
            $light=[Microsoft.Win32.Registry]::GetValue($themeKey,'SystemUsesLightTheme',1) -ne 0
            $colors=[TrayMenuColors]::new($light)
            $menu.Renderer=[Windows.Forms.ToolStripProfessionalRenderer]::new($colors)
            $menu.BackColor=$colors.ToolStripDropDownBackground
            $text=if ($light) {[Drawing.Color]::FromArgb(28,28,28)} else {[Drawing.Color]::WhiteSmoke}
        }
        foreach ($item in $menu.Items) {$item.ForeColor=$text}
    })
    $tray=[Windows.Forms.NotifyIcon]::new()
    $assetDir=[IO.Path]::GetDirectoryName($env:BLUR_RENDERER)
    $iconSize=[Windows.Forms.SystemInformation]::SmallIconSize
    $onIcon=[Drawing.Icon]::new((Join-Path $assetDir "tray-on.ico"),$iconSize)
    $offIcon=[Drawing.Icon]::new((Join-Path $assetDir "tray-off.ico"),$iconSize)
    $windowSmallIcon=[Drawing.Icon]::new((Join-Path $assetDir "desktop-blur.ico"),$iconSize)
    $windowLargeIcon=[Drawing.Icon]::new((Join-Path $assetDir "desktop-blur.ico"),[Windows.Forms.SystemInformation]::IconSize)
    $tray.ContextMenuStrip=$menu
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,WindowsFormsIntegration
    $xamlPath=Join-Path ([IO.Path]::GetDirectoryName($env:BLUR_RENDERER)) "settings.xaml"
    $panelWindow=[Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText($xamlPath))
    $panelWindow.Icon=[Windows.Media.Imaging.BitmapFrame]::Create([Uri]::new((Join-Path $assetDir "desktop-blur.ico")), [Windows.Media.Imaging.BitmapCreateOptions]::None, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
    [Windows.Forms.Integration.ElementHost]::EnableModelessKeyboardInterop($panelWindow)
    $effectButton=$panelWindow.FindName("Effect")
    $statusLabel=$panelWindow.FindName("Status")
    $panelWindow.FindName("AppVersion").Text=$env:BLUR_VERSION
    $slider=$panelWindow.FindName("Strength")
    $delayField=$panelWindow.FindName("IdleDelay")
    $delayFrame=$panelWindow.FindName("DelayFrame")
    $settingsKey='HKEY_CURRENT_USER\Software\Desktop Blur'
    $delay=@{Seconds=[int]$env:BLUR_DELAY;Dirty=$false}
    function Save-IdleDelay {
        if ($delay.Dirty) {
            [Microsoft.Win32.Registry]::SetValue($settingsKey,'IdleSeconds',[int]$delay.Seconds,[Microsoft.Win32.RegistryValueKind]::DWord)
            $delay.Dirty=$false
        }
    }
    $stored=[Microsoft.Win32.Registry]::GetValue($settingsKey,'IdleSeconds',$null)
    $savedSeconds=0
    if ([int]::TryParse([string]$stored,[ref]$savedSeconds) -and $savedSeconds -ge 1 -and $savedSeconds -le 86400) {
        $delay.Seconds=$savedSeconds
    } else {
        $legacy=Join-Path ([IO.Path]::GetDirectoryName($env:BLUR_CONFIG)) 'idle-seconds.txt'
        if ([IO.File]::Exists($legacy) -and [int]::TryParse([IO.File]::ReadAllText($legacy).Trim(),[ref]$savedSeconds) -and $savedSeconds -ge 1 -and $savedSeconds -le 86400) {
            $delay.Seconds=$savedSeconds
            $delay.Dirty=$true
            Save-IdleDelay
            if ([Microsoft.Win32.Registry]::GetValue($settingsKey,'IdleSeconds',$null) -eq $savedSeconds) {
                try { [IO.File]::Delete($legacy) } catch { Write-Diagnostic "Legacy delay file retained: $_" }
            }
        }
    }
    $delayField.Text=[string]$delay.Seconds
    $delayField.add_TextChanged({
        $n=0
        if ([int]::TryParse($delayField.Text,[ref]$n) -and $n -ge 1 -and $n -le 86400) {
            $delayFrame.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty,"InputEdge")
            if ($n -ne $delay.Seconds) {
                $delay.Seconds=$n
                $delay.Dirty=$true

            }
        } else { $delayFrame.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty,"InputError") }
    })
    $delayField.add_LostKeyboardFocus({$delayField.Text=[string]$delay.Seconds;Save-IdleDelay})
    $delayField.add_KeyDown({
        param($sender,$keyEvent)
        if ($keyEvent.Key -eq 'Return') {
            $delayField.Text=[string]$delay.Seconds
            Save-IdleDelay
            $delayField.SelectAll()
            $keyEvent.Handled=$true
        }
    })
    $readout=$panelWindow.FindName("Readout")
    $themeState=@{Light=$null;Handle=[IntPtr]::Zero;NextCheck=0.0}
    function Update-SettingsTheme {
        $key='HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
        $light=[Microsoft.Win32.Registry]::GetValue($key,'AppsUseLightTheme',1) -ne 0
        if ($themeState.Light -ne $light) {
            $themeState.Light=$light
            $colors=@{
            WindowBackground=@('#202020' , '#F3F3F3')
            MainText=@('#F4F4F4','#19201D')
            CardFill=@('#282828' , '#FBFBFB')
            CardEdge=@('#0FFFFFFF' , '#15000000')
            TrackOff=@('#16FFFFFF','#10000000')
            TrackEdge=@('#87FFFFFF','#75000000')
            KnobOff=@('#E6FFFFFF','#535C58')
            KnobOn=@('#172126','#FFFFFF')
            SliderFill=@('#454545','#F5F7F6')
            SliderEdge=@('#747474','#999F9C')
            RailOff=@('#858585','#747D78')
            ButtonFill=@('#303030' , '#FFFFFF')
            ButtonEdge=@('#33FFFFFF','#30000000')
            ButtonHover=@('#383838' , '#F4F4F4')
            ButtonPressed=@('#292929' , '#EDEDED')
            IconStroke=@('#E1E1E1' , '#353535')
            SubText=@('#B8B8B8','#505B55')
            InputFill=@('#202020' , '#FFFFFF')
            InputEdge=@('#666666' , '#707070')
            InputError=@('#FA8072','#A52A21')
            AcrylicTintBrush=@('#F21D1D1D' , '#EAF3F3F3')
            }
            $converter=[Windows.Media.BrushConverter]::new()
            $index=[int]$light
            foreach ($name in $colors.Keys) {
                $panelWindow.Resources[$name]=$converter.ConvertFromString($colors[$name][$index])
            }
            $palette=Get-ItemPropertyValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent' -Name AccentPalette -ErrorAction SilentlyContinue
            $offset=if ($light) {12} else {4}
            $accent=if ($palette -and $palette.Length -ge ($offset+3)) {
                [Windows.Media.Color]::FromRgb($palette[$offset],$palette[$offset+1],$palette[$offset+2])
            } elseif ($light) { [Windows.Media.Color]::FromRgb(0,103,192) } else { [Windows.Media.Color]::FromRgb(76,194,255) }
            $panelWindow.Resources['Accent']=[Windows.Media.SolidColorBrush]::new($accent)
        }
        if ($themeState.Handle -ne [IntPtr]::Zero) {
            [DesktopHost]::SetCaptionTheme($themeState.Handle,$light)
        }
    }
    $panelWindow.add_SourceInitialized({
        $hwnd=[Windows.Interop.WindowInteropHelper]::new($panelWindow).Handle
        $themeState.Handle=$hwnd
        [DesktopHost]::SetWindowIcons($hwnd,$windowSmallIcon.Handle,$windowLargeIcon.Handle)
        Update-SettingsTheme
        if ([DesktopHost]::Acrylic($hwnd)) {
            [Windows.Interop.HwndSource]::FromHwnd($hwnd).CompositionTarget.BackgroundColor=[Windows.Media.Colors]::Transparent
            $panelWindow.Background=[Windows.Media.Brushes]::Transparent
            $panelWindow.FindName('AcrylicTint').SetResourceReference([Windows.Controls.Border]::BackgroundProperty,'AcrylicTintBrush')
        }
    })

    $slider.Value=[int]$env:BLUR_PERCENT
    $readout.Text="$([int]$slider.Value)%"
    $live=@{Saved=$slider.Value;Sent="full $($slider.Value)";Touched=$false;Changed=0.0}
    $demoFrame=$panelWindow.FindName('DemoFrame')
    $demoSharp=$panelWindow.FindName('DemoSharp')
    $demoBlurred=$panelWindow.FindName('DemoBlurred')
    $demoBlur=$panelWindow.FindName('DemoBlur')
    $demoAnimation=$demoFrame.Resources['DemoAnimation']
    $demo=@{Wallpaper=$null;Playing=$false;Paused=$false}
    function Update-DemoWallpaper {
        if (!$panelWindow.IsVisible -or $panelWindow.WindowState -eq 'Minimized' -or $demo.Wallpaper -eq $env:BLUR_CLEAN) {return}

        try {
            $stream=[IO.File]::OpenRead($env:BLUR_CLEAN)
            try {
                $image=[Windows.Media.Imaging.BitmapImage]::new()
                $image.BeginInit()
                $image.CacheOption=[Windows.Media.Imaging.BitmapCacheOption]::OnLoad
                $image.DecodePixelWidth=720
                $image.StreamSource=$stream
                $image.EndInit()
                $image.Freeze()
            } finally {$stream.Dispose()}
            $demoSharp.Source=$image
            $demoBlurred.Source=$image
            $demo.Wallpaper=$env:BLUR_CLEAN
        } catch {
            Write-Diagnostic "Could not load the animation demo wallpaper: $_"
        }
    }

    $demoBlur.Radius=1+$slider.Value*0.24
    function Sync-DemoAnimation {
        if ($panelWindow.IsVisible -and $panelWindow.WindowState -ne 'Minimized') {
            if (!$demo.Playing) {
                Update-DemoWallpaper
                $demoAnimation.Begin($panelWindow,$true)
                $demo.Playing=$true
            }
        } elseif ($demo.Playing) {
            $demoAnimation.Remove($panelWindow)
            $demo.Playing=$false
            $demo.Paused=$false
        }
    }
    $panelWindow.add_IsVisibleChanged({Sync-DemoAnimation})
    $panelWindow.add_StateChanged({Sync-DemoAnimation})
    $slider.add_ValueChanged({
        $demoBlur.Radius=1+$slider.Value*0.24
        $readout.Text="$($slider.Value)%"
        $live.Touched=$true
        $live.Changed=$watch.Elapsed.TotalSeconds
        if ($demo.Playing -and !$demo.Paused) {
            $demoAnimation.Pause($panelWindow)
            $demoAnimation.SeekAlignedToLastTick($panelWindow,[TimeSpan]::Zero,[Windows.Media.Animation.TimeSeekOrigin]::BeginTime)
            $demo.Paused=$true
        }
    })
    $preview=$null
    function Save-Strength {
        if ($slider.Value -ne $live.Saved) {
            if ($env:BLUR_PORTABLE -eq '1') {
                [Microsoft.Win32.Registry]::SetValue($settingsKey,'BlurIntensity',[int]$slider.Value,[Microsoft.Win32.RegistryValueKind]::DWord)
            } else {
                [IO.File]::WriteAllText($env:BLUR_CONFIG,[string]$slider.Value)
            }
            $live.Saved=$slider.Value
        }
    }
    function Sync-EffectControls {
        if ($control.Enabled) {
            $tray.Icon=$onIcon
            $statusLabel.Text=$uiText.On

            $tray.Text=$uiText.TrayOn
        } else {
            $tray.Icon=$offIcon
            $statusLabel.Text=$uiText.Off

            $tray.Text=$uiText.TrayOff
        }
        $effectButton.IsChecked=$control.Enabled
    }
    $autoStart=$panelWindow.FindName("AutoStart")
    $autoStartStatus=$panelWindow.FindName("AutoStartStatus")
    $autoStartKey='HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run'
    $autoStartName='Desktop Blur'
    $autoStartCommand='"{0}" {1}' -f $env:BLUR_EXE,[int]$env:BLUR_DELAY
    function Set-AutoStart([bool]$enabled) {
        if ($enabled) {
            [Microsoft.Win32.Registry]::SetValue($autoStartKey,$autoStartName,$autoStartCommand,[Microsoft.Win32.RegistryValueKind]::String)
        } else {
            $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Run',$true)
            if ($key) {try {$key.DeleteValue($autoStartName,$false)} finally {$key.Dispose()}}
        }
    }
    function Sync-AutoStart {
        $autoStart.IsChecked=$autoStartState.Enabled
        $autoStartStatus.Text=if ($autoStartState.Enabled) {$uiText.On} else {$uiText.Off}
    }
    $autoStartState=@{Enabled=$false}
    try {
        $registered=[Microsoft.Win32.Registry]::GetValue($autoStartKey,$autoStartName,$null)
        $autoStartState.Enabled=![string]::IsNullOrEmpty($registered)
        if ($autoStartState.Enabled -and $registered -ne $autoStartCommand) {Set-AutoStart $true}
    } catch {
        Write-Diagnostic "Cannot read or refresh startup registration: $_"
    }
    $autoStart.add_Click({
        try {
            Set-AutoStart ([bool]$autoStart.IsChecked)
            $autoStartState.Enabled=[bool]$autoStart.IsChecked
        } catch {
            Write-Diagnostic "Cannot update startup registration: $_"
            [void][Windows.MessageBox]::Show($panelWindow,("$($uiText.AutoStartError)`n`n" + $_.Exception.Message),'Desktop Blur')
        }
        Sync-AutoStart
    })

    $panelWindow.Title="Desktop Blur — $($uiText.Title)"
    $panelWindow.FindName('SettingsHeading').Text=$uiText.Title
    $panelWindow.FindName('EffectLabel').Text=$uiText.Effect
    $panelWindow.FindName('StrengthLabel').Text=$uiText.Strength
    $panelWindow.FindName('DelayLabel').Text=$uiText.Delay
    $panelWindow.FindName('DelayUnit').Text=$uiText.Seconds
    $panelWindow.FindName('AutoStartLabel').Text=$uiText.AutoStart
    $panelWindow.FindName('SettingRow1').ToolTip.Content.Text=$uiText.EffectTip
    $panelWindow.FindName('SettingRow2').ToolTip.Content.Text=$uiText.StrengthTip
    $panelWindow.FindName('SettingRow3').ToolTip.Content.Text=$uiText.DelayTip
    $panelWindow.FindName('SettingRow4').ToolTip.Content.Text=$uiText.AutoStartTip
    $delayField.ToolTip=$uiText.DelayRange
    [Windows.Automation.AutomationProperties]::SetName($effectButton,$uiText.Effect)
    [Windows.Automation.AutomationProperties]::SetName($slider,$uiText.StrengthName)
    [Windows.Automation.AutomationProperties]::SetName($delayField,$uiText.DelayName)
    [Windows.Automation.AutomationProperties]::SetName($autoStart,$uiText.AutoStart)
    Sync-EffectControls
    Sync-AutoStart
    $effectButton.add_Click({
        $control.Enabled=!$control.Enabled
        Sync-EffectControls
        Write-Diagnostic "Effect enabled=$($control.Enabled)"
    })
    $quit.add_Click({$control.Exit=$true})
    $panelWindow.add_Closing({
        param($sender,$eventArgs)
        if (!$control.Exit) {
            $eventArgs.Cancel=$true
            $sender.Hide()
        }
    })
    $tray.add_MouseClick({
        param($sender,$eventArgs)
        if ($eventArgs.Button -eq [Windows.Forms.MouseButtons]::Left) {
            if (!$panelWindow.IsVisible) {Update-SettingsTheme; $panelWindow.Show()}
            if ($panelWindow.WindowState -eq "Minimized") {$panelWindow.WindowState="Normal"}
            [void]$panelWindow.Activate()
        }
    })

    $cursorFade=[CursorFade]::new((Join-Path ([IO.Path]::GetDirectoryName($env:BLUR_STOP)) "cursor-hidden"))
    $taskbarWindow=Find-Child $zero $zero "Shell_TrayWnd"
    $desktopRoot=[DesktopHost]::GetParent($windowView)
    $tray.Visible=$true
    $paused=$false
    while ([DesktopHost]::IsWindow($hostWindow) -and ![IO.File]::Exists($env:BLUR_STOP)) {
        [Windows.Forms.Application]::DoEvents()
        if ($panelWindow.IsVisible -and $watch.Elapsed.TotalSeconds -ge $themeState.NextCheck) {
            Update-SettingsTheme
            $themeState.NextCheck=$watch.Elapsed.TotalSeconds+1.0
        }
        if ($delay.Dirty -and ($control.Exit -or !$delayField.IsKeyboardFocusWithin -or !$panelWindow.IsVisible)) {Save-IdleDelay}
        if ($live.Touched) {
            $secondsSinceAdjustment=$watch.Elapsed.TotalSeconds-$live.Changed
            $settled=$secondsSinceAdjustment -ge 0.22
            if ($demo.Paused -and !$slider.IsMouseCaptureWithin -and $secondsSinceAdjustment -ge 0.75) {
                $demoAnimation.Resume($panelWindow)
                $demo.Paused=$false
            }
            $quality=if ($settled -or $style.TileWallpaper -eq "1" -or $style.WallpaperStyle -eq "0") {"full"} else {"preview"}
            $command="$quality $($slider.Value)"
            if ($command -ne $live.Sent) {
                if (!$preview) {$preview=[LivePreview]::new($env:BLUR_EXE,$rect.right,$rect.bottom,$style.WallpaperStyle,($style.TileWallpaper -eq "1"),$background,$matched)}
                $preview.Request($slider.Value,($quality -eq "full"))
                $live.Sent=$command
            }
            if (($settled -and !$slider.IsMouseCaptureWithin) -or $control.Exit) { Save-Strength }
        }
        if ($preview) {
            $frame=$preview.Take()
            if ($frame -ne [IntPtr]::Zero) {$surface.Present($frame)}
        }
        if ($control.Exit) {break}
        if (!$nextLayers -and [IO.File]::Exists($env:BLUR_UPDATE)) {
            $updateInfo=[IO.File]::ReadAllText($env:BLUR_UPDATE).Split(' ')
            $nextDir=Join-Path ([IO.Path]::GetDirectoryName($env:BLUR_UPDATE)) "wallpaper-$($updateInfo[0])"
            $nextClean=Join-Path $nextDir "clean.bmp"
            $nextBlur=Join-Path $nextDir "blurred.bmp"
            $nextStyle=Get-ItemProperty 'HKCU:\Control Panel\Desktop'
            $layout=$nextStyle.WallpaperStyle
            $tiled=$nextStyle.TileWallpaper -eq '1'
            $nextMatched=[Drawing.RectangleF]::Empty
            $nextLayers=@{}
            try {
                if ($layout -eq '10' -and !$tiled) {
                    $worker=Find-Child $prog $zero "WorkerW"
                    $nextMatched=[CropMatch]::Measure($worker,$nextClean,$rect.right,$rect.bottom)
                }
                $nextLayers.Base=[WallpaperSurface]::new($hostWindow,$after,$rect.right,$rect.bottom,$nextClean,$layout,$tiled,$background,$nextMatched)
                $nextLayers.Blur=[WallpaperSurface]::new($hostWindow,$after,$rect.right,$rect.bottom,$nextBlur,$layout,$tiled,$background,$nextMatched)
                $nextLayers.Icons=[WallpaperSurface]::new($iconParent,$zero,$rect.right,$rect.bottom,$nextClean,$layout,$tiled,$background,$nextMatched)
                $nextLayers.Taskbar=[WallpaperSurface]::new($zero,[IntPtr](-1),$rect.right,$rect.bottom,$nextClean,$layout,$tiled,$background,$nextMatched,$true)
                $fadeStarted=$watch.Elapsed.TotalSeconds
            } catch {
                Remove-WallpaperLayers $nextLayers
                $nextLayers=$null
                [IO.File]::Delete($env:BLUR_UPDATE)
                Write-Diagnostic "Wallpaper transition preparation failed: $_"
                if (!$env:BLUR_LOG) {
                    [void][Windows.MessageBox]::Show(("$($uiText.RefreshError)`n`n" + $_.Exception.Message),'Desktop Blur')
                }
            }
        }
        if ($nextLayers) {
            $weight=if ($control.Enabled) {[Math]::Min(1.0,($watch.Elapsed.TotalSeconds-$fadeStarted)/0.65)} else {1.0}
            $t=$weight*$weight*(3-2*$weight)
            if ($control.Enabled) {
                # Account for the attenuation of the lower layer by the upper one.
                $blurAlpha=$t*$alpha/255.0
                $sharpAlpha=if ($blurAlpha -ge 1.0) {1.0} else {($t-$blurAlpha)/(1.0-$blurAlpha)}
                $nextLayers.Base.SetAlpha([byte][Math]::Round(255*$sharpAlpha))
                $nextLayers.Blur.SetAlpha([byte][Math]::Round(255*$blurAlpha))
                $cover=$coverAlpha/255.0
                $incoming=$t*$cover
                $outgoing=if ($incoming -ge 1.0) {0.0} else {($cover-$incoming)/(1.0-$incoming)}
                $iconCover.SetAlpha([byte][Math]::Round(255*$outgoing))
                $taskbarCover.SetAlpha([byte][Math]::Round(255*$outgoing))
                $nextLayers.Icons.SetAlpha([byte][Math]::Round(255*$incoming))
                $nextLayers.Taskbar.SetAlpha([byte][Math]::Round(255*$incoming))
                if ($incoming -gt 0) {$nextLayers.Taskbar.KeepAboveTaskbar()}
            }
            if ($weight -lt 1.0) {
                [DesktopHost]::WaitForInput(12)
                continue
            }
            if ($preview) {$preview.Dispose();$preview=$null}
            $oldLayers=@{Base=$baseLayer;Blur=$surface;Icons=$iconCover;Taskbar=$taskbarCover}
            $baseLayer=$nextLayers.Base
            $surface=$nextLayers.Blur
            $iconCover=$nextLayers.Icons
            $taskbarCover=$nextLayers.Taskbar
            $nextLayers=$null
            $style=$nextStyle
            $matched=$nextMatched
            $env:BLUR_CLEAN=$nextClean
            Update-DemoWallpaper
            $env:BLUR_SMALL=Join-Path $nextDir "small.bmp"
            $live.Sent="full $($updateInfo[1])"
            if (!$control.Enabled) {
                $baseLayer.SetAlpha(0)
                $surface.SetAlpha(0)
                $iconCover.SetAlpha(0)
                $taskbarCover.SetAlpha(0)
                $progress=0.0
                $alpha=0
                $iconProgress=1.0
                $coverAlpha=0
                $cursorFade.Restore()
            }
            $baseReady=$control.Enabled
            Remove-WallpaperLayers $oldLayers
            [IO.File]::Delete($env:BLUR_UPDATE)
            Write-Diagnostic "Wallpaper transition complete"
        }
        if ($paused -and !$control.Enabled) {
            [DesktopHost]::WaitForInput(60)
            continue
        }
        if ($paused) {$last=$watch.Elapsed.TotalSeconds;$paused=$false}
        $now=$watch.Elapsed.TotalSeconds
        $elapsed=[Math]::Min(0.05,$now-$last)
        $last=$now
        if ($control.Enabled -and $now -ge $nextWindowCheck) {
            $taskbarCover.ClipToTaskbar()
            if ($coverAlpha -gt 0) {$taskbarCover.KeepAboveTaskbar()}
            $visibleApp=[DesktopHost]::VisibleApp($windowView)
            $nextWindowCheck=$now+0.20
        }
        $idleMs=[DesktopHost]::Idle()
        $target=if ($control.Enabled -and ($visibleApp -or $idleMs -lt ($delay.Seconds*1000))) {1} else {0}
        $iconTarget=if ($control.Enabled) {$target} else {1}
        if ($control.Enabled -and $target -eq 0 -and ($previousTarget -ne 0 -or $now -ge $nextTipCheck)) {
            [DesktopHost]::DismissDesktopTip($windowView)
            $nextTipCheck=$now+0.4
        }
        if ($target -ne $previousTarget) {
            Write-Diagnostic "Transition target=$target alpha=$alpha visibleApp=$visibleApp idleMs=$idleMs"
            $previousTarget=$target
        }
        $step=$elapsed/0.85
        $progress=if ($target) {[Math]::Min(1.0,$progress+$step)} else {[Math]::Max(0.0,$progress-$step)}
        $next=[int][Math]::Round(255*$progress*$progress*(3-2*$progress))
        $iconProgress=if ($iconTarget) {[Math]::Min(1.0,$iconProgress+$step)} else {[Math]::Max(0.0,$iconProgress-$step)}
        $nextCover=255-[int][Math]::Round(255*$iconProgress*$iconProgress*(3-2*$iconProgress))
        $cursorFade.UpdateFade(255-$nextCover,$desktopRoot,$taskbarWindow,$taskbarCover.TrayOverflow)
        if ($nextCover -ne $coverAlpha) {
            if ($coverAlpha -eq 0) {$taskbarCover.KeepAboveTaskbar()}
            $taskbarCover.SetAlpha([byte]$nextCover)
            $iconCover.SetAlpha([byte]$nextCover)
            $coverAlpha=$nextCover
        }
        if ($alpha -ne $next) {
            $surface.SetAlpha([byte]$next)
            $alpha=$next
            if ($alpha -eq 255 -and !$baseReady) {
                # Switch the sharp base only while completely covered.
                $baseLayer.SetAlpha(255)
                $baseReady=$true
            }
            if ($alpha -eq 0 -or $alpha -eq 255) {Write-Diagnostic "Presented attribute alpha=$($surface.Alpha())"}
        }
        if (!$control.Enabled -and $progress -eq 0 -and $iconProgress -eq 1) {
            $cursorFade.Restore()
            if ($baseReady) { $baseLayer.SetAlpha(0); $baseReady=$false }
            $previousTarget=-1
            $nextWindowCheck=0.0
            $paused=$true
        }
        if ($progress -eq $target -and $iconProgress -eq $iconTarget) {[DesktopHost]::WaitForInput(40)} else {[DesktopHost]::WaitForInput(12)}
    }
} finally {
    Remove-WallpaperLayers $nextLayers
    if ($cursorFade) {$cursorFade.Dispose()}
    if ($taskbarCover) {$taskbarCover.Dispose()}
    if ($preview) {$preview.Dispose()}
    if ($tray) {$tray.Visible=$false;$tray.Dispose()}
    if ($onIcon) {$onIcon.Dispose()}
    if ($offIcon) {$offIcon.Dispose()}
    if ($panelWindow) {$control.Exit=$true;$panelWindow.Close()}
    if ($windowSmallIcon) {$windowSmallIcon.Dispose()}
    if ($windowLargeIcon) {$windowLargeIcon.Dispose()}
    if ($menu) {$menu.Dispose()}
    if ($iconCover) {$iconCover.Dispose()}
    if ($surface) {$surface.Dispose()}
    if ($baseLayer) {$baseLayer.Dispose()}
}
