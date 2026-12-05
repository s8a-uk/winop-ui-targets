using System.Runtime.InteropServices;
using System.Text.Json;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.Foundation;
using Windows.Graphics;

namespace WinOp.Targets;

// The standard screen (protocol: PROTOCOL.md). AutomationProperties.AutomationId is the AutomationId
sealed partial class StandardWindow : Window
{
    static readonly FontFamily SegoeUI = new("Segoe UI");
    const double ItemHeight = 17; // fixed row height: the list scrolls in pixels, so listTop = offset / ItemHeight
    readonly TextBox single = Edit(new());
    readonly TextBox multi = Edit(new() { AcceptsReturn = true, TextWrapping = TextWrapping.Wrap });
    readonly Button button = new()
    {
        Content = "Increment", FontSize = 12, Padding = new(4, 2, 4, 2), Background = new SolidColorBrush(ColorHelper.FromArgb(0xff, 0xfd, 0xfd, 0xfd)),
        BorderBrush = new SolidColorBrush(ColorHelper.FromArgb(0xff, 0xd0, 0xd0, 0xd0)), BorderThickness = new(1),
    };
    readonly TextBlock counter = new() { Text = "Count: 0", FontSize = 12, Padding = new(0, 2, 0, 0) };
    readonly ListView list = new()
    {
        Background = new SolidColorBrush(Colors.White), BorderBrush = new SolidColorBrush(ColorHelper.FromArgb(0xff, 0x82, 0x87, 0x90)),
        BorderThickness = new(1), SelectionMode = ListViewSelectionMode.Single,
    };
    readonly Slider slider = new() { Minimum = 0, Maximum = 100, StepFrequency = 1, TickFrequency = 10, TickPlacement = TickPlacement.BottomRight };
    readonly FrameworkElement[] focusable;
    readonly StateFile file;
    readonly nint hwnd;
    readonly Canvas screen; // the content, kept here: Write never goes through Window.Content
    bool closed;
    int count;

    public StandardWindow(Dictionary<string, string> a)
    {
        file = new StateFile(a["state"], "winui3");
        Title = "WinOp Test Target - WinUI 3";
        focusable = [single, multi, button, list, slider];

        foreach (var (e, id, name) in new (FrameworkElement, string, string?)[] {
            (single, "singleLine", "Single line"), (multi, "multiLine", "Multi line"), (button, "incrementButton", null),
            (counter, "counterLabel", null), (list, "itemList", "Items"), (slider, "slider", "Value") })
        {
            AutomationProperties.SetAutomationId(e, id);
            if (name != null) AutomationProperties.SetName(e, name);
        }
        ScrollViewer.SetVerticalScrollBarVisibility(multi, ScrollBarVisibility.Auto);
        list.ItemContainerStyle = new Style(typeof(ListViewItem))
        {
            Setters =
            {
                new Setter(FrameworkElement.MinHeightProperty, 0.0), new Setter(FrameworkElement.HeightProperty, ItemHeight),
                new Setter(Control.PaddingProperty, new Thickness(4, 0, 4, 0)), new Setter(Control.FontSizeProperty, 12.0), new Setter(Control.FontFamilyProperty, SegoeUI),
            },
        };
        for (var i = 1; i <= 200; i++) list.Items.Add($"Item {i:000}");
        button.Click += (_, _) => counter.Text = $"Count: {++count}";

        // Absolute positions from the PROTOCOL.md layout table (DIPs = 96-DPI px); added in tab order, each label before its field
        var panel = new Canvas { Background = new SolidColorBrush(ColorHelper.FromArgb(0xff, 0xf0, 0xf0, 0xf0)) };
        foreach (var (e, y, w, h) in new (FrameworkElement, double, double, double)[] {
            (Label("Single line"), 10, 200, 20), (single, 30, 400, double.NaN /* natural height */),
            (Label("Multi line"), 64, 200, 20), (multi, 84, 400, 72),
            (button, 166, 120, 30), (counter, 206, 200, 20),
            (Label("Items"), 236, 200, 20), (list, 256, 400, 140),
            (Label("Value"), 406, 200, 20), (slider, 426, 400, 45) })
        {
            e.Width = w; e.Height = h;
            if (e is Control c) c.FontFamily = SegoeUI; else if (e is TextBlock tb) tb.FontFamily = SegoeUI; // not the UI language's default font
            Canvas.SetLeft(e, 10); Canvas.SetTop(e, y);
            panel.Children.Add(e);
        }
        Content = panel;

        // --x --y are physical px, as AppWindow's coordinates. The client area is 420x560 at 96 DPI
        hwnd = WinRT.Interop.WindowNative.GetWindowHandle(this);
        AppWindow.Move(new PointInt32(int.Parse(a["x"]), int.Parse(a["y"])));
        var scale = GetDpiForWindow(hwnd) / 96.0;
        AppWindow.ResizeClient(new SizeInt32((int)Math.Round(420 * scale), (int)Math.Round(560 * scale)));

        screen = panel;
        var timer = DispatcherQueue.CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(100);
        timer.Tick += (_, _) => Write();
        // The panel is loaded once the shown window has its content laid out; Write checks the rest
        panel.Loaded += (_, _) => { if (!closed) { Write(); timer.Start(); } };
        // After Closed the window's XAML objects are torn down while the dispatcher still runs (Application.Start returns
        // later): touching them then is an access violation (0xC0000005), so the timer stops and Write stays out
        Closed += (_, _) => { closed = true; timer.Stop(); };
        AppWindow.Show(false); // not Activate(): the user's typing must not go to a test window
    }

    // A plain text box: 12 px text, white with a 1 px grey border (the template's minimum height stays)
    static TextBox Edit(TextBox t)
    {
        t.FontSize = 12; t.Padding = new(5, 2, 5, 1); t.BorderThickness = new(1);
        t.Background = new SolidColorBrush(Colors.White); t.BorderBrush = new SolidColorBrush(ColorHelper.FromArgb(0xff, 0x7a, 0x7a, 0x7a));
        return t;
    }

    static TextBlock Label(string text) => new() { Text = text, FontSize = 12, Padding = new(0, 2, 0, 0) };

    void Write()
    {
        // Ready: the window is shown and its content laid out at the client size
        if (closed || screen.XamlRoot is not { } root || !IsWindowVisible(hwnd) || screen.ActualWidth <= 0) return;
        file.Update(hwnd, w =>
        {
            w.WriteString("singleLine", single.Text);
            w.WriteString("multiLine", StateFile.Lines(multi.Text));
            w.WriteNumber("counter", count);
            w.WriteNumber("listTop", (int)((Find<ScrollViewer>(list)?.VerticalOffset ?? 0) / ItemHeight + 0.01));
            w.WriteNumber("slider", (int)Math.Round(slider.Value));
            w.WriteString("focused", Focused(root));
        }, w =>
        {
            var scale = root.RasterizationScale;
            var origin = new POINT();
            ClientToScreen(hwnd, ref origin);
            void Rect(string name, FrameworkElement e)
            {
                // TransformToVisual(null) gives DIPs from the top left of the client area
                var p = e.TransformToVisual(null).TransformPoint(new Point(0, 0));
                // ActualSize is the arranged box (a TextBlock's ActualWidth/Height is only its text's extent)
                var s = e.ActualSize;
                StateFile.Rect(w, name, origin.X + p.X * scale, origin.Y + p.Y * scale, s.X * scale, s.Y * scale);
            }
            Rect("singleLine", single); Rect("multiLine", multi); Rect("incrementButton", button);
            Rect("counterLabel", counter); Rect("itemList", list); Rect("slider", slider);
            if (Find<Thumb>(slider, "HorizontalThumb") is { } thumb) Rect("sliderThumb", thumb);
        });
    }

    // The standard name of the part that holds the keyboard focus (a list item counts as the list). XAML keeps its focused
    // element while the window is inactive: "" unless the window is the foreground one
    string Focused(XamlRoot root)
    {
        if (GetForegroundWindow() != hwnd) return "";
        for (var o = FocusManager.GetFocusedElement(root) as DependencyObject; o != null; o = VisualTreeHelper.GetParent(o))
            if (o is FrameworkElement f && Array.IndexOf(focusable, f) >= 0) return AutomationProperties.GetAutomationId(f);
        return "";
    }

    static T? Find<T>(DependencyObject o, string? name = null) where T : FrameworkElement
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++)
            if (VisualTreeHelper.GetChild(o, i) is var c && (c is T t && (name == null || t.Name == name) ? t : Find<T>(c, name)) is { } r) return r;
        return null;
    }

    [StructLayout(LayoutKind.Sequential)] struct POINT { public int X, Y; }
    [DllImport("user32.dll")] static extern bool ClientToScreen(nint h, ref POINT p);
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(nint h);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(nint h);
    [DllImport("user32.dll")] static extern nint GetForegroundWindow();
}
