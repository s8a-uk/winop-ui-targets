using System.IO;
using System.Text;
using System.Text.Json;

namespace WinOp.Targets;

// Protocol 1 for the C# targets. The contract itself (target.json, launch, duties, state file, standard screen) is
// PROTOCOL.md at the repository root: change it there first.

// Shared by the C# targets: the command line and the state file of protocol 1
static class TargetArgs
{
    public const string Usage = "usage: --state <path> --x <px> --y <px> [--name value ...]";

    // Every argument is a "--name value" pair: --state <path> --x <px> --y <px> [--mode <m> ...]; unknown names are kept
    // for the caller. Call it in Main before any UI: on a usage error it does not return (see Fail)
    public static Dictionary<string, string> Parse(string[] args, string usage = Usage)
    {
        var d = new Dictionary<string, string>();
        for (var i = 0; i < args.Length; i += 2)
        {
            // A name without a value: the last argument, or followed by another name
            if (!args[i].StartsWith("--") || args[i].Length == 2 || i + 1 == args.Length || args[i + 1].StartsWith("--")) Fail(usage);
            d[args[i][2..]] = args[i + 1];
        }
        if (string.IsNullOrEmpty(d.GetValueOrDefault("state")) || !int.TryParse(d.GetValueOrDefault("x"), out _) || !int.TryParse(d.GetValueOrDefault("y"), out _))
            Fail(usage);
        return d;
    }

    // Protocol 1 usage error: the usage line to stderr (dropped when there is none) and exit code 2, before any window or dialog
    [System.Diagnostics.CodeAnalysis.DoesNotReturn]
    public static void Fail(string usage = Usage)
    {
        try { Console.Error.WriteLine(usage); } catch (IOException) { }
        Environment.Exit(2);
    }

    // An optional integer argument: its default when absent, a usage error when it is not an integer
    public static int Int(Dictionary<string, string> a, string name, int fallback, string usage = Usage)
    {
        if (!a.TryGetValue(name, out var v)) return fallback;
        if (!int.TryParse(v, out var n)) Fail(usage);
        return n;
    }
}

// Writes the state file when something changed: <path>.tmp, then rename over <path>, UTF-8 without BOM
sealed class StateFile(string path, string target)
{
    static readonly UTF8Encoding Utf8 = new(false);
    string last = "";
    long seq;

    public static string Lines(string s) => s.Replace("\r\n", "\n").Replace('\r', '\n');

    public static void Rect(Utf8JsonWriter w, string name, int x, int y, int width, int height)
    {
        w.WriteStartArray(name);
        w.WriteNumberValue(x); w.WriteNumberValue(y); w.WriteNumberValue(width); w.WriteNumberValue(height);
        w.WriteEndArray();
    }

    // A rect from fractional physical px, rounded edge by edge (protocol 1) so neighbouring rects never overlap or gap
    public static void Rect(Utf8JsonWriter w, string name, double x, double y, double width, double height)
    {
        int left = Round(x), top = Round(y), right = Round(x + width), bottom = Round(y + height);
        Rect(w, name, left, top, right - left, bottom - top);
    }

    // Half away from zero, like C's lround (Math.Round alone rounds half to even)
    public static int Round(double v) => (int)Math.Round(v, MidpointRounding.AwayFromZero);

    // rects == null writes "rects": null
    public void Update(nint hwnd, Action<Utf8JsonWriter> state, Action<Utf8JsonWriter>? rects)
    {
        using var ms = new MemoryStream();
        using (var w = new Utf8JsonWriter(ms))
        {
            w.WriteStartObject();
            w.WriteBoolean("ready", true);
            w.WriteStartObject("state"); state(w); w.WriteEndObject();
            if (rects == null) w.WriteNull("rects"); else { w.WriteStartObject("rects"); rects(w); w.WriteEndObject(); }
            w.WriteEndObject();
        }
        var body = Encoding.UTF8.GetString(ms.ToArray());
        if (body == last) return;
        var text = $"{{\"protocol\":1,\"target\":\"{target}\",\"pid\":{Environment.ProcessId},\"hwnd\":{(long)hwnd},\"seq\":{seq + 1},{body[1..]}";
        try
        {
            File.WriteAllText(path + ".tmp", text, Utf8);
            File.Move(path + ".tmp", path, overwrite: true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return; } // a reader holds it; retried on the next tick
        last = body;
        seq++;
    }
}
