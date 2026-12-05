package winop.targets;

import static java.lang.foreign.ValueLayout.ADDRESS;
import static java.lang.foreign.ValueLayout.JAVA_INT;
import static java.lang.foreign.ValueLayout.JAVA_LONG;

import java.lang.foreign.Arena;
import java.lang.foreign.FunctionDescriptor;
import java.lang.foreign.Linker;
import java.lang.foreign.MemoryLayout;
import java.lang.foreign.MemorySegment;
import java.lang.foreign.SymbolLookup;
import java.lang.invoke.MethodHandle;
import java.lang.invoke.MethodHandles;
import java.lang.invoke.MethodType;
import java.nio.charset.StandardCharsets;

/**
 * The Win32 calls the Java targets need (Java has no API for the native window), through the FFM API
 * (java.lang.foreign). Handles (HWND, HMONITOR, HHOOK) are longs. Needs --enable-native-access=ALL-UNNAMED.
 */
@SuppressWarnings("restricted") // native access is the point; the launcher enables it
public final class Win32 {
    private Win32() {}

    private static final Linker LINKER = Linker.nativeLinker();
    private static final SymbolLookup USER32 = SymbolLookup.libraryLookup("user32", Arena.global());
    private static final SymbolLookup KERNEL32 = SymbolLookup.libraryLookup("kernel32", Arena.global());
    private static final SymbolLookup SHCORE = SymbolLookup.libraryLookup("shcore", Arena.global());

    private static final int SWP_NOSIZE = 0x1, SWP_NOMOVE = 0x2, SWP_NOZORDER = 0x4, SWP_NOACTIVATE = 0x10;
    private static final int GWL_STYLE = -16, GWL_EXSTYLE = -20;
    private static final int WH_CBT = 5, HCBT_ACTIVATE = 5;

    private static MethodHandle fn(SymbolLookup lib, String name, MemoryLayout result, MemoryLayout... args) {
        var address = lib.find(name).orElseThrow(() -> new UnsatisfiedLinkError(name));
        return LINKER.downcallHandle(address, FunctionDescriptor.of(result, args));
    }

    private static final MethodHandle SetProcessDpiAwarenessContext = fn(USER32, "SetProcessDpiAwarenessContext", JAVA_INT, JAVA_LONG);
    private static final MethodHandle FindWindowExW = fn(USER32, "FindWindowExW", JAVA_LONG, JAVA_LONG, JAVA_LONG, ADDRESS, ADDRESS);
    private static final MethodHandle GetWindowThreadProcessId = fn(USER32, "GetWindowThreadProcessId", JAVA_INT, JAVA_LONG, ADDRESS);
    private static final MethodHandle SetWindowPos = fn(USER32, "SetWindowPos", JAVA_INT,
            JAVA_LONG, JAVA_LONG, JAVA_INT, JAVA_INT, JAVA_INT, JAVA_INT, JAVA_INT);
    private static final MethodHandle GetWindowLongPtrW = fn(USER32, "GetWindowLongPtrW", JAVA_LONG, JAVA_LONG, JAVA_INT);
    private static final MethodHandle AdjustWindowRectExForDpi = fn(USER32, "AdjustWindowRectExForDpi", JAVA_INT,
            ADDRESS, JAVA_INT, JAVA_INT, JAVA_INT, JAVA_INT);
    private static final MethodHandle MonitorFromWindow = fn(USER32, "MonitorFromWindow", JAVA_LONG, JAVA_LONG, JAVA_INT);
    private static final MethodHandle GetDpiForMonitor = fn(SHCORE, "GetDpiForMonitor", JAVA_INT, JAVA_LONG, JAVA_INT, ADDRESS, ADDRESS);
    private static final MethodHandle ClientToScreen = fn(USER32, "ClientToScreen", JAVA_INT, JAVA_LONG, ADDRESS);
    private static final MethodHandle IsWindowVisible = fn(USER32, "IsWindowVisible", JAVA_INT, JAVA_LONG);
    private static final MethodHandle GetWindowRect = fn(USER32, "GetWindowRect", JAVA_INT, JAVA_LONG, ADDRESS);
    private static final MethodHandle GetClientRect = fn(USER32, "GetClientRect", JAVA_INT, JAVA_LONG, ADDRESS);
    private static final MethodHandle GetForegroundWindow = fn(USER32, "GetForegroundWindow", JAVA_LONG);
    private static final MethodHandle SetWindowsHookExW = fn(USER32, "SetWindowsHookExW", JAVA_LONG, JAVA_INT, ADDRESS, JAVA_LONG, JAVA_INT);
    private static final MethodHandle UnhookWindowsHookEx = fn(USER32, "UnhookWindowsHookEx", JAVA_INT, JAVA_LONG);
    private static final MethodHandle CallNextHookEx = fn(USER32, "CallNextHookEx", JAVA_LONG, JAVA_LONG, JAVA_INT, JAVA_LONG, JAVA_LONG);
    private static final MethodHandle GetCurrentThreadId = fn(KERNEL32, "GetCurrentThreadId", JAVA_INT);

    // The CBT hook procedure (see blockActivation); it lives as long as the process
    private static final MemorySegment CBT_PROC;
    static {
        try {
            var proc = MethodHandles.lookup().findStatic(Win32.class, "cbtProc",
                    MethodType.methodType(long.class, int.class, long.class, long.class));
            CBT_PROC = LINKER.upcallStub(proc, FunctionDescriptor.of(JAVA_LONG, JAVA_INT, JAVA_LONG, JAVA_LONG), Arena.global());
        } catch (ReflectiveOperationException e) {
            throw new ExceptionInInitializerError(e);
        }
    }

    private static RuntimeException fail(Throwable t) {
        return t instanceof RuntimeException r ? r : new IllegalStateException(t);
    }

    /**
     * PerMonitorV2 for the process. Call first thing in main, before AWT or JavaFX starts: their own (older) awareness
     * calls then fail harmlessly. The jpackage launcher's manifest may already declare it; then this call fails harmlessly.
     */
    public static void usePerMonitorV2() {
        try {
            int ignored = (int) SetProcessDpiAwarenessContext.invokeExact(-4L); // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    /** The top-level window of this process with this title (hidden windows too), or 0 */
    public static long findOwnWindow(String title) {
        try (var arena = Arena.ofConfined()) {
            var text = arena.allocateFrom(title, StandardCharsets.UTF_16LE);
            var owner = arena.allocate(JAVA_INT);
            long self = ProcessHandle.current().pid();
            for (long h = (long) FindWindowExW.invokeExact(0L, 0L, MemorySegment.NULL, text); h != 0;
                 h = (long) FindWindowExW.invokeExact(0L, h, MemorySegment.NULL, text)) {
                int ignored = (int) GetWindowThreadProcessId.invokeExact(h, owner);
                if (Integer.toUnsignedLong(owner.get(JAVA_INT, 0)) == self) return h;
            }
            return 0;
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    /** The thread that owns the window (whose message queue gets its activation) */
    public static int windowThread(long hwnd) {
        try {
            return (int) GetWindowThreadProcessId.invokeExact(hwnd, MemorySegment.NULL);
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    public static int currentThreadId() {
        try {
            return (int) GetCurrentThreadId.invokeExact();
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    /** Effective DPI of the monitor that holds (most of) the window; works for a hidden window too */
    public static int dpi(long hwnd) {
        try (var arena = Arena.ofConfined()) {
            long monitor = (long) MonitorFromWindow.invokeExact(hwnd, 2); // MONITOR_DEFAULTTONEAREST
            var x = arena.allocate(JAVA_INT);
            var y = arena.allocate(JAVA_INT);
            int hr = (int) GetDpiForMonitor.invokeExact(monitor, 0, x, y); // MDT_EFFECTIVE_DPI
            return hr == 0 && x.get(JAVA_INT, 0) > 0 ? x.get(JAVA_INT, 0) : 96;
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    /**
     * Moves the window's top-left corner to (x, y) physical px, then sizes it so that its client area is width x height
     * at 96 DPI, scaled to the DPI of the monitor it is now on. Never activates and keeps the z-order.
     */
    public static void place(long hwnd, int x, int y, int width, int height) {
        try {
            int ignored = (int) SetWindowPos.invokeExact(hwnd, 0L, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
        } catch (Throwable t) {
            throw fail(t);
        }
        fit(hwnd, width, height);
    }

    /** 96-DPI px at this DPI, rounded half away from zero (MulDiv(v, dpi, 96)) */
    public static int scale(int v, int dpi) {
        return Json.round(v * dpi / 96.0);
    }

    /** Sizes the window so that its client area is width x height at 96 DPI, scaled to its monitor's DPI */
    public static void fit(long hwnd, int width, int height) {
        int dpi = dpi(hwnd);
        try (var arena = Arena.ofConfined()) {
            var r = arena.allocate(JAVA_INT, 4); // RECT left, top, right, bottom
            r.setAtIndex(JAVA_INT, 2, scale(width, dpi));
            r.setAtIndex(JAVA_INT, 3, scale(height, dpi));
            int style = (int) (long) GetWindowLongPtrW.invokeExact(hwnd, GWL_STYLE);
            int exStyle = (int) (long) GetWindowLongPtrW.invokeExact(hwnd, GWL_EXSTYLE);
            int ok = (int) AdjustWindowRectExForDpi.invokeExact(r, style, 0, exStyle, dpi);
            int w = r.getAtIndex(JAVA_INT, 2) - r.getAtIndex(JAVA_INT, 0), h = r.getAtIndex(JAVA_INT, 3) - r.getAtIndex(JAVA_INT, 1);
            ok = (int) SetWindowPos.invokeExact(hwnd, 0L, 0, 0, w, h, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    /** Screen position of the client area's top-left corner, physical px */
    public static int[] clientOrigin(long hwnd) {
        try (var arena = Arena.ofConfined()) {
            var p = arena.allocate(JAVA_INT, 2); // POINT x, y = 0, 0
            int ignored = (int) ClientToScreen.invokeExact(hwnd, p);
            return new int[] { p.getAtIndex(JAVA_INT, 0), p.getAtIndex(JAVA_INT, 1) };
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    /**
     * Whether the window is visible with its top-left corner at (x, y) physical px and its client area width x height
     * at 96 DPI scaled to its monitor's DPI: where place puts it
     */
    public static boolean isPlaced(long hwnd, int x, int y, int width, int height) {
        if (!isVisible(hwnd)) return false;
        int dpi = dpi(hwnd);
        try (var arena = Arena.ofConfined()) {
            var w = arena.allocate(JAVA_INT, 4);
            var c = arena.allocate(JAVA_INT, 4);
            if ((int) GetWindowRect.invokeExact(hwnd, w) == 0 || (int) GetClientRect.invokeExact(hwnd, c) == 0) return false;
            return w.getAtIndex(JAVA_INT, 0) == x && w.getAtIndex(JAVA_INT, 1) == y
                    && c.getAtIndex(JAVA_INT, 2) == scale(width, dpi) && c.getAtIndex(JAVA_INT, 3) == scale(height, dpi);
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    /** Whether the window is the active (foreground) window */
    public static boolean isForeground(long hwnd) {
        try {
            return hwnd != 0 && (long) GetForegroundWindow.invokeExact() == hwnd;
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    public static boolean isVisible(long hwnd) {
        try {
            return (int) IsWindowVisible.invokeExact(hwnd) != 0;
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    /**
     * Installs a thread-local WH_CBT hook on the given thread of this process that refuses every activation
     * (HCBT_ACTIVATE returns nonzero), so whatever the toolkit does while showing its window (ShowWindow(SW_SHOW),
     * SetForegroundWindow, SetFocus) cannot activate it. Remove it with unhook once the window is shown, so that a click
     * can activate the window. Returns the hook handle.
     */
    public static long blockActivation(int threadId) {
        try {
            long hook = (long) SetWindowsHookExW.invokeExact(WH_CBT, CBT_PROC, 0L, threadId);
            if (hook == 0) throw new IllegalStateException("SetWindowsHookEx(WH_CBT) failed");
            return hook;
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    public static void unhook(long hook) {
        try {
            int ignored = (int) UnhookWindowsHookEx.invokeExact(hook);
        } catch (Throwable t) {
            throw fail(t);
        }
    }

    // Runs on the hooked thread. Must not throw: an exception in an upcall ends the JVM
    private static long cbtProc(int code, long wParam, long lParam) {
        if (code == HCBT_ACTIVATE) return 1;
        try {
            return (long) CallNextHookEx.invokeExact(0L, code, wParam, lParam);
        } catch (Throwable t) {
            return 0;
        }
    }
}
