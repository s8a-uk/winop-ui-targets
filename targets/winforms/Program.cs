using System.Runtime.InteropServices;
using System.Text.Json;
using WinOp.Targets;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        var a = TargetArgs.Parse(args);
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new StandardForm(a));
    }
}

// The standard screen (protocol: PROTOCOL.md). Control.Name is the AutomationId
sealed class StandardForm : TargetForm
{
    readonly TextBox single = new() { Name = "singleLine", AccessibleName = "Single line", Left = 10, Top = 30, Width = 400, Height = 24 };
    readonly TextBox multi = new() { Name = "multiLine", AccessibleName = "Multi line", Left = 10, Top = 84, Width = 400, Height = 72,
                                     Multiline = true, AcceptsReturn = true, AcceptsTab = false, ScrollBars = ScrollBars.Vertical };
    readonly Button button = new() { Name = "incrementButton", Text = "Increment", Left = 10, Top = 166, Width = 120, Height = 30 };
    readonly Label counter = new() { Name = "counterLabel", Text = "Count: 0", Left = 10, Top = 206, Width = 200, Height = 20 };
    readonly ListBox list = new() { Name = "itemList", AccessibleName = "Items", Left = 10, Top = 256, Width = 400, Height = 140, IntegralHeight = false };
    readonly TrackBar slider = new() { Name = "slider", AccessibleName = "Value", Left = 10, Top = 426, Width = 400, Height = 45,
                                       Minimum = 0, Maximum = 100, TickFrequency = 10 };
    int count;

    public StandardForm(Dictionary<string, string> a) : base(a, "winforms", "WinOp Test Target - WinForms")
    {
        SuspendLayout();
        AutoScaleDimensions = new SizeF(96F, 96F);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(420, 560);
        for (var i = 1; i <= 200; i++) list.Items.Add($"Item {i:000}");
        button.Click += (_, _) => counter.Text = $"Count: {++count}";
        // Added in tab order; each label precedes its field
        Controls.AddRange([
            new Label { Text = "Single line", Left = 10, Top = 10, Width = 200, Height = 20 }, single,
            new Label { Text = "Multi line", Left = 10, Top = 64, Width = 200, Height = 20 }, multi,
            button, counter,
            new Label { Text = "Items", Left = 10, Top = 236, Width = 200, Height = 20 }, list,
            new Label { Text = "Value", Left = 10, Top = 406, Width = 200, Height = 20 }, slider,
        ]);
        ResumeLayout(false);
    }

    protected override void WriteState(Utf8JsonWriter w)
    {
        w.WriteString("singleLine", single.Text);
        w.WriteString("multiLine", StateFile.Lines(multi.Text));
        w.WriteNumber("counter", count);
        w.WriteNumber("listTop", list.TopIndex);
        w.WriteNumber("slider", slider.Value);
        w.WriteString("focused", ((Control[])[single, multi, button, counter, list, slider]).FirstOrDefault(c => c.ContainsFocus)?.Name ?? "");
    }

    protected override Action<Utf8JsonWriter> Rects => w =>
    {
        Rect(w, "singleLine", single); Rect(w, "multiLine", multi); Rect(w, "incrementButton", button);
        Rect(w, "counterLabel", counter); Rect(w, "itemList", list); Rect(w, "slider", slider);
        var t = new RECT();
        SendMessage(slider.Handle, 0x419 /*TBM_GETTHUMBRECT*/, 0, ref t);
        var r = slider.RectangleToScreen(Rectangle.FromLTRB(t.Left, t.Top, t.Right, t.Bottom));
        StateFile.Rect(w, "sliderThumb", r.X, r.Y, r.Width, r.Height);
    };

    [StructLayout(LayoutKind.Sequential)] struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] static extern nint SendMessage(nint h, uint m, nint w, ref RECT l);
}
