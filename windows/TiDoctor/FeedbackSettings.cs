using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Imaging;

namespace TiDoctor;

internal static class FeedbackSettings
{
    static string L(string chinese, string english) => System.Globalization.CultureInfo.CurrentUICulture.Name.StartsWith("zh", StringComparison.OrdinalIgnoreCase) ? chinese : english;
    public static void Show(Window owner, Action models)
    {
        var panel = new StackPanel { Margin = new Thickness(24) };
        var window = new Window { Title = "设置", Owner = owner, Width = 460, Height = 245,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, Content = panel };
        var header = new DockPanel();
        var feedback = new Button { Content = L("钛医院反馈", "TiDoctor feedback"), Padding = new Thickness(10,5,10,5) };
        DockPanel.SetDock(feedback, Dock.Right);
        header.Children.Add(feedback);
        header.Children.Add(new TextBlock { Text = L("钛医院 · 社区版", "TiDoctor · Community"), FontSize = 20, VerticalAlignment = VerticalAlignment.Center });
        panel.Children.Add(header);
        var model = new Button { Content = L("模型设置", "Model settings"), Margin = new Thickness(0,24,0,0), Padding = new Thickness(10,6,10,6), HorizontalAlignment = HorizontalAlignment.Left };
        model.Click += (_,_) => { window.Close(); models(); };
        panel.Children.Add(model);
        feedback.Click += (_,_) => ShowCode(window);
        window.ShowDialog();
    }

    static void ShowCode(Window owner)
    {
        var panel = new StackPanel { Margin = new Thickness(20) };
        var window = new Window { Title = L("钛医院反馈", "TiDoctor feedback"), Owner = owner, Width = 350, Height = 420,
            ResizeMode = ResizeMode.NoResize, WindowStartupLocation = WindowStartupLocation.CenterOwner, Content = panel };
        using var stream = typeof(FeedbackSettings).Assembly.GetManifestResourceStream("TiDoctor.feedback.png");
        if (stream != null) {
            var bitmap = new BitmapImage();
            bitmap.BeginInit(); bitmap.CacheOption = BitmapCacheOption.OnLoad; bitmap.StreamSource = stream; bitmap.EndInit();
            panel.Children.Add(new Image { Source = bitmap, Width = 250, Height = 250 });
        }
        panel.Children.Add(new TextBlock { Text = L("扫描二维码添加我的微信，我会邀请您加入反馈群。", "Scan to add me on WeChat. I will invite you to the feedback group."), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0,12,0,10) });
        var close = new Button { Content = L("完成", "Done"), Padding = new Thickness(10,5,10,5) };
        close.Click += (_,_) => window.Close();
        panel.Children.Add(close);
        window.ShowDialog();
    }
}
