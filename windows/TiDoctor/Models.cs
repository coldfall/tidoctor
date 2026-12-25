using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Controls;

namespace TiDoctor;

internal sealed class ModelProfile
{
    public ModelProfile() {}
    public string Id {get;set;}="default";
    public string Name {get;set;}="Qwen4-Max";
    public string Model {get;set;}="qwen4-max";
    public string Address {get;set;}="https://dashscope.aliyuncs.com/compatible-mode/v1";
    public bool FullUrl {get;set;}
    [JsonIgnore] public Uri? Endpoint {
        get {
            if(!Uri.TryCreate(Address.Trim(),UriKind.Absolute,out var uri) || !string.IsNullOrEmpty(uri.UserInfo)
                || !string.IsNullOrEmpty(uri.Fragment)) return null;
            if(uri.Scheme!="https" && !(uri.Scheme=="http" && uri.IsLoopback)) return null;
            if(FullUrl) return uri;
            if(!string.IsNullOrEmpty(uri.Query) || uri.AbsolutePath.TrimEnd('/').EndsWith("/chat/completions",StringComparison.OrdinalIgnoreCase)) return null;
            return new Uri(uri.AbsoluteUri.TrimEnd('/')+"/chat/completions");
        }
    }
    [JsonIgnore] public bool Valid => Endpoint!=null && !string.IsNullOrWhiteSpace(Model) && !string.IsNullOrWhiteSpace(Name) && Name.Length<=32;
    [JsonIgnore] public string ContextId {
        get {
            var initial=new ModelProfile();
            if(Id=="default" && Model==initial.Model && Address==initial.Address && !FullUrl) return "Qwen4-Max";
            return Id+":"+Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(Model+"|"+Endpoint)));
        }
    }
    public ModelProfile Copy() => new() {Id=Id,Name=Name,Model=Model,Address=Address,FullUrl=FullUrl};
}

internal sealed class ModelConfig
{
    public ModelConfig() {}
    public List<ModelProfile> Profiles {get;set;}=new() {new ModelProfile()};
    public string Selected {get;set;}="default";
}

internal static class ModelStore
{
    static string Folder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"TiDoctor");
    static string FilePath => Path.Combine(Folder,"models.json");
    public static ModelConfig Load() {
        try {
            var config=JsonSerializer.Deserialize<ModelConfig>(File.ReadAllText(FilePath));
            return config ?? new();
        } catch {return new();}
    }
    public static void Save(ModelConfig config) {
        Directory.CreateDirectory(Folder);
        var temp=FilePath+".tmp";
        File.WriteAllText(temp,JsonSerializer.Serialize(config));
        File.Move(temp,FilePath,true);
    }
    public static ModelProfile? Selected {
        get {var c=Load();return c.Profiles.FirstOrDefault(p=>p.Id==c.Selected) ?? c.Profiles.FirstOrDefault();}
    }
    public static void Select(string id) {var c=Load();c.Selected=id;Save(c);}
    public static async Task<string> Check(ModelProfile profile,string key) {
        if(!profile.Valid) return "请填写有效的请求地址和模型 ID。";
        try {
            using var client=new HttpClient(new HttpClientHandler {AllowAutoRedirect=false}) {Timeout=TimeSpan.FromSeconds(20)};
            using var request=new HttpRequestMessage(HttpMethod.Post,profile.Endpoint);
            if(key.Length>0) request.Headers.Authorization=new AuthenticationHeaderValue("Bearer",key);
            request.Content=new StringContent(JsonSerializer.Serialize(new {
                model=profile.Model,messages=new[]{new {role="user",content="你好"}},max_tokens=1,stream=false
            }),Encoding.UTF8,"application/json");
            using var response=await client.SendAsync(request);
            int code=(int)response.StatusCode;
            if(code==200) {
                var json=JsonNode.Parse(await response.Content.ReadAsStringAsync());
                return json?["choices"] is JsonArray a && a.Count>0 ? "连接成功，模型可以响应。" : "服务返回格式异常。";
            }
            if(code==401 || code==403) return "认证失败，请检查 API Key。";
            if(code==404) return "找不到模型或接口，请检查请求地址和模型 ID。";
            if(code==429) return "服务请求过于频繁或额度不足。";
            return $"服务返回 HTTP {code}。";
        } catch {return "连接失败，请检查网络和服务地址。";}
    }
}

internal static class ModelSettings
{
    public static void Show(Window owner) {
        var config=ModelStore.Load();
        var panel=new StackPanel {Margin=new Thickness(18)};
        var win=new Window {Title="自定义模型",Owner=owner,Width=560,Height=440,
            WindowStartupLocation=WindowStartupLocation.CenterOwner,Content=new ScrollViewer {Content=panel,VerticalScrollBarVisibility=ScrollBarVisibility.Auto}};
        panel.Children.Add(new TextBlock {Text="支持 OpenAI Chat Completions 格式",Margin=new Thickness(0,0,0,12)});
        var list=new ListBox {MinHeight=120};panel.Children.Add(list);
        void Refresh() {
            list.Items.Clear();
            foreach(var p in config.Profiles) list.Items.Add((p.Id==config.Selected?"✓ ":"")+p.Name+"  ·  "+p.Model);
            list.SelectedIndex=config.Profiles.FindIndex(p=>p.Id==config.Selected);
        }
        void Persist() {ModelStore.Save(config);Refresh();}
        var buttons=new StackPanel {Orientation=Orientation.Horizontal,Margin=new Thickness(0,12,0,0)};
        panel.Children.Add(buttons);
        Button Make(string label,Action action) {
            var b=new Button {Content=label,Padding=new Thickness(10,5,10,5),Margin=new Thickness(0,0,6,0)};
            b.Click+=(_,_)=>{try {action();}catch(Exception e){MessageBox.Show(win,e.Message,"保存失败");}};
            buttons.Children.Add(b);return b;
        }
        Make("添加",()=>{
            var p=new ModelProfile {Id=Guid.NewGuid().ToString(),Name="",Model="",Address=""};
            Edit(win,p,updated=>{config.Profiles.Add(updated);config.Selected=updated.Id;Persist();});
        });
        Make("编辑",()=>{
            int i=list.SelectedIndex;if(i<0)return;
            Edit(win,config.Profiles[i],updated=>{config.Profiles[i]=updated;Persist();});
        });
        Make("设为当前",()=>{
            int i=list.SelectedIndex;if(i<0)return;config.Selected=config.Profiles[i].Id;Persist();
        });
        Make("删除",()=>{
            int i=list.SelectedIndex;if(i<0)return;var p=config.Profiles[i];
            if(MessageBox.Show(win,"删除这个模型配置及其密钥？","删除模型",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;
            Distribution.Clear(p.Id);config.Profiles.RemoveAt(i);
            if(config.Selected==p.Id)config.Selected=config.Profiles.FirstOrDefault()?.Id ?? "";
            Persist();
        });
        Refresh();win.ShowDialog();
    }
    static void Edit(Window owner,ModelProfile original,Action<ModelProfile> saveProfile) {
        var p=original.Copy();
        var panel=new StackPanel {Margin=new Thickness(20)};
        var win=new Window {Title="编辑模型",Owner=owner,Width=510,Height=510,WindowStartupLocation=WindowStartupLocation.CenterOwner,
            Content=new ScrollViewer {Content=panel,VerticalScrollBarVisibility=ScrollBarVisibility.Auto}};
        void Label(string text) => panel.Children.Add(new TextBlock {Text=text,Margin=new Thickness(0,8,0,3)});
        Label("API 格式");panel.Children.Add(new TextBlock {Text="OpenAI Chat Completions"});
        var full=new CheckBox {Content="完整 URL",IsChecked=p.FullUrl,Margin=new Thickness(0,10,0,0)};panel.Children.Add(full);
        Label("请求地址");
        var address=new TextBox {Text=p.Address};panel.Children.Add(address);
        panel.Children.Add(new TextBlock {Text="基础地址会自动补充 /chat/completions。",TextWrapping=TextWrapping.Wrap});
        Label("模型 ID");var model=new TextBox {Text=p.Model};panel.Children.Add(model);
        Label("模型显示名称（可选）");var name=new TextBox {Text=p.Name,MaxLength=32};panel.Children.Add(name);
        Label("API 密钥");
        bool hasKey=!string.IsNullOrEmpty(Distribution.Key(p.Id));
        var key=new PasswordBox();panel.Children.Add(key);
        var remove=new CheckBox {Content="移除已保存的密钥",Visibility=hasKey?Visibility.Visible:Visibility.Collapsed};panel.Children.Add(remove);
        var status=new TextBlock {TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,8,0,0)};panel.Children.Add(status);
        ModelProfile Read() {
            var next=p.Copy();next.Address=address.Text.Trim();next.FullUrl=full.IsChecked==true;
            next.Model=model.Text.Trim();next.Name=name.Text.Trim();
            if(next.Name.Length==0)next.Name=next.Model[..Math.Min(32,next.Model.Length)];
            return next;
        }
        string? Secret(ModelProfile next) {
            var entered=key.Password.Trim();
            if(entered.Any(char.IsWhiteSpace))return null;
            if(entered.Length>0)return entered;
            if(remove.IsChecked==true)return "";
            if(hasKey && next.Endpoint!=original.Endpoint)return null;
            return Distribution.Key(p.Id) ?? "";
        }
        var check=new Button {Content="检查连接",Margin=new Thickness(0,8,0,0)};
        check.Click+=async (_,_)=>{
            var next=Read();var secret=Secret(next);
            if(!next.Valid || secret==null){status.Text="请检查配置，修改地址后需重新输入密钥。";return;}
            check.IsEnabled=false;status.Text="连接中…";
            status.Text=await ModelStore.Check(next,secret);check.IsEnabled=true;
        };
        panel.Children.Add(check);
        panel.Children.Add(new TextBlock {Text="检查连接会发送一条简短请求，可能消耗少量 Token。",TextWrapping=TextWrapping.Wrap});
        var save=new Button {Content="保存",Margin=new Thickness(0,8,0,0)};
        save.Click+=(_,_)=>{
            var next=Read();var secret=Secret(next);
            if(!next.Valid || secret==null){status.Text="请检查配置，修改地址后需重新输入密钥。";return;}
            try {
                if(key.Password.Trim().Length>0)Distribution.Save(secret,p.Id);
                else if(remove.IsChecked==true)Distribution.Clear(p.Id);
                saveProfile(next);win.Close();
            } catch(Exception e){status.Text=e.Message;}
        };
        panel.Children.Add(save);win.ShowDialog();
    }
}
