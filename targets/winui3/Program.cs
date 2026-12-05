using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace WinOp.Targets;

// Replaces the XAML-generated Main (DISABLE_XAML_GENERATED_MAIN) so that the arguments are checked before the app starts
static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        var a = TargetArgs.Parse(args); // a usage error exits with code 2 here, before any window
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(p =>
        {
            SynchronizationContext.SetSynchronizationContext(new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread()));
            new App(a);
        });
    }
}
