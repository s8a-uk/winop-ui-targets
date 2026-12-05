package winop.targets.swt;

import java.util.LinkedHashMap;
import java.util.Map;
import org.eclipse.swt.SWT;
import org.eclipse.swt.internal.win32.OS;
import org.eclipse.swt.internal.win32.RECT;
import org.eclipse.swt.widgets.Button;
import org.eclipse.swt.widgets.Control;
import org.eclipse.swt.widgets.Display;
import org.eclipse.swt.widgets.Label;
import org.eclipse.swt.widgets.List;
import org.eclipse.swt.widgets.Scale;
import org.eclipse.swt.widgets.Shell;
import org.eclipse.swt.widgets.Text;
import winop.targets.Json;
import winop.targets.Settle;
import winop.targets.StateFile;
import winop.targets.TargetArgs;
import winop.targets.Win32;

/**
 * The standard screen (protocol 1: PROTOCOL.md) in SWT. Command line: --state <path> --x <px> --y <px>.
 * SWT's controls are native Win32 controls (EDIT, BUTTON, STATIC, LISTBOX, msctls_trackbar32): UIA sees them through
 * its Win32 proxies. A proxied control's AutomationId is its control ID, which SWT sets to the HWND; this target sets
 * the IDs of the six standard controls to 1001-1006 instead, like the Win32 target (target.json "ids"). Each field's
 * UIA Name is the label created just before it (the proxies' labeled-by rule), the button's and counter's their text.
 */
public final class SwtTarget {
    static final String TITLE = "WinOp Test Target - SWT";
    static final int GWLP_ID = -12, TBM_GETTHUMBRECT = 0x0400 + 25;

    public static void main(String[] args) {
        var a = TargetArgs.parseOrExit(args); // a usage error ends here with exit code 2, before any window
        Win32.usePerMonitorV2(); // before SWT's Display, which then keeps (and uses) PerMonitorV2
        new SwtTarget(a).run();
        System.exit(0);
    }

    final Map<String, String> args;
    final StateFile file;
    final Display display = new Display();
    final Shell shell = new Shell(display, SWT.SHELL_TRIM);
    final long hwnd = shell.handle;
    // Standard name -> control
    final Map<String, Control> parts = new LinkedHashMap<>();
    Text single, multi;
    Label counter;
    List list;
    Scale slider;
    int count;

    SwtTarget(Map<String, String> args) {
        this.args = args;
        file = new StateFile(args.get("state"), "swt");
    }

    void run() {
        int x = Integer.parseInt(args.get("x")), y = Integer.parseInt(args.get("y"));
        shell.setText(TITLE);
        // On its monitor before the controls exist, so that SWT creates them at that monitor's zoom
        Win32.place(hwnd, x, y, Settle.WIDTH, Settle.HEIGHT);

        // Same geometry as the WinForms target, in 96-DPI px (SWT's points: it scales them to the monitor's DPI); each
        // label is created just before its field, and the creation order is the z-order and the tab order
        label("Single line", 10, 10, 200, 20);
        single = part("singleLine", 1001, new Text(shell, SWT.SINGLE | SWT.BORDER), 10, 30, 400, 24);
        label("Multi line", 10, 64, 200, 20);
        multi = part("multiLine", 1002, new Text(shell, SWT.MULTI | SWT.WRAP | SWT.V_SCROLL | SWT.BORDER), 10, 84, 400, 72);
        // Enter is a newline (a multi-line Text's default); Tab and Shift+Tab move the focus instead of inserting a tab
        multi.addTraverseListener(e -> {
            if (e.detail == SWT.TRAVERSE_TAB_NEXT || e.detail == SWT.TRAVERSE_TAB_PREVIOUS) e.doit = true;
        });
        var button = part("incrementButton", 1003, new Button(shell, SWT.PUSH), 10, 166, 120, 30);
        button.setText("Increment");
        counter = part("counterLabel", 1004, new Label(shell, SWT.NONE), 10, 206, 200, 20);
        counter.setText("Count: 0");
        button.addListener(SWT.Selection, e -> counter.setText("Count: " + ++count));
        label("Items", 10, 236, 200, 20);
        list = part("itemList", 1005, new List(shell, SWT.SINGLE | SWT.V_SCROLL | SWT.BORDER), 10, 256, 400, 140);
        for (int i = 1; i <= 200; i++) list.add(String.format("Item %03d", i));
        label("Value", 10, 406, 200, 20);
        slider = part("slider", 1006, new Scale(shell, SWT.HORIZONTAL), 10, 426, 400, 45);
        slider.setMinimum(0);
        slider.setMaximum(100);
        slider.setSelection(0);
        slider.setIncrement(1);
        slider.setPageIncrement(10);
        // WM_CLOSE closes (disposes) the shell; the loop below ends and so does the process

        // SWT shows a shell with SW_SHOW (Shell.open also brings it to the front and sets the focus), which activates it.
        // The window lives on this thread: refuse every activation here while it is shown; a click activates it later
        long hook = Win32.blockActivation(Win32.currentThreadId());
        try {
            shell.setVisible(true);
        } catch (RuntimeException e) {
            Win32.unhook(hook);
            throw e;
        }
        // Written from the first tick that finds the window in place; the controls are native windows, so their rects
        // are read from Win32 and always describe what is shown
        var settle = new Settle(hwnd, x, y, () -> true);
        display.timerExec(300, () -> {
            Win32.unhook(hook);
            Win32.place(hwnd, x, y, Settle.WIDTH, Settle.HEIGHT); // again, in case showing (or a DPI change) moved or resized it
            display.timerExec(100, new Runnable() {
                @Override
                public void run() {
                    if (shell.isDisposed()) return;
                    if (settle.ready()) write();
                    display.timerExec(100, this);
                }
            });
        });
        while (!shell.isDisposed()) {
            if (!display.readAndDispatch()) display.sleep();
        }
        display.dispose();
    }

    void label(String text, int x, int y, int w, int h) {
        var l = new Label(shell, SWT.NONE);
        l.setText(text);
        l.setBounds(x, y, w, h);
    }

    <T extends Control> T part(String name, int id, T c, int x, int y, int w, int h) {
        parts.put(name, c);
        c.setBounds(x, y, w, h);
        long ignored = OS.SetWindowLongPtr(c.handle, GWLP_ID, id); // SWT never reads it back (it sets it to the HWND)
        return c;
    }

    void write() {
        if (shell.isDisposed() || !Win32.isVisible(hwnd)) return;
        // GetFocus: null while another thread (application) has the focus; the foreground check makes it explicit
        Control owner = Win32.isForeground(hwnd) ? display.getFocusControl() : null;
        String focused = "";
        for (var e : parts.entrySet()) {
            if (e.getValue() == owner) focused = e.getKey();
        }
        var state = new Json()
                .put("singleLine", single.getText())
                .put("multiLine", StateFile.lines(multi.getText()))
                .put("counter", count)
                .put("listTop", Math.max(0, list.getTopIndex()))
                .put("slider", slider.getSelection())
                .put("focused", focused);
        file.update(hwnd, state, rects());
    }

    // The controls are real windows: their window rects are physical screen px (this thread is PerMonitorV2)
    Json rects() {
        var r = new Json();
        var rect = new RECT();
        for (var e : parts.entrySet()) {
            OS.GetWindowRect(e.getValue().handle, rect);
            r.rect(e.getKey(), rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top);
        }
        // The trackbar's thumb, in its client coordinates
        var thumb = new RECT();
        OS.SendMessage(slider.handle, TBM_GETTHUMBRECT, 0, thumb);
        if (thumb.right > thumb.left) {
            OS.MapWindowPoints(slider.handle, 0, thumb, 2);
            r.rect("sliderThumb", thumb.left, thumb.top, thumb.right - thumb.left, thumb.bottom - thumb.top);
        }
        return r;
    }
}
