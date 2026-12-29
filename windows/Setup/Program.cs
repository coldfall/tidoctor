using System.IO;
using System.IO.Compression;
using System.Diagnostics;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;

namespace TiDoctorSetup;

internal static class Setup
{
    public static string ReleaseVersion => typeof(Setup).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>()
        .FirstOrDefault(item => item.Key == "TiDoctorReleaseVersion")?.Value ?? "unknown";
#if STANDARD_EDITION
    public const string Edition="Standard";
#else
    public const string Edition="Community";
#endif
    public static string Folder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Programs","TiDoctor-"+Edition);
    static string Marker => Path.Combine(Folder,".tidoctor-install");
    static string Link => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs),"钛医院 "+Edition+".lnk");
    static string RegistryPath => @"Software\Microsoft\Windows\CurrentVersion\Uninstall\TiDoctor-"+Edition;
    static Stream Payload() => typeof(Setup).Assembly.GetManifestResourceStream("TiDoctor.payload.zip") ?? throw new IOException("安装包缺少文件");
    static string SafePath(string name) {
        var path=Path.GetFullPath(Path.Combine(Folder,name));
        if(!path.StartsWith(Folder+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase)) throw new IOException("无效安装路径");
        for(var current=new DirectoryInfo(Path.GetDirectoryName(path)!); current!=null && current.FullName.Length>=Folder.Length; current=current.Parent) {
            if(current.Exists && (current.Attributes & FileAttributes.ReparsePoint)!=0)
                throw new IOException("安装目录包含链接，已停止操作");
        }
        return path;
    }
    public static void Install() {
        if(Directory.Exists(Folder) && !File.Exists(Marker) && Directory.EnumerateFileSystemEntries(Folder).Any())
            throw new IOException("安装目录已有其他文件，无法覆盖");
        Directory.CreateDirectory(Folder);
        File.WriteAllText(Marker,Edition);
        using(var zip=new ZipArchive(Payload(),ZipArchiveMode.Read)) {
            foreach(var entry in zip.Entries) {
                if(entry.FullName.EndsWith('/')) continue;
                var path=SafePath(entry.FullName);
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                entry.ExtractToFile(path,true);
            }
        }
        var self=Environment.ProcessPath ?? throw new IOException("无法定位安装程序");
        File.Copy(self,Path.Combine(Folder,"Uninstall.exe"),true);
        using(var key=Registry.CurrentUser.CreateSubKey(RegistryPath)) {
            key.SetValue("DisplayName","钛医院 "+Edition);
            key.SetValue("DisplayVersion",ReleaseVersion);
            key.SetValue("InstallLocation",Folder);
            key.SetValue("UninstallString", '"'+Path.Combine(Folder,"Uninstall.exe")+'"'+ " --uninstall");
        }
        // Start menu shortcut is optional; installation remains usable if the shell is unavailable.
        try {
            var shellType=Type.GetTypeFromProgID("WScript.Shell");
            if(shellType!=null) {
                dynamic shell=Activator.CreateInstance(shellType)!;
                dynamic shortcut=shell.CreateShortcut(Link);
                shortcut.TargetPath=Path.Combine(Folder,"TiDoctor.exe");
                shortcut.WorkingDirectory=Folder;
                shortcut.Save();
            }
        } catch {}
    }
    public static void BeginUninstall() {
        if(!File.Exists(Marker)) throw new IOException("找不到安装标记");
        var temp=Path.Combine(Path.GetTempPath(),"TiDoctor-remove-"+Guid.NewGuid().ToString("N")+".exe");
        File.Copy(Environment.ProcessPath!,temp);
        var p=new ProcessStartInfo(temp) {UseShellExecute=false};
        p.ArgumentList.Add("--remove");
        Process.Start(p);
    }
    public static void Remove() {
        if(!File.Exists(Marker) || File.ReadAllText(Marker)!=Edition) throw new IOException("安装标记无效");
        using var zip=new ZipArchive(Payload(),ZipArchiveMode.Read);
        var dirs=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach(var entry in zip.Entries) {
            if(entry.FullName.EndsWith('/')) continue;
            var path=SafePath(entry.FullName);
            if(File.Exists(path)) File.Delete(path);
            for(var dir=Path.GetDirectoryName(path); dir!=null && dir.Length>Folder.Length; dir=Path.GetDirectoryName(dir))
                dirs.Add(dir);
        }
        foreach(var dir in dirs.OrderByDescending(x=>x.Length))
            if(Directory.Exists(dir) && !Directory.EnumerateFileSystemEntries(dir).Any()) Directory.Delete(dir);
        if(File.Exists(Link)) File.Delete(Link);
        using(var parent=Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall",true))
            parent?.DeleteSubKey("TiDoctor-"+Edition,false);
        var uninstall=Path.Combine(Folder,"Uninstall.exe");
        if(File.Exists(uninstall)) File.Delete(uninstall);
        File.Delete(Marker);
        if(!Directory.EnumerateFileSystemEntries(Folder).Any()) Directory.Delete(Folder);
    }
    [STAThread] public static void Main(string[] args) {
        if(args.Contains("--remove")) {
            try { Remove(); MessageBox.Show("已卸载钛医院。","钛医院"); }
            catch(Exception e) {MessageBox.Show("卸载未完成。请关闭钛医院后重试。\n"+e.Message,"钛医院");}
            return;
        }
        var uninstall=args.Contains("--uninstall");
        var app=new Application();
        var panel=new StackPanel {Margin=new Thickness(24)};
        panel.Children.Add(new TextBlock {Text=uninstall?"卸载钛医院":"安装钛医院 · "+Edition,FontSize=22,Margin=new Thickness(0,0,0,12)});
        panel.Children.Add(new TextBlock {Text=uninstall?"将移除程序，保留电脑档案。":"安装位置\n"+Folder,TextWrapping=TextWrapping.Wrap});
        var button=new Button {Content=uninstall?"确认卸载":"安装",Margin=new Thickness(0,20,0,0),Padding=new Thickness(12,7,12,7)};
        panel.Children.Add(button);
        var window=new Window {Title="钛医院安装程序",Width=470,Height=235,Content=panel,WindowStartupLocation=WindowStartupLocation.CenterScreen};
        button.Click+=(_,_)=>{
            try {
                if(uninstall) BeginUninstall(); else Install();
                if(!uninstall) MessageBox.Show("安装完成。","钛医院");
                window.Close();
            } catch(Exception e) {MessageBox.Show(e.Message,"操作未完成");}
        };
        app.Run(window);
    }
}
