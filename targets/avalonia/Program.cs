using System.Text.Json;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Styling;
using Avalonia.Threading;
using Avalonia.Themes.Fluent;
using Avalonia.VisualTree;
using WinOp.Targets;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        var a = TargetArgs.Parse(args); // a usage error exits with code 2 here, before any window
        AppBuilder.Configure(() => new App(a)).UsePlatformDetect().StartWithClassicDesktopLifetime(args);
    }
}

// Code only, no XAML: the Fluent theme, and the standard window as the main window (closing it ends the process)
sealed class App(Dictionary<string, string> a) : Application
{
    public override void Initialize()
    {
        RequestedThemeVariant = ThemeVariant.Light;
        Styles.Add(new FluentTheme());
        // Dialog-like styling on top of Fluent: Segoe UI 12 px, small paddings, plain colours (Fluent's minimum sizes stay)
        Resources["ControlContentThemeFontSize"] = 12.0;
        Add<TemplatedControl>(new Setter(TemplatedControl.FontSizeProperty, 12.0), new Setter(TemplatedControl.FontFamilyProperty, new FontFamily("Segoe UI")));
        Add<TextBox>(new Setter(TemplatedControl.PaddingProperty, new Thickness(4, 2)),
            new Setter(TemplatedControl.BackgroundProperty, Brushes.White),
            new Setter(TemplatedControl.BorderBrushProperty, Brush(0x7a7a7a)), new Setter(TemplatedControl.CornerRadiusProperty, new CornerRadius(0)));
        Add<Button>(new Setter(TemplatedControl.PaddingProperty, new Thickness(4, 2)),
            new Setter(ContentControl.HorizontalContentAlignmentProperty, HorizontalAlignment.Center),
            new Setter(ContentControl.VerticalContentAlignmentProperty, VerticalAlignment.Center),
            new Setter(TemplatedControl.BackgroundProperty, Brush(0xfdfdfd)), new Setter(TemplatedControl.BorderBrushProperty, Brush(0xd0d0d0)),
            new Setter(TemplatedControl.BorderThicknessProperty, new Thickness(1)), new Setter(TemplatedControl.CornerRadiusProperty, new CornerRadius(4)));
        Add<ListBox>(new Setter(TemplatedControl.BackgroundProperty, Brushes.White), new Setter(TemplatedControl.BorderBrushProperty, Brush(0x828790)),
            new Setter(TemplatedControl.BorderThicknessProperty, new Thickness(1)), new Setter(TemplatedControl.CornerRadiusProperty, new CornerRadius(0)));
        // Compact rows so that about 8 items are visible
        Add<ListBoxItem>(new Setter(TemplatedControl.PaddingProperty, new Thickness(4, 0)));
        Add<Label>(new Setter(TemplatedControl.PaddingProperty, new Thickness(0, 2, 0, 0)));
    }

    void Add<T>(params Setter[] setters) where T : Control
    {
        var s = new Style(x => x.OfType<T>());
        foreach (var t in setters) s.Setters.Add(t);
        Styles.Add(s);
    }

    internal static IBrush Brush(uint rgb) => new SolidColorBrush(Color.FromUInt32(0xff000000 | rgb));

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime d) d.MainWindow = new StandardWindow(a);
        base.OnFrameworkInitializationCompleted();
    }
}

// The standard screen (protocol: PROTOCOL.md). AutomationProperties.AutomationId is the AutomationId
sealed class StandardWindow : Window
{
    readonly TextBox single = new() { VerticalContentAlignment = VerticalAlignment.Center };
    readonly TextBox multi = new() { AcceptsReturn = true, AcceptsTab = false };
    readonly Button button = new() { Content = "Increment" };
    readonly TextBlock counter = new() { Text = "Count: 0", Padding = new(0, 2, 0, 0) };
    readonly ListBox list = new();
    readonly Slider slider = new() { Minimum = 0, Maximum = 100, TickFrequency = 10, TickPlacement = TickPlacement.BottomRight };
    readonly StateFile file;
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(100) };
    nint hwnd;
    int count;

    public StandardWindow(Dictionary<string, string> a)
    {
        file = new StateFile(a["state"], "avalonia");
        Title = "WinOp Test Target - Avalonia";
        Width = 420; Height = 560; // client area, DIPs
        ShowActivated = false; // SW_SHOWNOACTIVATE: the user's typing must not go to a test window
        Topmost = false;
        // --x --y are physical px, as is Window.Position
        WindowStartupLocation = WindowStartupLocation.Manual;
        Position = new PixelPoint(int.Parse(a["x"]), int.Parse(a["y"]));

        foreach (var (c, id, name) in new (Control, string, string?)[] {
            (single, "singleLine", "Single line"), (multi, "multiLine", "Multi line"), (button, "incrementButton", null),
            (counter, "counterLabel", null), (list, "itemList", "Items"), (slider, "slider", "Value") })
        {
            AutomationProperties.SetAutomationId(c, id);
            if (name != null) AutomationProperties.SetName(c, name);
        }
        for (var i = 1; i <= 200; i++) list.Items.Add($"Item {i:000}");
        button.Click += (_, _) => counter.Text = $"Count: {++count}";

        // Absolute positions from the PROTOCOL.md layout table (DIPs = 96-DPI px); added in tab order, each label before its field
        Background = App.Brush(0xf0f0f0);
        var panel = new Canvas();
        foreach (var (c, y, w, h) in new (Control, double, double, double)[] {
            (new Label { Content = "Single line", Target = single }, 10, 200, 20), (single, 30, 400, double.NaN /* natural: Fluent's MinHeight */),
            (new Label { Content = "Multi line", Target = multi }, 64, 200, 20), (multi, 84, 400, 72),
            (button, 166, 120, 30), (counter, 206, 200, 20),
            (new Label { Content = "Items", Target = list }, 236, 200, 20), (list, 256, 400, 140),
            (new Label { Content = "Value", Target = slider }, 406, 200, 20), (slider, 426, 400, 45) })
        {
            c.Width = w; c.Height = h;
            Canvas.SetLeft(c, 10); Canvas.SetTop(c, y);
            panel.Children.Add(c);
        }
        Content = panel;

        // Opened comes after the initial layout and the native show, before the first frame: the first write waits for the
        // timer, and for the top-level HWND
        timer.Tick += (_, _) => Write();
        Opened += (_, _) => timer.Start();
    }

    void Write()
    {
        if (hwnd == 0) hwnd = TryGetPlatformHandle()?.Handle ?? 0;
        if (hwnd == 0 || !IsVisible) return; // never a state with hwnd 0
        file.Update(hwnd, State, Rects);
    }

    void State(Utf8JsonWriter w)
    {
        w.WriteString("singleLine", single.Text ?? "");
        w.WriteString("multiLine", StateFile.Lines(multi.Text ?? ""));
        w.WriteNumber("counter", count);
        w.WriteNumber("listTop", ListTop());
        w.WriteNumber("slider", (int)Math.Round(slider.Value));
        // Avalonia keeps the focused control while the window is inactive: "" unless the window is the active one
        w.WriteString("focused", !IsActive ? "" : ((Control[])[single, multi, button, list, slider])
            .FirstOrDefault(c => c.IsKeyboardFocusWithin) is { } f ? AutomationProperties.GetAutomationId(f) : "");
    }

    void Rects(Utf8JsonWriter w)
    {
        Rect(w, "singleLine", single); Rect(w, "multiLine", multi); Rect(w, "incrementButton", button);
        Rect(w, "counterLabel", counter); Rect(w, "itemList", list); Rect(w, "slider", slider);
        if (slider.GetVisualDescendants().OfType<Thumb>().FirstOrDefault() is { } thumb) Rect(w, "sliderThumb", thumb);
    }

    // The list scrolls by pixels: the top row is the offset over the row height
    int ListTop()
    {
        var sv = list.GetVisualDescendants().OfType<ScrollViewer>().FirstOrDefault();
        var row = list.GetVisualDescendants().OfType<ListBoxItem>().FirstOrDefault()?.Bounds.Height ?? 0;
        return sv == null || row <= 0 ? 0 : (int)Math.Floor((sv.Offset.Y + 0.5) / row);
    }

    // DIPs relative to the client area, scaled to physical px from the client origin (PointToScreen would round each
    // corner on its own); StateFile.Rect rounds edge by edge
    void Rect(Utf8JsonWriter w, string name, Control c)
    {
        var origin = this.PointToScreen(new Point(0, 0));
        var p = c.TranslatePoint(new Point(0, 0), this) ?? default;
        var k = RenderScaling;
        StateFile.Rect(w, name, origin.X + p.X * k, origin.Y + p.Y * k, c.Bounds.Width * k, c.Bounds.Height * k);
    }
}
