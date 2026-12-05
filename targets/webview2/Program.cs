using System.Text.Json;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using WinOp.Targets;

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        var a = TargetArgs.Parse(args); // before any UI: a usage error ends here
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new WebForm(a));
    }
}

// The standard screen (protocol: PROTOCOL.md) as shared/web in WebView2. TargetForm places the form and writes the state
// file; the page reports its state and its rects (physical px relative to the client area) through
// chrome.webview.postMessage, and nothing is written before its first report (so "ready" means the page is loaded).
sealed class WebForm : TargetForm
{
    const string Host = "winop-target.example"; // virtual host name of the web\ folder next to the exe
    readonly WebView2 web = new() { Dock = DockStyle.Fill };
    JsonElement? report;

    public WebForm(Dictionary<string, string> a) : base(a, "webview2", "WinOp Test Target - WebView2")
    {
        // Like targets/winforms: sizes in 96-DPI px, scaled to the monitor's DPI when the form loads
        SuspendLayout();
        AutoScaleDimensions = new SizeF(96F, 96F);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(420, 560);
        Controls.Add(web);
        ResumeLayout(false);
        Shown += async (_, _) =>
        {
            // No WebView2 Runtime (WebView2RuntimeNotFoundException) or a failed start: end without a dialog, exit code 1
            try { await Start(); }
            catch (Exception) { Environment.ExitCode = 1; Close(); }
        };
    }

    async Task Start()
    {
        // One user data folder under %TEMP% for every instance (not the default next to the exe, which may be read-only,
        // nor the user's profile). Instances with the same folder and options share one browser process, which WebView2
        // supports. Occlusion by another window must not throttle the page's timers
        var data = Path.Combine(Path.GetTempPath(), "winop-webview2-target");
        var options = new CoreWebView2EnvironmentOptions("--disable-features=CalculateNativeWinOcclusion");
        var env = await CoreWebView2Environment.CreateAsync(null, data, options);
        await web.EnsureCoreWebView2Async(env);
        var core = web.CoreWebView2;
        core.Settings.IsZoomControlEnabled = false;
        core.Settings.AreDefaultContextMenusEnabled = false;
        core.Settings.IsStatusBarEnabled = false;
        core.SetVirtualHostNameToFolderMapping(Host, Path.Combine(AppContext.BaseDirectory, "web"), CoreWebView2HostResourceAccessKind.Deny);
        core.WebMessageReceived += (_, e) =>
        {
            using var d = JsonDocument.Parse(e.WebMessageAsJson);
            report = d.RootElement.Clone();
        };
        core.Navigate($"https://{Host}/index.html");
    }

    protected override bool Ready => report != null;

    protected override void WriteState(Utf8JsonWriter w)
    {
        foreach (var p in report!.Value.GetProperty("state").EnumerateObject()) p.WriteTo(w);
    }

    protected override Action<Utf8JsonWriter> Rects => w =>
    {
        var o = web.PointToScreen(Point.Empty); // the page fills the WebView2 control
        foreach (var p in report!.Value.GetProperty("rects").EnumerateObject())
        {
            var v = p.Value.EnumerateArray().Select(e => e.GetInt32()).ToArray();
            StateFile.Rect(w, p.Name, o.X + v[0], o.Y + v[1], v[2], v[3]);
        }
    };
}
