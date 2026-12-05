using WinOp.Targets;

// SpecialTarget --mode classic|big|hang|occluder|extras --state <path> --x <px> --y <px> [--rows n] [--delay s --hang s]
static class Program
{
    const string Usage = "usage: --mode classic|big|hang|occluder|extras --state <path> --x <px> --y <px> [--rows n] [--delay s] [--hang s]";

    [STAThread]
    static void Main(string[] args)
    {
        // Every usage error exits with code 2 here, before any window
        var a = TargetArgs.Parse(args, Usage);
        int rows = TargetArgs.Int(a, "rows", 1000, Usage), delay = TargetArgs.Int(a, "delay", 3, Usage), hang = TargetArgs.Int(a, "hang", 20, Usage);
        Func<Form>? form = a.GetValueOrDefault("mode") switch
        {
            "classic" => () => new ClassicForm(a),
            "big" => () => new BigForm(a, rows),
            "hang" => () => new HangForm(a, delay, hang),
            "occluder" => () => new OccluderForm(a),
            "extras" => () => new ExtrasForm(a),
            _ => null,
        };
        if (form == null) TargetArgs.Fail(Usage);
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.Run(form());
    }

    public static string Title(Dictionary<string, string> a) => $"WinOp Test Target - special {a["mode"]}";
}
