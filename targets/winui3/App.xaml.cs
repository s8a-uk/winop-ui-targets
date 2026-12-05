using Microsoft.UI.Xaml;

namespace WinOp.Targets;

public partial class App : Application
{
    readonly Dictionary<string, string> args;
    StandardWindow? window; // keeps the window referenced for the life of the app

    // The arguments as Program.Main checked them
    internal App(Dictionary<string, string> a)
    {
        args = a;
        InitializeComponent();
    }

    protected override void OnLaunched(LaunchActivatedEventArgs e) => window = new StandardWindow(args);
}
