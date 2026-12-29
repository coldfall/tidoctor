using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Microsoft.Win32;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace TiDoctor;

internal static class UserProtection
{
    [StructLayout(LayoutKind.Sequential)]
    struct Blob { public int Size; public IntPtr Data; }
    [DllImport("crypt32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    static extern bool CryptProtectData(ref Blob input, string? description, IntPtr entropy, IntPtr reserved, IntPtr prompt, int flags, out Blob output);
    [DllImport("crypt32.dll", SetLastError=true)]
    static extern bool CryptUnprotectData(ref Blob input, IntPtr description, IntPtr entropy, IntPtr reserved, IntPtr prompt, int flags, out Blob output);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr memory);
    public static byte[] Transform(byte[] bytes, bool protect)
    {
        var input=new Blob {Size=bytes.Length,Data=Marshal.AllocHGlobal(bytes.Length)};
        Blob output=default;
        try {
            Marshal.Copy(bytes,0,input.Data,bytes.Length);
            bool ok=protect ? CryptProtectData(ref input,null,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero,1,out output)
                            : CryptUnprotectData(ref input,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero,1,out output);
            if(!ok) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            var result=new byte[output.Size];Marshal.Copy(output.Data,result,0,output.Size);return result;
        } finally {
            Marshal.FreeHGlobal(input.Data);
            if(output.Data!=IntPtr.Zero) LocalFree(output.Data);
        }
    }
}

internal static class Distribution
{
#if STANDARD_EDITION
    public const bool Standard = true;
#else
    public const bool Standard = false;
#endif
    public static string? Relay => Assembly.GetExecutingAssembly().GetCustomAttributes<AssemblyMetadataAttribute>()
        .FirstOrDefault(a => a.Key == "RelayUrl")?.Value;
    static string Store(string id) {
        if(id!="default" && !Guid.TryParse(id,out _)) throw new IOException("无效模型配置");
        var file=id=="default" ? "community.key" : "community-"+Guid.Parse(id).ToString("D")+".key";
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"TiDoctor",file);
    }
    public static string? Key(string id)
    {
        try { return Encoding.UTF8.GetString(UserProtection.Transform(File.ReadAllBytes(Store(id)), false)); }
        catch { return null; }
    }
    public static void Save(string key,string id)
    {
        var path=Store(id);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllBytes(path, UserProtection.Transform(Encoding.UTF8.GetBytes(key), true));
    }
    public static void Clear(string id) { var path=Store(id);if(File.Exists(path))File.Delete(path); }
}

internal static class Diagnostics
{
    public static readonly Dictionary<string,string> Tools = new() {
        ["system_status"]="查看系统版本和硬件信息", ["disk_summary"]="查看磁盘容量",
        ["directory_inspect"]="统计用户目录空间，path 为用户目录内绝对路径",
        ["app_inventory"]="查看已安装软件", ["startup_items"]="查看当前用户启动项",
        ["process_list"]="查看占用内存最多的进程", ["network_status"]="查看网络连接状态"
    };
    static async Task<string> PowerShell(string script, CancellationToken ct)
    {
        var start = new ProcessStartInfo("powershell.exe") { UseShellExecute=false, CreateNoWindow=true, RedirectStandardOutput=true, RedirectStandardError=true };
        start.ArgumentList.Add("-NoProfile"); start.ArgumentList.Add("-NonInteractive"); start.ArgumentList.Add("-Command");
        start.ArgumentList.Add("[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; " + script);
        using var p = Process.Start(start) ?? throw new IOException("无法启动系统检查");
        using var registration = ct.Register(() => { try { p.Kill(true); } catch {} });
        var output = p.StandardOutput.ReadToEndAsync(ct);
        var error = p.StandardError.ReadToEndAsync(ct);
        await p.WaitForExitAsync(ct);
        var text = await output;
        if (p.ExitCode != 0) throw new IOException((await error).Trim());
        return text.Length > 18000 ? text[..18000] : text;
    }
    public static async Task<string> Run(string name, JsonObject args, CancellationToken ct)
    {
        switch (name) {
            case "system_status": return await PowerShell("Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,LastBootUpTime | Format-List | Out-String; Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer,Model,TotalPhysicalMemory | Format-List | Out-String; Get-CimInstance Win32_Processor | Select-Object Name,NumberOfLogicalProcessors | Format-List | Out-String",ct);
            case "disk_summary": return string.Join("\n",DriveInfo.GetDrives().Where(d=>d.IsReady).Select(d=>$"{d.Name} 总计 {d.TotalSize/1e9:F1} GB，可用 {d.AvailableFreeSpace/1e9:F1} GB"));
            case "process_list": return string.Join("\n",Process.GetProcesses().OrderByDescending(p=>{try{return p.WorkingSet64;}catch{return 0L;}}).Take(20).Select(p=>{try{return $"{p.ProcessName} {p.WorkingSet64/1e6:F0} MB";}catch{return "进程已退出";}}));
            case "network_status": return await PowerShell("Get-NetAdapter | Select-Object Name,Status,LinkSpeed | Format-Table | Out-String",ct);
            case "app_inventory": return await PowerShell("Get-ItemProperty 'HKLM:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\*','HKLM:\\Software\\WOW6432Node\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\*','HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\*' -ErrorAction SilentlyContinue | Where-Object DisplayName | Select-Object DisplayName,DisplayVersion | Format-Table -AutoSize | Out-String -Width 180",ct);
            case "startup_items":
                using (var key=Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run"))
                    return key == null ? "当前用户 Run 项为空" : string.Join("\n",key.GetValueNames().Select(n=>$"{n}: {key.GetValue(n)}"));
            case "directory_inspect":
                var path=Path.GetFullPath(args["path"]?.GetValue<string>() ?? "");
                var home=Path.GetFullPath(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)).TrimEnd(Path.DirectorySeparatorChar);
                if (!path.Equals(home,StringComparison.OrdinalIgnoreCase) && !path.StartsWith(home+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))
                    throw new IOException("仅可扫描用户目录");
                for (var dir=new DirectoryInfo(path); dir != null; dir=dir.Parent)
                    if ((dir.Attributes & FileAttributes.ReparsePoint)!=0) throw new IOException("不扫描链接目录");
                return await Task.Run(() => {
                    var pending=new Stack<string>(); pending.Push(path); long bytes=0,count=0,skipped=0;
                    while(pending.Count>0) {
                        ct.ThrowIfCancellationRequested();
                        var current=pending.Pop();
                        try {
                            foreach(var entry in new DirectoryInfo(current).EnumerateFileSystemInfos()) {
                                ct.ThrowIfCancellationRequested();
                                try {
                                    if ((entry.Attributes & FileAttributes.ReparsePoint)!=0) {skipped++;continue;}
                                    if (entry is DirectoryInfo) pending.Push(entry.FullName);
                                    else if(entry is FileInfo file) {bytes+=file.Length;count++;}
                                } catch(IOException) {skipped++;}
                            }
                        } catch(UnauthorizedAccessException) {skipped++;} catch(IOException) {skipped++;}
                    }
                    return $"{path}：{bytes/1e9:F2} GB，{count} 个文件，跳过 {skipped} 项";
                },ct);
            default: throw new IOException("未知检查");
        }
    }
}

internal sealed class Agent
{
    static readonly HttpClient Http=new(new HttpClientHandler { AllowAutoRedirect=false }) { Timeout=TimeSpan.FromMinutes(5) };
    static JsonNode SystemMessage() => JsonSerializer.SerializeToNode(new {role="system",content="你是钛医院电脑管家。结合上下文理解用户意图，按需调用只读工具获取真实结果。用用户的语言分段回答，说明检查局限。不能执行删除或修改。"})!;
    readonly List<JsonNode> messages = new() {SystemMessage()};
    string contextId="";
    public async Task<string> Ask(string question, CancellationToken ct)
    {
        var profile=Distribution.Standard ? null : ModelStore.Selected;
        if(!Distribution.Standard && (profile==null || !profile.Valid)) throw new IOException("请先配置模型");
        var endpoint=Distribution.Standard
            ? (Uri.TryCreate(Distribution.Relay,UriKind.Absolute,out var relay) && relay.Scheme=="https" && string.IsNullOrEmpty(relay.UserInfo) ? relay : throw new IOException("官方服务地址尚未配置"))
            : profile!.Endpoint!;
        var key=Distribution.Standard ? null : Distribution.Key(profile!.Id);
        var model=Distribution.Standard ? "qwen4-max" : profile!.Model;
        var nextContext=Distribution.Standard ? "Qwen4-Max" : profile!.ContextId;
        if(contextId!=nextContext) {
            contextId=nextContext;messages.Clear();messages.Add(SystemMessage());
        }
        int previous=messages.Count;
        messages.Add(JsonSerializer.SerializeToNode(new {role="user",content=question})!);
        try {
            var tools=Diagnostics.Tools.Select(t=>new {type="function",function=new {name=t.Key,description=t.Value,
                parameters=new {type="object",properties=t.Key=="directory_inspect" ? new Dictionary<string,object>{{"path",new {type="string"}}} : new(),
                    required=t.Key=="directory_inspect" ? new[]{"path"} : Array.Empty<string>(),additionalProperties=false}}}).ToArray();
            for(int round=0;round<6;round++) {
                using var request=new HttpRequestMessage(HttpMethod.Post,endpoint);
                if(key!=null) request.Headers.Authorization=new AuthenticationHeaderValue("Bearer",key);
                request.Content=new StringContent(JsonSerializer.Serialize(new {model,messages,tools,stream=false}),Encoding.UTF8,"application/json");
                using var response=await Http.SendAsync(request,ct);
                if(!response.IsSuccessStatusCode) throw new IOException($"模型服务返回 HTTP {(int)response.StatusCode}");
                var json=JsonNode.Parse(await response.Content.ReadAsStringAsync(ct));
                var message=json?["choices"]?[0]?["message"]?.AsObject() ?? throw new IOException("模型响应格式错误");
                var calls=message["tool_calls"] as JsonArray;
                if(calls==null || calls.Count==0) {
                    var answer=message["content"]?.GetValue<string>() ?? "";
                    messages.Add(new JsonObject {["role"]="assistant",["content"]=answer});
                    return answer;
                }
                messages.Add(new JsonObject {["role"]="assistant",["content"]="",["tool_calls"]=calls.DeepClone()});
                foreach(var call in calls) {
                    var id=call?["id"]?.GetValue<string>() ?? "";
                    var fn=call?["function"];
                    var name=fn?["name"]?.GetValue<string>() ?? "";
                    string result;
                    try {
                        var args=JsonNode.Parse(fn?["arguments"]?.GetValue<string>() ?? "{}")?.AsObject() ?? new();
                        result=await Diagnostics.Run(name,args,ct);
                    } catch(OperationCanceledException) {throw;}
                    catch(Exception e) {result="检查失败："+e.Message;}
                    messages.Add(new JsonObject {["role"]="tool",["tool_call_id"]=id,["content"]=result});
                }
            }
            throw new IOException("检查步骤过多，请缩小问题范围");
        } catch { if(messages.Count>previous)messages.RemoveRange(previous,messages.Count-previous); throw; }
    }
}

internal sealed class MainWindow : Window
{
    readonly StackPanel conversation=new() {Margin=new Thickness(12)};
    readonly TextBox input=new() {MinHeight=65,AcceptsReturn=true,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(8)};
    readonly Button send=new() {Content="发送",MinWidth=85,Margin=new Thickness(8)};
    readonly Button cancel=new() {Content="取消",IsEnabled=false,Margin=new Thickness(8)};
    readonly ScrollViewer scroll=new() {VerticalScrollBarVisibility=ScrollBarVisibility.Auto};
    readonly Agent agent=new();
    readonly ComboBox models=new() {MinWidth=145,Margin=new Thickness(10,0,10,0)};
    CancellationTokenSource? pending;
    public MainWindow()
    {
        Title="钛医院 · "+(Distribution.Standard?"标准版":"社区版"); Width=900; Height=700;
        var root=new DockPanel {Background=new SolidColorBrush(Color.FromRgb(237,246,243))};
        var top=new DockPanel {Margin=new Thickness(14)};
        var settings=new Button {Content="设置",Padding=new Thickness(12,6,12,6)};
        DockPanel.SetDock(settings,Dock.Right); top.Children.Add(settings);
        if(!Distribution.Standard) {
            DockPanel.SetDock(models,Dock.Right);top.Children.Add(models);RefreshModels();
            models.SelectionChanged+=(_,_)=>{
                if(models.SelectedItem is ModelProfile p) {
                    try {ModelStore.Select(p.Id);} catch(Exception e) {MessageBox.Show(this,e.Message,"保存失败");}
                }
            };
            models.DisplayMemberPath="Name";
        }
        top.Children.Add(new TextBlock {Text="钛医院",FontSize=23,FontWeight=FontWeights.SemiBold});
        DockPanel.SetDock(top,Dock.Top); root.Children.Add(top);
        var composer=new StackPanel {Margin=new Thickness(12)};
        composer.Children.Add(input);
        var buttons=new StackPanel {Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right};
        buttons.Children.Add(cancel);buttons.Children.Add(send);composer.Children.Add(buttons);
        DockPanel.SetDock(composer,Dock.Bottom);root.Children.Add(composer);
        scroll.Content=conversation;root.Children.Add(scroll);Content=root;
        settings.Click+=(_,_)=>Settings();
        cancel.Click+=(_,_)=>pending?.Cancel();
        send.Click+=async (_,_)=>await Submit();
    }
    void Add(string role,string text)
    {
        var box=new TextBlock {Text=role+"\n"+text,TextWrapping=TextWrapping.Wrap,FontSize=15,Margin=new Thickness(8),Padding=new Thickness(10),
            Background=role=="你"? new SolidColorBrush(Color.FromRgb(213,237,229)):Brushes.White};
        conversation.Children.Add(box);scroll.ScrollToEnd();
    }
    async Task Submit()
    {
        var q=input.Text.Trim(); if(q.Length==0 || pending!=null)return;
        input.Clear();Add("你",q); pending=new CancellationTokenSource();send.IsEnabled=false;cancel.IsEnabled=true;
        try {Add("钛医",await agent.Ask(q,pending.Token));}
        catch(OperationCanceledException) {Add("钛医","已取消检查。");}
        catch(Exception e) {Add("钛医",e.Message);}
        finally {pending.Dispose();pending=null;send.IsEnabled=true;cancel.IsEnabled=false;}
    }
    void RefreshModels()
    {
        if(Distribution.Standard)return;
        var config=ModelStore.Load();
        models.ItemsSource=config.Profiles;
        models.SelectedItem=config.Profiles.FirstOrDefault(p=>p.Id==config.Selected) ?? config.Profiles.FirstOrDefault();
        models.DisplayMemberPath="Name";
    }
    void Settings()
    {
        if(!Distribution.Standard) {FeedbackSettings.Show(this,()=>{ModelSettings.Show(this);RefreshModels();});return;}
        FeedbackSettings.Show(this,()=>MessageBox.Show(this,"标准版使用官方模型服务，无需填写 API Key。","设置"));
    }
}

public static class Program
{
    [STAThread] public static void Main() => new Application().Run(new MainWindow());
}
