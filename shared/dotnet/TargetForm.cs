using System.Text.Json;

namespace WinOp.Targets;

// WinForms base of the winforms and special targets: placed at --x --y without taking the foreground, state file every 100 ms
class TargetForm : Form
{
    readonly StateFile file;
    readonly System.Windows.Forms.Timer timer = new() { Interval = 100 };

    protected TargetForm(Dictionary<string, string> a, string target, string title)
    {
        file = new StateFile(a["state"], target);
        Text = title;
        StartPosition = FormStartPosition.Manual;
        Location = new Point(int.Parse(a["x"]), int.Parse(a["y"]));
        timer.Tick += (_, _) => Write();
        Shown += (_, _) => { Write(); timer.Start(); };
    }

    // SW_SHOWNOACTIVATE: the user's typing must not go to a test window
    protected override bool ShowWithoutActivation => true;

    protected virtual void WriteState(Utf8JsonWriter w) { }
    protected virtual Action<Utf8JsonWriter>? Rects => null;
    // False while the window cannot be described yet (e.g. webview2 before its page reports): nothing is written until then
    protected virtual bool Ready => true;

    void Write() { if (Ready) file.Update(Handle, WriteState, Rects); }

    // Screen rect [x,y,w,h] in physical px of a control placed directly on the form
    protected void Rect(Utf8JsonWriter w, string name, Control c)
    {
        var r = RectangleToScreen(c.Bounds);
        StateFile.Rect(w, name, r.X, r.Y, r.Width, r.Height);
    }
}
