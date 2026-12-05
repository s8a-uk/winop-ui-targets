package winop.targets;

import java.util.function.BooleanSupplier;

/**
 * Decides when a target is ready (PROTOCOL.md Duties): the window visible at --x --y with its client area 420x560 at
 * 96 DPI (scaled to its monitor's DPI), and the toolkit's own layout caught up with that size. Call ready() on every
 * tick once the window is shown and no longer kept from activating; until it answers true, write nothing. A tick that
 * finds the window elsewhere places it again. Ready after two ticks in a row find it in place, or after 50 ticks (5 s)
 * whatever happened (the tests then see where it is); from then on it stays ready.
 */
public final class Settle {
    public static final int WIDTH = 420, HEIGHT = 560;

    private final long hwnd;
    private final int x, y;
    private final BooleanSupplier laidOut;
    private int ticks, stable;
    private boolean ready;

    /** laidOut: whether the toolkit's view of the window matches its client size (state and rects describe it) */
    public Settle(long hwnd, int x, int y, BooleanSupplier laidOut) {
        this.hwnd = hwnd;
        this.x = x;
        this.y = y;
        this.laidOut = laidOut;
    }

    public boolean ready() {
        if (ready) return true;
        if (Win32.isPlaced(hwnd, x, y, WIDTH, HEIGHT)) {
            if (laidOut.getAsBoolean()) stable++;
            else stable = 0;
        } else {
            stable = 0;
            if (Win32.isVisible(hwnd)) Win32.place(hwnd, x, y, WIDTH, HEIGHT);
        }
        ready = stable >= 2 || ++ticks >= 50;
        return ready;
    }
}
