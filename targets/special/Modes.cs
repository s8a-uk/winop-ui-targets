using System.Text.Json;
using WinOp.Targets;

// --mode big --rows <n>: many elements. ListView (n rows x 3 columns), a 600-item ComboBox, a RichTextBox
sealed class BigForm : TargetForm
{
    readonly RichTextBox rich = new() { Name = "rich", Left = 10, Top = 10, Width = 400, Height = 60 };

    public BigForm(Dictionary<string, string> a, int rows) : base(a, "special", Program.Title(a))
    {
        Width = 700; Height = 500;
        var combo = new ComboBox { Name = "combo600", Left = 420, Top = 10, Width = 200, DropDownStyle = ComboBoxStyle.DropDownList };
        for (int i = 0; i < 600; i++) combo.Items.Add($"item-{i:000}");
        var list = new ListView { Name = "list", Left = 10, Top = 80, Width = 660, Height = 370, View = View.Details };
        list.Columns.Add("a", 150); list.Columns.Add("b", 150); list.Columns.Add("c", 150);
        list.BeginUpdate();
        for (int i = 0; i < rows; i++) list.Items.Add(new ListViewItem([$"row-{i}", $"b-{i}", $"c-{i}"]));
        list.EndUpdate();
        Controls.AddRange([rich, combo, list]);
    }

    protected override void WriteState(Utf8JsonWriter w) => w.WriteString("rich", StateFile.Lines(rich.Text));
}

// --mode hang --delay <s> --hang <s>: delay seconds after it is shown, or when the text of hangbox ends with '!', the UI thread sleeps for hang seconds (no messages)
sealed class HangForm : TargetForm
{
    public HangForm(Dictionary<string, string> a, int delaySec, int hangSec) : base(a, "special", Program.Title(a))
    {
        Width = 400; Height = 160;
        var box = new TextBox { Name = "hangbox", Text = "hang-text", Left = 10, Top = 10, Width = 300 };
        box.TextChanged += (_, _) => { if (box.Text.EndsWith('!')) Thread.Sleep(hangSec * 1000); }; // typing '!' also hangs it (type_text read-back on a hung target)
        Controls.Add(box);
        var t = new System.Windows.Forms.Timer { Interval = delaySec * 1000 };
        t.Tick += (_, _) => { t.Stop(); Thread.Sleep(hangSec * 1000); };
        Shown += (_, _) => t.Start();
    }
}

// --mode occluder: 700x300 TopMost window to put over another target
sealed class OccluderForm : TargetForm
{
    public OccluderForm(Dictionary<string, string> a) : base(a, "special", Program.Title(a))
    {
        Width = 700; Height = 300;
    }

    // WS_EX_TOPMOST at creation: setting Form.TopMost calls SetWindowPos without SWP_NOACTIVATE and takes the foreground
    protected override CreateParams CreateParams
    {
        get { var p = base.CreateParams; p.ExStyle |= 0x8 /*WS_EX_TOPMOST*/; return p; }
    }
}

// --mode extras: modal button, 3-character field, press button and label, Edit "box" with its own child window
sealed class ExtrasForm : TargetForm
{
    readonly TextBox box = new() { Name = "box", Left = 10, Top = 10, Width = 300 };
    readonly TextBox max3 = new() { Name = "max3", MaxLength = 3, Left = 10, Top = 40, Width = 100 };
    readonly Label pressed = new() { Name = "pressed", Text = "pressed:0", Left = 130, Top = 75, Width = 200 };
    int presses;
    bool modalOpen;

    public ExtrasForm(Dictionary<string, string> a) : base(a, "special", Program.Title(a))
    {
        Width = 400; Height = 200;
        var press = new Button { Name = "press", Text = "Press", Left = 10, Top = 70, Width = 100 };
        press.Click += (_, _) => pressed.Text = $"pressed:{++presses}";
        var modal = new Button { Name = "openModal", Text = "Modal", Left = 10, Top = 105, Width = 100 };
        // UIA Invoke on it does not return while the message box is open. The state timer keeps running in the modal loop
        modal.Click += (_, _) => { modalOpen = true; MessageBox.Show(this, "modal", "WinOp Test Target - modal"); modalOpen = false; };
        Controls.AddRange([box, max3, press, pressed, modal]);
    }

    protected override void WriteState(Utf8JsonWriter w)
    {
        w.WriteString("max3", max3.Text);
        w.WriteString("box", StateFile.Lines(box.Text));
        w.WriteNumber("pressed", presses);
        w.WriteBoolean("modalOpen", modalOpen);
    }
}
