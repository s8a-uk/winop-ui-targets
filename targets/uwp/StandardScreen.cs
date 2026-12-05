using System;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Windows.Foundation;
using Windows.Graphics.Display;
using Windows.System.Diagnostics;
using Windows.UI.Core;
using Windows.UI.Xaml;
using Windows.UI.Xaml.Automation;
using Windows.UI.Xaml.Controls;
using Windows.UI.Xaml.Controls.Primitives;
using Windows.UI.Xaml.Input;
using Windows.UI.Xaml.Media;

namespace UwpTarget
{
    // The standard screen. Mirrors PROTOCOL.md (as shared/dotnet/TargetProtocol.cs does) by hand: .NET Native has no System.Text.Json
    // and C# 7.3 here. AutomationProperties.AutomationId is the AutomationId
    sealed class StandardScreen : StackPanel
    {
        const double ItemHeight = 24; // fixed row height: the list scrolls in pixels, so listTop = offset / ItemHeight
        readonly TextBox single = new TextBox { Height = 32 };
        readonly TextBox multi = new TextBox { Height = 88, AcceptsReturn = true, TextWrapping = TextWrapping.Wrap };
        readonly Button button = new Button { Content = "Increment", Width = 120 };
        // An explicit 200x20 box (left-aligned: a stretched TextBlock spans the panel)
        readonly TextBlock counter = new TextBlock { Text = "Count: 0", Margin = new Thickness(0, 6, 0, 0), Width = 200, Height = 20, HorizontalAlignment = HorizontalAlignment.Left };
        readonly ListView list = new ListView { Height = 140 };
        readonly Slider slider = new Slider { Minimum = 0, Maximum = 100, StepFrequency = 1, TickFrequency = 10, TickPlacement = TickPlacement.BottomRight };
        readonly FrameworkElement[] focusable;
        readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(100) };
        readonly string path;
        readonly uint pid = ProcessDiagnosticInfo.GetForCurrentProcess().ProcessId;
        readonly IntPtr core = ((ICoreWindowInterop)(object)CoreWindow.GetForCurrentThread()).WindowHandle;
        int count;
        bool ready;
        bool active; // Window.Activated: the app's window is the active one
        string last = "";
        long seq;

        // The window size App asked for and the system accepted, in DIPs; null: whatever size the system gives
        public Size? FinalSize { get; set; }

        public StandardScreen(string statePath)
        {
            path = statePath;
            focusable = new FrameworkElement[] { single, multi, button, list, slider };
            Set(single, "singleLine", "Single line"); Set(multi, "multiLine", "Multi line"); Set(button, "incrementButton", null);
            Set(counter, "counterLabel", null); Set(list, "itemList", "Items"); Set(slider, "slider", "Value");
            ScrollViewer.SetVerticalScrollBarVisibility(multi, ScrollBarVisibility.Auto);
            var item = new Style(typeof(ListViewItem));
            item.Setters.Add(new Setter(MinHeightProperty, ItemHeight));
            item.Setters.Add(new Setter(HeightProperty, ItemHeight));
            list.ItemContainerStyle = item;
            for (var i = 1; i <= 200; i++) list.Items.Add("Item " + i.ToString("000", CultureInfo.InvariantCulture));
            button.Click += (s, e) => counter.Text = "Count: " + (++count).ToString(CultureInfo.InvariantCulture);

            // Added in tab order; each label precedes its field
            Padding = new Thickness(10, 0, 10, 0);
            foreach (var e in new UIElement[] {
                Label("Single line"), single, Label("Multi line"), multi,
                new Border { Height = 10 }, button, counter,
                Label("Items"), list, Label("Value"), slider })
                Children.Add(e);

            timer.Tick += (s, e) => Write();
            Loaded += (s, e) => { Write(); timer.Start(); };
            Unloaded += (s, e) => timer.Stop();
            Window.Current.Activated += (s, e) => active = e.WindowActivationState != CoreWindowActivationState.Deactivated;
        }

        static void Set(FrameworkElement e, string id, string name)
        {
            AutomationProperties.SetAutomationId(e, id);
            if (name != null) AutomationProperties.SetName(e, name);
        }

        static TextBlock Label(string text) => new TextBlock { Text = text, Margin = new Thickness(0, 6, 0, 2) };

        // Writes when something changed: <path>.tmp, then rename over <path>, UTF-8 without BOM (protocol 1)
        void Write()
        {
            // Ready once the window is visible at its final size; then it stays ready
            var bounds = Window.Current.Bounds;
            if (!ready && (!Window.Current.Visible || ActualWidth <= 0 ||
                FinalSize.HasValue && (Math.Abs(bounds.Width - FinalSize.Value.Width) > 1 || Math.Abs(bounds.Height - FinalSize.Value.Height) > 1)))
                return;
            ready = true;
            var b = new StringBuilder();
            b.Append("\"ready\":true,\"state\":{");
            Str(b, "singleLine", single.Text); b.Append(',');
            Str(b, "multiLine", multi.Text.Replace("\r\n", "\n").Replace('\r', '\n')); b.Append(',');
            Num(b, "counter", count); b.Append(',');
            var sv = Find<ScrollViewer>(list, null);
            Num(b, "listTop", (long)((sv == null ? 0 : sv.VerticalOffset) / ItemHeight + 0.01)); b.Append(',');
            Num(b, "slider", (long)Math.Round(slider.Value)); b.Append(',');
            Str(b, "focused", Focused());
            b.Append("},\"rects\":{");
            var scale = DisplayInformation.GetForCurrentView().RawPixelsPerViewPixel;
            // CoreWindow.Bounds: the client area in DIPs, relative to the screen
            var client = Window.Current.CoreWindow.Bounds;
            var origin = new Point(client.X * scale, client.Y * scale);
            var root = Window.Current.Content;
            Rect(b, "singleLine", single, root, scale, origin); Rect(b, "multiLine", multi, root, scale, origin);
            Rect(b, "incrementButton", button, root, scale, origin); Rect(b, "counterLabel", counter, root, scale, origin);
            Rect(b, "itemList", list, root, scale, origin); Rect(b, "slider", slider, root, scale, origin);
            var thumb = Find<Thumb>(slider, "HorizontalThumb");
            if (thumb != null) Rect(b, "sliderThumb", thumb, root, scale, origin);
            if (b[b.Length - 1] == ',') b.Length--;
            b.Append('}');

            var body = b.ToString();
            if (body == last) return;
            // The top-level window is the ApplicationFrameWindow that hosts the CoreWindow
            var top = GetAncestor(core, 2 /*GA_ROOT*/);
            var text = "{\"protocol\":1,\"target\":\"uwp\",\"pid\":" + pid + ",\"hwnd\":" + top.ToInt64() + ",\"seq\":" + (seq + 1) + "," + body + "}";
            try
            {
                File.WriteAllText(path + ".tmp", text, new UTF8Encoding(false));
                if (!MoveFileEx(path + ".tmp", path, 1 /*MOVEFILE_REPLACE_EXISTING*/)) return; // a reader holds it; retried on the next tick
            }
            catch (IOException) { return; }
            catch (UnauthorizedAccessException) { return; }
            last = body;
            seq++;
        }

        // The standard name of the part that holds the keyboard focus (a list item counts as the list). XAML keeps its focused
        // element while the window is inactive: "" unless the app's window is the active one
        string Focused()
        {
            if (!active) return "";
            for (var o = FocusManager.GetFocusedElement() as DependencyObject; o != null; o = VisualTreeHelper.GetParent(o))
                if (o is FrameworkElement f && Array.IndexOf(focusable, f) >= 0) return AutomationProperties.GetAutomationId(f);
            return "";
        }

        // Screen rect [x,y,w,h] in physical px, rounded edge by edge (half away from zero). TransformToVisual(root) gives DIPs
        // from the top left of the CoreWindow's client area; RenderSize is the arranged box (a TextBlock's ActualWidth/Height
        // is only its text's extent)
        static void Rect(StringBuilder b, string name, FrameworkElement e, UIElement root, double scale, Point origin)
        {
            var p = e.TransformToVisual(root).TransformPoint(new Point(0, 0));
            double x = origin.X + p.X * scale, y = origin.Y + p.Y * scale;
            int left = Round(x), top = Round(y), right = Round(x + e.RenderSize.Width * scale), bottom = Round(y + e.RenderSize.Height * scale);
            b.Append('"').Append(name).Append("\":[")
             .Append(left).Append(',').Append(top).Append(',').Append(right - left).Append(',').Append(bottom - top).Append("],");
        }

        static int Round(double v) => (int)Math.Round(v, MidpointRounding.AwayFromZero);

        static void Num(StringBuilder b, string name, long v) => b.Append('"').Append(name).Append("\":").Append(v.ToString(CultureInfo.InvariantCulture));

        static void Str(StringBuilder b, string name, string v)
        {
            b.Append('"').Append(name).Append("\":\"");
            foreach (var c in v)
            {
                if (c == '"' || c == '\\') b.Append('\\').Append(c);
                else if (c < 0x20) b.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                else b.Append(c);
            }
            b.Append('"');
        }

        static T Find<T>(DependencyObject o, string name) where T : FrameworkElement
        {
            for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++)
            {
                var c = VisualTreeHelper.GetChild(o, i);
                var t = c as T;
                if (t != null && (name == null || t.Name == name)) return t;
                var r = Find<T>(c, name);
                if (r != null) return r;
            }
            return null;
        }

        [ComImport, Guid("45D64A29-A63E-4CB6-B498-5781D298CB4F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface ICoreWindowInterop
        {
            IntPtr WindowHandle { get; }
            bool MessageHandled { set; }
        }

        // The one Win32 call left: UWP has no API for the frame window (ApplicationFrameWindow, another process's) that hosts
        // the CoreWindow, and the protocol's hwnd is that top-level window. user32 is not in the UWP API set, so .NET Native
        // binds it only with ExactSpelling (MCG0007 otherwise: a stub that throws at runtime); build.ps1 fails on MCG0007
        [DllImport("user32.dll", ExactSpelling = true)] static extern IntPtr GetAncestor(IntPtr h, uint flags);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool MoveFileEx(string from, string to, uint flags);
    }
}
