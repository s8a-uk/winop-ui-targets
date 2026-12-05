# tkinter (Tk 9.0) standard screen (protocol: PROTOCOL.md). TkinterTarget.exe --state <path> --x <px> --y <px>
# Packaged by build.ps1 with PyInstaller (--onedir --windowed). Win32 calls go through ctypes.
#
# DPI: SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2) is called first thing, before tkinter is imported, so it
# also holds for `python main.py`; Tk itself never sets an awareness. Tk then works in physical px throughout
# (winfo_rootx/width are physical), and its fonts and paddings are set here in px for the window's monitor DPI.
# Tk does not react to WM_DPICHANGED, so Tick() re-lays out when GetDpiForWindow changes.
#
# No activation: Tk maps a toplevel with ShowWindow(SW_SHOWNORMAL) and may SetFocus/SetForegroundWindow, which would
# activate it. Until the window has settled a thread-local WH_CBT hook refuses HCBT_ACTIVATE, so Tk maps it normally
# (its wm state stays "normal") but nothing activates it; the hook is then removed and a click activates it as usual.
import ctypes
import json
import math
import os
import sys
from ctypes import wintypes

user32 = ctypes.WinDLL("user32", use_last_error=True)
shcore = ctypes.WinDLL("shcore")
kernel32 = ctypes.WinDLL("kernel32")

user32.SetProcessDpiAwarenessContext.argtypes = [ctypes.c_void_p]
user32.SetProcessDpiAwarenessContext.restype = wintypes.BOOL
user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))  # DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2

import tkinter as tk  # noqa: E402 (after the DPI awareness)
import tkinter.font as tkfont  # noqa: E402
from tkinter import ttk  # noqa: E402

LRESULT = ctypes.c_ssize_t
HOOKPROC = ctypes.WINFUNCTYPE(LRESULT, ctypes.c_int, wintypes.WPARAM, wintypes.LPARAM)
user32.SetWindowsHookExW.argtypes = [ctypes.c_int, HOOKPROC, wintypes.HINSTANCE, wintypes.DWORD]
user32.SetWindowsHookExW.restype = wintypes.HHOOK
user32.CallNextHookEx.argtypes = [wintypes.HHOOK, ctypes.c_int, wintypes.WPARAM, wintypes.LPARAM]
user32.CallNextHookEx.restype = LRESULT
user32.UnhookWindowsHookEx.argtypes = [wintypes.HHOOK]
user32.MonitorFromPoint.argtypes = [wintypes.POINT, wintypes.DWORD]
user32.MonitorFromPoint.restype = wintypes.HMONITOR
shcore.GetDpiForMonitor.argtypes = [wintypes.HMONITOR, ctypes.c_int, ctypes.POINTER(wintypes.UINT),
                                    ctypes.POINTER(wintypes.UINT)]
user32.GetDpiForWindow.argtypes = [wintypes.HWND]
user32.GetDpiForWindow.restype = wintypes.UINT
user32.GetAncestor.argtypes = [wintypes.HWND, wintypes.UINT]
user32.GetAncestor.restype = wintypes.HWND
user32.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
user32.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
user32.SetWindowPos.argtypes = [wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                                ctypes.c_int, wintypes.UINT]
user32.GetForegroundWindow.restype = wintypes.HWND
kernel32.GetCurrentThreadId.restype = wintypes.DWORD

WH_CBT, HCBT_ACTIVATE, GA_ROOT = 5, 5, 2
SWP_NOSIZE, SWP_NOMOVE, SWP_NOZORDER, SWP_NOACTIVATE = 0x1, 0x2, 0x4, 0x10

NAMES = ("singleLine", "multiLine", "incrementButton", "counterLabel", "itemList", "slider")


def lround(v):
    # Half away from zero, like C's lround and MulDiv (Python's round() rounds half to even: round(2.5) == 2)
    return int(math.floor(abs(v) + 0.5)) * (-1 if v < 0 else 1)


def parse_args(argv):
    # Every argument is a "--name value" pair; on a usage error: the usage line to stderr (None in the windowed
    # PyInstaller build) and exit code 2, before Tk creates any window
    args = {}
    for i in range(1, len(argv) - 1, 2):
        args[argv[i].lstrip("-")] = argv[i + 1]
    try:
        if len(argv) % 2 == 0:  # argv[0] is the program: the last name has no value
            raise ValueError
        return args["state"], int(args["x"]), int(args["y"])
    except (KeyError, ValueError):
        if sys.stderr:
            print("usage: --state <path> --x <px> --y <px> [--name value ...]", file=sys.stderr)
        sys.exit(2)


class Target:
    def __init__(self, state_path, x, y):
        self.state_path, self.tx, self.ty = state_path, x, y
        self.counter = 0
        self.seq = 0
        self.last_body = None
        self.ready = False
        self.hwnd = 0
        self.settle_ticks = self.stable_ticks = 0
        self.thumb_cache = (None, None)

        # Refuse activation of this thread's windows until settled (see the header)
        self.hook_proc = HOOKPROC(self.cbt)  # kept referenced while the hook is installed
        self.hook = user32.SetWindowsHookExW(WH_CBT, self.hook_proc, None, kernel32.GetCurrentThreadId())

        # DPI of the monitor at --x --y: the window is created there
        mon = user32.MonitorFromPoint(wintypes.POINT(x, y), 2)  # MONITOR_DEFAULTTONEAREST
        dx, dy = wintypes.UINT(96), wintypes.UINT(96)
        if shcore.GetDpiForMonitor(mon, 0, ctypes.byref(dx), ctypes.byref(dy)) != 0:  # MDT_EFFECTIVE_DPI
            dx.value = 96
        self.dpi = dx.value or 96

        self.root = root = tk.Tk(className="TkinterTarget")
        root.title("WinOp Test Target - Tkinter")
        root.protocol("WM_DELETE_WINDOW", root.destroy)  # WM_CLOSE: mainloop returns and the process ends
        self.build()
        self.layout(self.dpi)
        s = self.dpi / 96
        root.geometry(f"{lround(420 * s)}x{lround(560 * s)}+{x}+{y}")  # client size; position of the outer frame
        self.entry.focus_set()  # remembered by Tk and given on the first activation, as the Win32 target does
        root.after(100, self.tick)

    def cbt(self, code, wparam, lparam):
        if code == HCBT_ACTIVATE and self.hook:
            return 1  # prevents the activation
        return user32.CallNextHookEx(self.hook, code, wparam, lparam)

    def unhook(self):
        if self.hook:
            h, self.hook = self.hook, None
            user32.UnhookWindowsHookEx(h)

    def build(self):
        root = self.root
        self.fonts = [tkfont.nametofont(n) for n in tkfont.names(root) if n.startswith("Tk")]
        frame = self.frame = ttk.Frame(root)
        frame.pack(fill="both", expand=True)

        # Created top to bottom: Tk's tab order is the stacking (creation) order
        self.captions = [ttk.Label(frame, text=t) for t in ("Single line",)]
        self.entry = ttk.Entry(frame)

        self.captions.append(ttk.Label(frame, text="Multi line"))
        multi = tk.Frame(frame, borderwidth=1, relief="solid", highlightthickness=0)  # ttk has no multi-line text
        self.text = tk.Text(multi, height=4, wrap="word", borderwidth=0, highlightthickness=0, font="TkTextFont",
                            undo=True)
        text_sb = ttk.Scrollbar(multi, orient="vertical", command=self.text.yview, takefocus=0)
        self.text.configure(yscrollcommand=text_sb.set)
        text_sb.pack(side="right", fill="y")
        self.text.pack(side="left", fill="both", expand=True)
        # Enter inserts a newline (the class binding); Tab and Shift+Tab move the focus instead of inserting a tab
        self.text.bind("<Tab>", lambda e: self.move_focus(e.widget.tk_focusNext()))
        self.text.bind("<Shift-Tab>", lambda e: self.move_focus(e.widget.tk_focusPrev()))

        self.button = ttk.Button(frame, text="Increment", command=self.increment)
        self.count = ttk.Label(frame, text="Count: 0")

        self.captions.append(ttk.Label(frame, text="Items"))
        items = tk.Frame(frame, borderwidth=1, relief="solid", highlightthickness=0)  # ttk has no list box
        self.listbox = tk.Listbox(items, height=8, borderwidth=0, highlightthickness=0, exportselection=False,
                                  activestyle="dotbox")
        list_sb = ttk.Scrollbar(items, orient="vertical", command=self.listbox.yview, takefocus=0)
        self.listbox.configure(yscrollcommand=list_sb.set)
        list_sb.pack(side="right", fill="y")
        self.listbox.pack(side="left", fill="both", expand=True)
        self.listbox.insert("end", *(f"Item {i:03d}" for i in range(1, 201)))

        self.captions.append(ttk.Label(frame, text="Value"))
        self.scale = ttk.Scale(frame, orient="horizontal", from_=0, to=100, value=0, command=self.snap)

        self.parts = [self.entry, multi, self.button, self.count, items, self.scale]
        caption_of = {0: self.captions[0], 1: self.captions[1], 4: self.captions[2], 5: self.captions[3]}
        self.order = []
        for i, part in enumerate(self.parts):
            if i in caption_of:
                self.order.append((caption_of[i], "caption"))
            self.order.append((part, NAMES[i]))

    # PROTOCOL.md Layout: x, y, w, h in 96-DPI client px, in self.order order
    BOXES = {
        "caption": [(10, 10, 200, 20), (10, 64, 200, 20), (10, 236, 200, 20), (10, 406, 200, 20)],
        "singleLine": (10, 30, 400, 24), "multiLine": (10, 84, 400, 72), "incrementButton": (10, 166, 120, 30),
        "counterLabel": (10, 206, 200, 20), "itemList": (10, 256, 400, 140), "slider": (10, 426, 400, 45),
    }

    def layout(self, dpi):
        # Fonts in px (9 pt Segoe UI at 96 DPI); every caption and part placed at its layout box scaled to the DPI
        self.dpi = dpi
        s = dpi / 96
        self.root.tk.call("tk", "scaling", dpi / 72)
        for f in self.fonts:
            f.configure(family="Segoe UI", size=-lround(12 * s))
        p = lambda v: lround(v * s)  # noqa: E731
        self.listbox.pack_configure(padx=(p(2), 0))
        self.text.configure(padx=p(2), pady=p(1))
        captions = iter(self.BOXES["caption"])
        for w, kind in self.order:
            x, y, bw, bh = next(captions) if kind == "caption" else self.BOXES[kind]
            # place's x/y/width/height: left and right edges rounded independently, as the other targets do
            w.place(x=p(x), y=p(y), width=p(x + bw) - p(x), height=p(y + bh) - p(y))

    def move_focus(self, w):
        if w is not None:
            w.focus_set()
        return "break"

    def increment(self):
        self.counter += 1
        self.count.configure(text=f"Count: {self.counter}")

    def snap(self, value):
        # ttk.Scale is continuous: dragging is snapped to whole values (keys already move by 1 and 10)
        v = float(value)
        if v != lround(v):
            self.scale.set(lround(v))

    def focused(self):
        # Standard name of the focused part, "" when the window is not the active (foreground) one
        if not self.hwnd or user32.GetForegroundWindow() != self.hwnd:
            return ""
        path = str(self.root.tk.call("focus"))
        for i, part in enumerate(self.parts):
            p = str(part)
            if path == p or path.startswith(p + "."):
                return NAMES[i]
        return ""

    def rect(self, w):
        return [w.winfo_rootx(), w.winfo_rooty(), w.winfo_width(), w.winfo_height()]

    def slider_thumb(self):
        # The thumb's extent, found with `identify` (element names end in "slider") around `coords` (its centre)
        sc = self.scale
        key = (sc.get(), sc.winfo_width(), sc.winfo_height())
        if self.thumb_cache[0] == key:
            thumb = self.thumb_cache[1]
        else:
            thumb = None
            cx, cy = (lround(float(v)) for v in sc.tk.splitlist(sc.tk.call(str(sc), "coords")))
            hit = lambda x, y: str(sc.identify(x, y)).endswith("slider")  # noqa: E731
            if hit(cx, cy):
                l, r, t, b = cx, cx, cy, cy
                while l > 0 and hit(l - 1, cy):
                    l -= 1
                while r < key[1] - 1 and hit(r + 1, cy):
                    r += 1
                while t > 0 and hit(cx, t - 1):
                    t -= 1
                while b < key[2] - 1 and hit(cx, b + 1):
                    b += 1
                thumb = (l, t, r - l + 1, b - t + 1)
            self.thumb_cache = (key, thumb)
        if thumb is None:
            return None
        return [sc.winfo_rootx() + thumb[0], sc.winfo_rooty() + thumb[1], thumb[2], thumb[3]]

    def settle(self):
        # Each tick until ready: the window's top-left at --x --y and its client area 420x560 scaled to the window's
        # DPI. Ready once two ticks in a row need no change, or after 5 s whatever happened
        wr, cr = wintypes.RECT(), wintypes.RECT()
        user32.GetWindowRect(self.hwnd, ctypes.byref(wr))
        user32.GetClientRect(self.hwnd, ctypes.byref(cr))
        cw, ch = lround(420 * self.dpi / 96), lround(560 * self.dpi / 96)
        if (wr.left, wr.top, cr.right, cr.bottom) != (self.tx, self.ty, cw, ch):
            fw, fh = (wr.right - wr.left) - cr.right, (wr.bottom - wr.top) - cr.bottom
            user32.SetWindowPos(self.hwnd, None, self.tx, self.ty, cw + fw, ch + fh, SWP_NOZORDER | SWP_NOACTIVATE)
            self.stable_ticks = 0
        else:
            self.stable_ticks += 1
        self.settle_ticks += 1
        if self.stable_ticks >= 2 or self.settle_ticks >= 50:
            self.unhook()
            self.ready = True

    def follow_dpi(self):
        # On a monitor with another DPI: re-lay out and keep the client area 420x560 at 96 DPI (while settling,
        # settle() sizes the window)
        dpi = user32.GetDpiForWindow(self.hwnd) or 96
        if dpi == self.dpi:
            return
        self.layout(dpi)
        if not self.ready:
            return
        wr, cr = wintypes.RECT(), wintypes.RECT()
        user32.GetWindowRect(self.hwnd, ctypes.byref(wr))
        user32.GetClientRect(self.hwnd, ctypes.byref(cr))
        fw, fh = (wr.right - wr.left) - cr.right, (wr.bottom - wr.top) - cr.bottom
        user32.SetWindowPos(self.hwnd, None, 0, 0, lround(420 * dpi / 96) + fw, lround(560 * dpi / 96) + fh,
                            SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE)

    def tick(self):
        try:
            if self.root.winfo_ismapped():
                # The toplevel's wrapper (class TkTopLevel), parent of the Tk child window winfo_id() names
                self.hwnd = user32.GetAncestor(self.root.winfo_id(), GA_ROOT) or 0
                if self.hwnd:
                    self.follow_dpi()
                    if not self.ready:
                        self.settle()
                    self.write_state()
        finally:
            self.root.after(100, self.tick)

    def write_state(self):
        # Every 100 ms: writes <path>.tmp and renames it over <path> when the body changed
        rects = {NAMES[i]: self.rect(p) for i, p in enumerate(self.parts)}
        thumb = self.slider_thumb()
        if thumb is not None:
            rects["sliderThumb"] = thumb
        body = {
            "ready": self.ready,
            "state": {
                "singleLine": self.entry.get(),
                "multiLine": self.text.get("1.0", "end-1c"),
                "counter": self.counter,
                "listTop": self.listbox.nearest(0),
                "slider": lround(float(self.scale.get())),
                "focused": self.focused(),
            },
            "rects": rects,
        }
        text = json.dumps(body, ensure_ascii=False, separators=(",", ":"))
        if text == self.last_body:
            return
        doc = {"protocol": 1, "target": "tkinter", "pid": os.getpid(), "hwnd": self.hwnd, "seq": self.seq + 1}
        doc.update(body)
        tmp = self.state_path + ".tmp"
        try:
            with open(tmp, "w", encoding="utf-8", newline="") as f:
                f.write(json.dumps(doc, ensure_ascii=False, separators=(",", ":")))
            os.replace(tmp, self.state_path)
        except OSError:
            return  # a failed write or rename (a reader holds the file) is retried on the next tick
        self.last_body = text
        self.seq += 1


def main():
    state_path, x, y = parse_args(sys.argv)
    target = Target(os.path.abspath(state_path), x, y)
    try:
        target.root.mainloop()
    finally:
        target.unhook()
    sys.exit(0)


if __name__ == "__main__":
    main()
