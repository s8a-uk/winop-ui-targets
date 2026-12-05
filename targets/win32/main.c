// Win32 standard screen (protocol: PROTOCOL.md). Win32Target.exe --state <path> --x <px> --y <px> [--class <name>] [--target <name>]
// --class registers the main window under another class (win32-qtclass, win32-chromeclass) and --target names the
// target in the state file (default "win32"). Control IDs 1001-1006 are the AutomationIds (mapped in target.json); the
// layout and the controls are WinopParts (shared/native). Common controls v6 and PerMonitorV2 come from app.manifest
#include "winop_target.h"

#define USAGE "usage: Win32Target.exe --state <path> --x <px> --y <px> [--class <name>] [--target <name>]"

static HWND parts[WINOP_NPARTS], lastFocus;
static HFONT font;
static WinopState state;
static int counter;

static HWND Part(int id) { return GetDlgItem(GetParent(parts[0]), id); }

static void Layout(UINT dpi)
{
    for (int i = 0; i < WINOP_NPARTS; i++)
        MoveWindow(parts[i], MulDiv(WinopParts[i].x, dpi, 96), MulDiv(WinopParts[i].y, dpi, 96), MulDiv(WinopParts[i].w, dpi, 96),
                   MulDiv(WinopParts[i].h, dpi, 96), TRUE);
    HFONT old = font;
    font = CreateFontW(-MulDiv(9, dpi, 72), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"Segoe UI");
    for (int i = 0; i < WINOP_NPARTS; i++) SendMessageW(parts[i], WM_SETFONT, (WPARAM)font, TRUE);
    if (old) DeleteObject(old);
}

// Every 100 ms (and once right after the window is shown at its place and size, so ready is true from the first write)
static void WriteState(HWND w)
{
    if (!IsWindowVisible(w)) return;
    WinopBuf b = { 0 };
    winop_puts(&b, "\"ready\":true,\"state\":{\"singleLine\":");
    winop_put_window_text(&b, Part(WINOP_ID_SINGLE));
    winop_puts(&b, ",\"multiLine\":");
    winop_put_window_text(&b, Part(WINOP_ID_MULTI));
    winop_putf(&b, ",\"counter\":%d,\"listTop\":%d,\"slider\":%d,\"focused\":", counter,
               (int)SendMessageW(Part(WINOP_ID_LIST), LB_GETTOPINDEX, 0, 0), (int)SendMessageW(Part(WINOP_ID_SLIDER), TBM_GETPOS, 0, 0));
    winop_put_str(&b, winop_focused(w));
    winop_puts(&b, "},\"rects\":{");
    for (int id = WINOP_ID_SINGLE; id <= WINOP_ID_SLIDER; id++)
    {
        RECT r;
        GetWindowRect(Part(id), &r);
        winop_put_rect(&b, WinopNames[id - WINOP_ID_SINGLE], r);
        winop_puts(&b, ",");
    }
    RECT t;
    SendMessageW(Part(WINOP_ID_SLIDER), TBM_GETTHUMBRECT, 0, (LPARAM)&t);
    MapWindowPoints(Part(WINOP_ID_SLIDER), NULL, (POINT *)&t, 2);
    winop_put_rect(&b, "sliderThumb", t);
    winop_puts(&b, "}}");
    winop_state_write(&state, w, b.p);
    free(b.p);
}

static LRESULT CALLBACK WndProc(HWND w, UINT msg, WPARAM wp, LPARAM lp)
{
    switch (msg)
    {
    case WM_CREATE:
        for (int i = 0; i < WINOP_NPARTS; i++)
            parts[i] = CreateWindowExW(WinopParts[i].exStyle, WinopParts[i].cls, WinopParts[i].text, WS_CHILD | WS_VISIBLE | WinopParts[i].style,
                                       0, 0, 0, 0, w, (HMENU)(INT_PTR)WinopParts[i].id, ((CREATESTRUCTW *)lp)->hInstance, NULL);
        for (int i = 1; i <= 200; i++)
        {
            wchar_t t[16];
            _snwprintf_s(t, 16, _TRUNCATE, L"Item %03d", i);
            SendMessageW(Part(WINOP_ID_LIST), LB_ADDSTRING, 0, (LPARAM)t);
        }
        SendMessageW(Part(WINOP_ID_SLIDER), TBM_SETRANGE, TRUE, MAKELPARAM(0, 100));
        SendMessageW(Part(WINOP_ID_SLIDER), TBM_SETTICFREQ, 10, 0);
        return 0;
    case WM_DPICHANGED:
    {
        RECT *r = (RECT *)lp;
        SetWindowPos(w, NULL, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
        Layout(HIWORD(wp));
        return 0;
    }
    case WM_ACTIVATE:
        // As a dialog does: keep the focused control across deactivation, the first field on the first activation
        if (LOWORD(wp) == WA_INACTIVE) lastFocus = GetFocus();
        else SetFocus(lastFocus && IsChild(w, lastFocus) ? lastFocus : Part(WINOP_ID_SINGLE));
        return 0;
    case WM_COMMAND:
        if (LOWORD(wp) == WINOP_ID_BUTTON && HIWORD(wp) == BN_CLICKED)
        {
            wchar_t t[32];
            _snwprintf_s(t, 32, _TRUNCATE, L"Count: %d", ++counter);
            SetWindowTextW(Part(WINOP_ID_COUNTER), t);
        }
        return 0;
    case WM_TIMER:
        WriteState(w);
        return 0;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(w, msg, wp, lp);
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, PWSTR cmd, int show)
{
    (void)prev; (void)cmd; (void)show;
    WinopArgs args;
    if (!winop_parse_args(&args, USAGE)) return 2;
    const wchar_t *cls = winop_arg(&args, L"class"), *target = winop_arg(&args, L"target");
    if (!cls) cls = L"WinOpTestTargetWin32";
    winop_state_init(&state, args.state, target ? target : L"win32");

    INITCOMMONCONTROLSEX icc = { sizeof icc, ICC_BAR_CLASSES };
    InitCommonControlsEx(&icc);
    WNDCLASSEXW wc = { 0 };
    wc.cbSize = sizeof wc;
    wc.lpfnWndProc = WndProc;
    wc.hInstance = inst;
    wc.hIcon = LoadIconW(NULL, (LPCWSTR)IDI_APPLICATION);
    wc.hCursor = LoadCursorW(NULL, (LPCWSTR)IDC_ARROW);
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    wc.lpszClassName = cls;
    if (!RegisterClassExW(&wc)) return 3;
    HWND w = CreateWindowExW(0, cls, L"WinOp Test Target - Win32", WS_OVERLAPPEDWINDOW, args.x, args.y, 100, 100, NULL, NULL, inst, NULL);
    if (!w) return 3;

    // Client area 420x560 at 96 DPI, scaled to the DPI of the monitor it was created on
    UINT dpi = GetDpiForWindow(w);
    RECT r = { 0, 0, MulDiv(420, dpi, 96), MulDiv(560, dpi, 96) };
    AdjustWindowRectExForDpi(&r, WS_OVERLAPPEDWINDOW, FALSE, 0, dpi);
    SetWindowPos(w, NULL, 0, 0, r.right - r.left, r.bottom - r.top, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
    Layout(dpi);
    ShowWindow(w, SW_SHOWNOACTIVATE); // the user's typing must not go to a test window
    UpdateWindow(w);
    WriteState(w);
    SetTimer(w, 1, 100, NULL);

    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0)
        if (!IsDialogMessageW(w, &m)) { TranslateMessage(&m); DispatchMessageW(&m); }
    return 0;
}
