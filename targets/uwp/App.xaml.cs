using System;
using System.Collections.Generic;
using System.IO;
using Windows.ApplicationModel.Activation;
using Windows.Foundation;
using Windows.Storage;
using Windows.UI.Core.Preview;
using Windows.UI.ViewManagement;
using Windows.UI.Xaml;

namespace UwpTarget
{
    // Launched by AUMID with the arguments "--state <file name> --x <px> --y <px>" (protocol 1, packaged form).
    // The state file is written in the app's LocalState. --x --y are checked but not used: a UWP app cannot place its window.
    // A usage error ends the app without showing its window: there is no stderr and no exit code to give to an activation
    // (the launcher only learns that no state file comes); the splash screen may already have flashed
    sealed partial class App : Application
    {
        bool closeHooked;

        public App() { InitializeComponent(); }

        protected override void OnLaunched(LaunchActivatedEventArgs e)
        {
            var a = Parse(e.Arguments);
            if (a == null) { Exit(); return; }
            // A new launch of the running app starts over with the new state file
            var screen = new StandardScreen(Path.Combine(ApplicationData.Current.LocalFolder.Path, a["state"]));
            Window.Current.Content = screen;
            Window.Current.Activate();
            var view = ApplicationView.GetForCurrentView();
            view.SetPreferredMinSize(new Size(192, 48));
            // Not ready before the window has this size, unless the system refuses it (e.g. a small screen)
            var size = new Size(420, 560);
            screen.FinalSize = view.TryResizeView(size) ? size : (Size?)null;
            if (!closeHooked)
            {
                // Closing the window would only suspend the app; the test expects the process to end (protocol 1: end the process on WM_CLOSE)
                SystemNavigationManagerPreview.GetForCurrentView().CloseRequested += (s, args) => Exit();
                closeHooked = true;
            }
        }

        // Every argument is a "--name value" pair; values have no spaces. null on a usage error: a name without a value, or
        // --state not a plain file name, or --x --y not integers
        static Dictionary<string, string> Parse(string args)
        {
            var parts = (args ?? "").Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            var d = new Dictionary<string, string>();
            for (var i = 0; i < parts.Length; i += 2)
            {
                if (!parts[i].StartsWith("--") || parts[i].Length == 2 || i + 1 == parts.Length || parts[i + 1].StartsWith("--")) return null;
                d[parts[i].Substring(2)] = parts[i + 1];
            }
            string state, x, y;
            if (!d.TryGetValue("state", out state) || Path.GetFileName(state) != state || state.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 ||
                !d.TryGetValue("x", out x) || !int.TryParse(x, out _) || !d.TryGetValue("y", out y) || !int.TryParse(y, out _))
                return null;
            return d;
        }
    }
}
