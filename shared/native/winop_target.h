// Protocol 1 for the native targets (win32, mfc, gtk). The contract itself (target.json, launch, duties, state file,
// standard screen) is PROTOCOL.md at the repository root: change it there first.
// Header only, C and C++, MSVC and MinGW gcc. In an MFC program include it after the afx headers.
#ifndef WINOP_TARGET_H
#define WINOP_TARGET_H

#include <windows.h>
#include <commctrl.h>
#include <shellapi.h>
#include <errno.h>
#include <limits.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#if defined(_MSC_VER) && !defined(__cplusplus)
#define WINOP_FN static __inline
#else
#define WINOP_FN static inline
#endif

// ---- Standard screen

// The AutomationIds of the parts (mapped in target.json), in the order of WinopNames
enum { WINOP_ID_SINGLE = 1001, WINOP_ID_MULTI, WINOP_ID_BUTTON, WINOP_ID_COUNTER, WINOP_ID_LIST, WINOP_ID_SLIDER };
#define WINOP_NNAMES 6
static const char *const WinopNames[WINOP_NNAMES] = { "singleLine", "multiLine", "incrementButton", "counterLabel", "itemList", "slider" };

// The PROTOCOL.md Layout table (96-DPI client px), top to bottom: each caption (id -1) precedes its part, which is the tab
// order and z-order of the Win32 controls, so UIA names each field after its caption. cls and styles are those of the
// Win32 controls of the win32 and mfc targets; gtk uses the geometry only
typedef struct { int id; const wchar_t *cls, *text; DWORD style, exStyle; int x, y, w, h; } WinopPart;
#define WINOP_NPARTS 10
static const WinopPart WinopParts[WINOP_NPARTS] = {
    { -1, L"STATIC", L"Single line", 0, 0, 10, 10, 200, 20 },
    { WINOP_ID_SINGLE, L"EDIT", L"", WS_TABSTOP | ES_AUTOHSCROLL, WS_EX_CLIENTEDGE, 10, 30, 400, 24 },
    { -1, L"STATIC", L"Multi line", 0, 0, 10, 64, 200, 20 },
    { WINOP_ID_MULTI, L"EDIT", L"", WS_TABSTOP | WS_VSCROLL | ES_MULTILINE | ES_WANTRETURN | ES_AUTOVSCROLL, WS_EX_CLIENTEDGE, 10, 84, 400, 72 },
    { WINOP_ID_BUTTON, L"BUTTON", L"Increment", WS_TABSTOP | BS_PUSHBUTTON, 0, 10, 166, 120, 30 },
    { WINOP_ID_COUNTER, L"STATIC", L"Count: 0", 0, 0, 10, 206, 200, 20 },
    { -1, L"STATIC", L"Items", 0, 0, 10, 236, 200, 20 },
    { WINOP_ID_LIST, L"LISTBOX", NULL, WS_TABSTOP | WS_VSCROLL | LBS_NOTIFY | LBS_NOINTEGRALHEIGHT, WS_EX_CLIENTEDGE, 10, 256, 400, 140 },
    { -1, L"STATIC", L"Value", 0, 0, 10, 406, 200, 20 },
    { WINOP_ID_SLIDER, TRACKBAR_CLASSW, NULL, WS_TABSTOP | TBS_HORZ | TBS_AUTOTICKS, 0, 10, 426, 400, 45 },
};

// The standard name of the part holding the keyboard focus, "" unless top (the target's window) is the active window
WINOP_FN const char *winop_focused(HWND top)
{
    HWND f = GetForegroundWindow() == top ? GetFocus() : NULL;
    int id = f && GetParent(f) == top ? GetDlgCtrlID(f) : 0;
    return id >= WINOP_ID_SINGLE && id <= WINOP_ID_SLIDER ? WinopNames[id - WINOP_ID_SINGLE] : "";
}

// ---- Command line: every argument is a "--name value" pair; unknown names are ignored

typedef struct { int argc; wchar_t **argv; const wchar_t *state; int x, y; } WinopArgs;

// The value of the last --name, or NULL
WINOP_FN const wchar_t *winop_arg(const WinopArgs *a, const wchar_t *name)
{
    const wchar_t *v = NULL;
    for (int i = 1; i + 1 < a->argc; i += 2)
        if (!wcsncmp(a->argv[i], L"--", 2) && !wcscmp(a->argv[i] + 2, name)) v = a->argv[i + 1];
    return v;
}

WINOP_FN int winop_parse_int(const wchar_t *s, int *out)
{
    wchar_t *end;
    if (!s || !*s) return 0;
    errno = 0;
    long v = wcstol(s, &end, 10);
    if (*end || errno || v < INT_MIN || v > INT_MAX) return 0;
    *out = (int)v;
    return 1;
}

// Reads the process command line (kept for the life of the process). Returns 1, or 0 after writing usage (one line) to
// stderr when it is open: the caller then exits with code 2 before it creates any window
WINOP_FN int winop_parse_args(WinopArgs *a, const char *usage)
{
    memset(a, 0, sizeof *a);
    a->argv = CommandLineToArgvW(GetCommandLineW(), &a->argc);
    int ok = a->argv && a->argc % 2 == 1; // the exe, then pairs
    for (int i = 1; ok && i < a->argc; i += 2) ok = !wcsncmp(a->argv[i], L"--", 2);
    if (ok)
    {
        a->state = winop_arg(a, L"state");
        ok = a->state && *a->state && winop_parse_int(winop_arg(a, L"x"), &a->x) && winop_parse_int(winop_arg(a, L"y"), &a->y);
    }
    if (!ok)
    {
        HANDLE h = GetStdHandle(STD_ERROR_HANDLE);
        DWORD done;
        if (h && h != INVALID_HANDLE_VALUE)
        {
            WriteFile(h, usage, (DWORD)strlen(usage), &done, NULL);
            WriteFile(h, "\r\n", 2, &done, NULL);
        }
    }
    return ok;
}

// ---- JSON text (UTF-8)

typedef struct { char *p; size_t n, cap; } WinopBuf;

// Room for len more bytes and the terminator (out of memory ends the process with code 3)
WINOP_FN void winop_reserve(WinopBuf *b, size_t len)
{
    if (b->n + len + 1 <= b->cap) return;
    b->cap = (b->n + len + 1) * 2;
    b->p = (char *)realloc(b->p, b->cap);
    if (!b->p) ExitProcess(3);
}
WINOP_FN void winop_put(WinopBuf *b, const char *s, size_t len)
{
    winop_reserve(b, len);
    memcpy(b->p + b->n, s, len);
    b->n += len;
    b->p[b->n] = 0;
}
WINOP_FN void winop_puts(WinopBuf *b, const char *s) { winop_put(b, s, strlen(s)); }
WINOP_FN void winop_putf(WinopBuf *b, const char *fmt, ...)
{
    va_list a, c;
    va_start(a, fmt);
    va_copy(c, a);
    int len = vsnprintf(NULL, 0, fmt, c);
    va_end(c);
    if (len > 0)
    {
        winop_reserve(b, (size_t)len);
        vsnprintf(b->p + b->n, (size_t)len + 1, fmt, a);
        b->n += (size_t)len;
    }
    va_end(a);
}

// A JSON string from UTF-8 text; \r\n and a lone \r become \n
WINOP_FN void winop_put_str(WinopBuf *b, const char *s)
{
    winop_put(b, "\"", 1);
    for (; *s; s++)
    {
        unsigned char c = (unsigned char)*s;
        if (c == '\r') { if (s[1] == '\n') continue; c = '\n'; }
        if (c == '"' || c == '\\') { char e[2] = { '\\', (char)c }; winop_put(b, e, 2); }
        else if (c == '\n') winop_put(b, "\\n", 2);
        else if (c < 0x20) winop_putf(b, "\\u%04x", c);
        else winop_put(b, (const char *)&c, 1);
    }
    winop_put(b, "\"", 1);
}

// A JSON string from UTF-16 text
WINOP_FN void winop_put_wstr(WinopBuf *b, const wchar_t *s)
{
    int n = WideCharToMultiByte(CP_UTF8, 0, s, -1, NULL, 0, NULL, NULL);
    char *u = (char *)malloc(n > 0 ? (size_t)n : 1);
    if (!u) ExitProcess(3);
    if (n <= 0 || !WideCharToMultiByte(CP_UTF8, 0, s, -1, u, n, NULL, NULL)) u[0] = 0;
    winop_put_str(b, u);
    free(u);
}

// A JSON string from a window's text
WINOP_FN void winop_put_window_text(WinopBuf *b, HWND h)
{
    int len = GetWindowTextLengthW(h);
    wchar_t *t = (wchar_t *)calloc((size_t)len + 1, sizeof(wchar_t));
    if (!t) ExitProcess(3);
    GetWindowTextW(h, t, len + 1);
    winop_put_wstr(b, t);
    free(t);
}

// "name":[x,y,w,h] of a screen rect
WINOP_FN void winop_put_rect(WinopBuf *b, const char *name, RECT r)
{
    winop_putf(b, "\"%s\":[%ld,%ld,%ld,%ld]", name, (long)r.left, (long)r.top, (long)(r.right - r.left), (long)(r.bottom - r.top));
}

// Rounds half away from zero (as lround and MulDiv do)
WINOP_FN long winop_round(double v) { return v < 0 ? -(long)floor(-v + 0.5) : (long)floor(v + 0.5); }

// "name":[x,y,w,h] of a fractional rect, rounded edge by edge (PROTOCOL.md Duties)
WINOP_FN void winop_put_rectd(WinopBuf *b, const char *name, double x, double y, double w, double h)
{
    RECT r;
    r.left = winop_round(x);
    r.top = winop_round(y);
    r.right = winop_round(x + w);
    r.bottom = winop_round(y + h);
    winop_put_rect(b, name, r);
}

// ---- State file

typedef struct { wchar_t *path, *tmp; const wchar_t *target; char *last; long long seq; } WinopState;

// path: --state, made absolute (with the \\?\ prefix when it is too long for the plain Win32 file API); target: the
// "target" field
WINOP_FN void winop_state_init(WinopState *s, const wchar_t *path, const wchar_t *target)
{
    memset(s, 0, sizeof *s);
    s->target = target;
    // The full path; the path as given if that fails
    DWORD cap = GetFullPathNameW(path, 0, NULL, NULL);
    size_t given = wcslen(path);
    wchar_t *full = (wchar_t *)calloc((cap > given ? cap : given) + 1, sizeof(wchar_t));
    if (!full) ExitProcess(3);
    if (!cap || !GetFullPathNameW(path, cap, full, NULL)) memcpy(full, path, given * sizeof(wchar_t));
    size_t len = wcslen(full);
    // A plain path holds MAX_PATH - 1 characters, ".tmp" included
    const wchar_t *prefix = L"";
    size_t skip = 0;
    if (len + 4 >= MAX_PATH && wcsncmp(full, L"\\\\?\\", 4))
    {
        if (!wcsncmp(full, L"\\\\", 2)) { prefix = L"\\\\?\\UNC"; skip = 1; } // \\server\share -> \\?\UNC\server\share
        else prefix = L"\\\\?\\";
    }
    size_t plen = wcslen(prefix), n = plen + len - skip;
    s->path = (wchar_t *)calloc(n + 1, sizeof(wchar_t));
    s->tmp = (wchar_t *)calloc(n + 5, sizeof(wchar_t));
    if (!s->path || !s->tmp) ExitProcess(3);
    memcpy(s->path, prefix, plen * sizeof(wchar_t));
    memcpy(s->path + plen, full + skip, (len - skip) * sizeof(wchar_t));
    memcpy(s->tmp, s->path, n * sizeof(wchar_t));
    memcpy(s->tmp + n, L".tmp", 4 * sizeof(wchar_t));
    free(full);
}

// body: the rest of the state file after "seq", from "ready" to the closing brace. When it differs from the last body
// written: writes <path>.tmp (UTF-8 without BOM) and renames it over <path>. A failed write or rename (a reader holds
// the file) is retried on the next call
WINOP_FN void winop_state_write(WinopState *s, HWND hwnd, const char *body)
{
    if (s->last && !strcmp(s->last, body)) return;
    WinopBuf all = { 0 };
    winop_puts(&all, "{\"protocol\":1,\"target\":");
    winop_put_wstr(&all, s->target);
    winop_putf(&all, ",\"pid\":%lu,\"hwnd\":%lld,\"seq\":%lld,", GetCurrentProcessId(), (long long)(INT_PTR)hwnd, s->seq + 1);
    winop_puts(&all, body);
    HANDLE h = CreateFileW(s->tmp, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    DWORD done = 0;
    BOOL ok = h != INVALID_HANDLE_VALUE && WriteFile(h, all.p, (DWORD)all.n, &done, NULL) && done == (DWORD)all.n;
    if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
    free(all.p);
    if (ok && MoveFileExW(s->tmp, s->path, MOVEFILE_REPLACE_EXISTING))
    {
        size_t n = strlen(body) + 1;
        char *copy = (char *)malloc(n);
        if (!copy) ExitProcess(3);
        memcpy(copy, body, n);
        free(s->last);
        s->last = copy;
        s->seq++;
    }
}

#endif
