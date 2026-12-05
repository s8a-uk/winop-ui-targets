using System.Runtime.InteropServices;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using WinOp.Targets;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        var a = TargetArgs.Parse(args); // a usage error exits with code 2 here, before any window
        new Application().Run(new StandardWindow(a));
    }
}

// The standard screen (protocol: PROTOCOL.md). AutomationProperties.AutomationId is the AutomationId
sealed class StandardWindow : Window
{
    readonly TextBox single = new() { VerticalContentAlignment = VerticalAlignment.Center };
    readonly TextBox multi = new() { AcceptsReturn = true, AcceptsTab = false, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    readonly Button button = new() { Content = "Increment" };
    readonly TextBlock counter = new() { Text = "Count: 0", Padding = new(0, 2, 0, 0) };
    readonly ListBox list = new();
    readonly Slider slider = new() { Minimum = 0, Maximum = 100, TickFrequency = 10, TickPlacement = TickPlacement.BottomRight };
    readonly StateFile file;
    readonly nint hwnd;
    int count;

    public StandardWindow(Dictionary<string, string> a)
    {
        file = new StateFile(a["state"], "wpf");
        Title = "WinOp Test Target - WPF";
        SizeToContent = SizeToContent.WidthAndHeight;
        ShowActivated = false; // the user's typing must not go to a test window
        WindowStartupLocation = WindowStartupLocation.Manual;

        foreach (var (e, id, name) in new (FrameworkElement, string, string?)[] {
            (single, "singleLine", "Single line"), (multi, "multiLine", "Multi line"), (button, "incrementButton", null),
            (counter, "counterLabel", null), (list, "itemList", "Items"), (slider, "slider", "Value") })
        {
            AutomationProperties.SetAutomationId(e, id);
            if (name != null) AutomationProperties.SetName(e, name);
        }
        for (var i = 1; i <= 200; i++) list.Items.Add($"Item {i:000}");
        button.Click += (_, _) => counter.Text = $"Count: {++count}";

        // Absolute positions from the PROTOCOL.md layout table (DIPs = 96-DPI px); added in tab order
        Background = new SolidColorBrush(Color.FromRgb(0xf0, 0xf0, 0xf0));
        list.ItemContainerStyle = new Style(typeof(ListBoxItem)) { Setters = { new Setter(Control.PaddingProperty, new Thickness(2, 0, 2, 0)) } };
        var panel = new Canvas { Width = 420, Height = 560 };
        foreach (var (e, y, w, h) in new (FrameworkElement, double, double, double)[] {
            (Label("Single line", single), 10, 200, 20), (single, 30, 400, 24),
            (Label("Multi line", multi), 64, 200, 20), (multi, 84, 400, 72),
            (button, 166, 120, 30), (counter, 206, 200, 20),
            (Label("Items", list), 236, 200, 20), (list, 256, 400, 140),
            (Label("Value", slider), 406, 200, 20), (slider, 426, 400, 45) })
        {
            e.Width = w; e.Height = h;
            Canvas.SetLeft(e, 10); Canvas.SetTop(e, y);
            panel.Children.Add(e);
        }
        Content = panel;

        // --x --y are physical px: place the hidden window by its handle (Left/Top would be DIPs)
        hwnd = new WindowInteropHelper(this).EnsureHandle();
        SetWindowPos(hwnd, 0, int.Parse(a["x"]), int.Parse(a["y"]), 0, 0, 0x1 | 0x4 | 0x10 /*NOSIZE|NOZORDER|NOACTIVATE*/);

        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(100) };
        // Nothing is written before the first frame: by then the window is shown at its place, sized to its content
        timer.Tick += (_, _) => Write();
        ContentRendered += (_, _) => { Write(); timer.Start(); };
    }

    static Label Label(string text, UIElement target) =>
        new() { Content = text, Target = target, Padding = new(0, 2, 0, 0) };

    void Write() => file.Update(hwnd, w =>
    {
        w.WriteString("singleLine", single.Text);
        w.WriteString("multiLine", StateFile.Lines(multi.Text));
        w.WriteNumber("counter", count);
        w.WriteNumber("listTop", (int)(Find<ScrollViewer>(list)?.VerticalOffset ?? 0)); // item-based scrolling: the offset is the row
        w.WriteNumber("slider", (int)Math.Round(slider.Value));
        w.WriteString("focused", !IsActive ? "" : ((FrameworkElement[])[single, multi, button, list, slider])
            .FirstOrDefault(e => e.IsKeyboardFocusWithin) is { } f ? AutomationProperties.GetAutomationId(f) : "");
    }, w =>
    {
        Rect(w, "singleLine", single); Rect(w, "multiLine", multi); Rect(w, "incrementButton", button);
        Rect(w, "counterLabel", counter); Rect(w, "itemList", list); Rect(w, "slider", slider);
        if ((slider.Template.FindName("PART_Track", slider) as Track)?.Thumb is { } thumb) Rect(w, "sliderThumb", thumb);
    });

    // PointToScreen gives fractional physical px; StateFile.Rect rounds edge by edge
    static void Rect(Utf8JsonWriter w, string name, FrameworkElement e)
    {
        var p0 = e.PointToScreen(new Point(0, 0));
        var p1 = e.PointToScreen(new Point(e.ActualWidth, e.ActualHeight));
        StateFile.Rect(w, name, p0.X, p0.Y, p1.X - p0.X, p1.Y - p0.Y);
    }

    static T? Find<T>(DependencyObject o) where T : DependencyObject
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++)
            if (VisualTreeHelper.GetChild(o, i) is var c && (c as T ?? Find<T>(c)) is { } r) return r;
        return null;
    }

    [DllImport("user32.dll")] static extern bool SetWindowPos(nint h, nint after, int x, int y, int cx, int cy, uint flags);
}
