// GTK 4 standard screen (protocol: PROTOCOL.md). bin\GtkTarget.exe --state <path> --x <px> --y <px>
// Built with MSYS2 UCRT64 gcc (build.sh). PerMonitorV2 comes from app.manifest: GDK keeps the awareness a manifest sets.
// GTK 4 has no API to place a toplevel or to show it without activation, so both are done on the native HWND
// (gdk_win32_surface_get_handle) while the window settles; see Settle().
#include <gtk/gtk.h>
#include <gdk/win32/gdkwin32.h>
#include "winop_target.h"

#define USAGE "usage: GtkTarget.exe --state <path> --x <px> --y <px>"

// The parts in the order of WinopNames (shared/native)
enum { SINGLE, MULTI, BUTTON, COUNTER, LIST, SLIDER, NPARTS };

static GtkWidget *win, *parts[NPARTS], *entry, *textView, *listBox, *scale;
static GMainLoop *loop;
static HWND hwnd;
static WinopState state;
static int targetX, targetY, counter, settleTicks, stableTicks;
static gboolean ready, closing;
static void Layout(void);

// While the window settles every WM_WINDOWPOSCHANGING gets SWP_NOACTIVATE: GDK shows a toplevel with SW_SHOWNORMAL,
// which would activate it and take the foreground
static LRESULT CALLBACK NoActivateProc(HWND h, UINT msg, WPARAM wp, LPARAM lp, UINT_PTR id, DWORD_PTR data)
{
    (void)id; (void)data;
    if (msg == WM_WINDOWPOSCHANGING) ((WINDOWPOS *)lp)->flags |= SWP_NOACTIVATE;
    return DefSubclassProc(h, msg, wp, lp);
}

// Ends the settling: the window becomes activatable again (a click activates it as usual)
static void EndSettle(void)
{
    RemoveWindowSubclass(hwnd, NoActivateProc, 1);
    SetWindowLongPtrW(hwnd, GWL_EXSTYLE, GetWindowLongPtrW(hwnd, GWL_EXSTYLE) & ~(LONG_PTR)WS_EX_NOACTIVATE);
    SetWindowPos(hwnd, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
    ready = TRUE;
}

// Each tick until ready: the window's top-left at --x --y and its client area 420x560 scaled to the window's DPI.
// Done with SetWindowPos (GDK takes it as a user resize, as on WM_DPICHANGED); ready once two ticks in a row need no
// change, or after 5 s whatever happened
static void Settle(void)
{
    if (!gtk_widget_get_mapped(win)) return;
    UINT dpi = GetDpiForWindow(hwnd);
    int cw = MulDiv(420, dpi, 96), ch = MulDiv(560, dpi, 96);
    RECT wr, cr;
    GetWindowRect(hwnd, &wr);
    GetClientRect(hwnd, &cr);
    if (wr.left != targetX || wr.top != targetY || cr.right != cw || cr.bottom != ch)
    {
        int fw = (wr.right - wr.left) - cr.right, fh = (wr.bottom - wr.top) - cr.bottom;
        SetWindowPos(hwnd, NULL, targetX, targetY, cw + fw, ch + fh, SWP_NOZORDER | SWP_NOACTIVATE);
        stableTicks = 0;
    }
    else if (++stableTicks >= 2) EndSettle();
    if (!ready && ++settleTicks >= 50) EndSettle();
}

// The first descendant with this CSS name (GtkRange's thumb is the gizmo "slider" inside "trough")
static GtkWidget *FindCss(GtkWidget *w, const char *css)
{
    for (GtkWidget *c = gtk_widget_get_first_child(w); c; c = gtk_widget_get_next_sibling(c))
    {
        if (!strcmp(gtk_widget_get_css_name(c), css)) return c;
        GtkWidget *d = FindCss(c, css);
        if (d) return d;
    }
    return NULL;
}

// [x, y, w, h] in physical screen px: widget bounds in the window, plus the surface transform (CSD shadow, 0 here),
// times the surface scale, plus the screen position of the client area (= the GDK surface); rounded edge by edge
static void PutRect(WinopBuf *s, const char *name, GtkWidget *w)
{
    graphene_rect_t b;
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(win));
    if (w && surface && gtk_widget_compute_bounds(w, win, &b))
    {
        double tx, ty, sc = gdk_surface_get_scale(surface);
        gtk_native_get_surface_transform(GTK_NATIVE(win), &tx, &ty);
        POINT o = { 0, 0 };
        ClientToScreen(hwnd, &o);
        winop_put_rectd(s, name, o.x + (b.origin.x + tx) * sc, o.y + (b.origin.y + ty) * sc, b.size.width * sc, b.size.height * sc);
    }
    else winop_putf(s, "\"%s\":[0,0,0,0]", name);
}

// Standard name of the focused part, "" unless the window is the active window: GTK keeps its focus widget while the
// window is inactive, so this checks both GTK's and Windows' view of activation
static const char *Focused(void)
{
    gboolean active = gtk_window_is_active(GTK_WINDOW(win)) && GetForegroundWindow() == hwnd;
    GtkWidget *f = active ? gtk_root_get_focus(GTK_ROOT(win)) : NULL;
    for (int i = 0; f && i < NPARTS; i++)
        if (f == parts[i] || gtk_widget_is_ancestor(f, parts[i])) return WinopNames[i];
    return "";
}

// Index of the topmost visible row: the row at the scroll offset
static int ListTop(void)
{
    GtkAdjustment *a = gtk_scrolled_window_get_vadjustment(GTK_SCROLLED_WINDOW(parts[LIST]));
    GtkListBoxRow *row = gtk_list_box_get_row_at_y(GTK_LIST_BOX(listBox), (int)floor(gtk_adjustment_get_value(a)));
    return row ? gtk_list_box_row_get_index(row) : 0;
}

// Every 100 ms, ready once Settle() is done
static void WriteState(void)
{
    WinopBuf b = { 0 };
    winop_putf(&b, "\"ready\":%s,\"state\":{\"singleLine\":", ready ? "true" : "false");
    winop_put_str(&b, gtk_editable_get_text(GTK_EDITABLE(entry)));
    GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textView));
    GtkTextIter s, e;
    gtk_text_buffer_get_bounds(buf, &s, &e);
    char *multi = gtk_text_buffer_get_text(buf, &s, &e, FALSE);
    winop_puts(&b, ",\"multiLine\":");
    winop_put_str(&b, multi);
    g_free(multi);
    winop_putf(&b, ",\"counter\":%d,\"listTop\":%d,\"slider\":%d,\"focused\":", counter, ListTop(),
               (int)lround(gtk_range_get_value(GTK_RANGE(scale))));
    winop_put_str(&b, Focused());
    winop_puts(&b, "},\"rects\":{");
    for (int i = 0; i < NPARTS; i++)
    {
        PutRect(&b, WinopNames[i], parts[i]);
        winop_puts(&b, ",");
    }
    PutRect(&b, "sliderThumb", FindCss(scale, "slider"));
    winop_puts(&b, "}}");
    winop_state_write(&state, hwnd, b.p);
    free(b.p);
}

static gboolean Tick(gpointer data)
{
    (void)data;
    if (closing) return G_SOURCE_REMOVE;
    Layout(); // follows DPI changes (no-op otherwise)
    if (!ready) Settle();
    WriteState();
    return G_SOURCE_CONTINUE;
}

static void OnIncrement(GtkButton *b, gpointer data)
{
    (void)b; (void)data;
    char t[32];
    g_snprintf(t, sizeof t, "Count: %d", ++counter);
    gtk_label_set_text(GTK_LABEL(parts[COUNTER]), t);
}

// WM_CLOSE reaches GTK as a delete event: end the process
static gboolean OnCloseRequest(GtkWindow *w, gpointer data)
{
    (void)w; (void)data;
    closing = TRUE;
    g_main_loop_quit(loop);
    return FALSE;
}

static GtkWidget *fixed, *captions[4];
static int nCaptions;
static GtkCssProvider *css;
static double layoutScale; // logical px per 96-DPI px of the last Layout()

static GtkWidget *Caption(const char *text)
{
    GtkWidget *l = gtk_label_new(text);
    gtk_label_set_xalign(GTK_LABEL(l), 0);
    gtk_fixed_put(GTK_FIXED(fixed), l, 0, 0);
    return captions[nCaptions++] = l;
}

// The part's accessible name comes from its caption (GTK 4 on Windows exposes no UIA tree, see target.json)
static void Part(int i, GtkWidget *w, GtkWidget *caption, GtkWidget *accessible)
{
    parts[i] = w;
    gtk_widget_set_name(w, WinopNames[i]); // the CSS id, shown by the GTK inspector
    if (caption)
        gtk_accessible_update_relation(GTK_ACCESSIBLE(accessible), GTK_ACCESSIBLE_RELATION_LABELLED_BY, caption, NULL, -1);
    gtk_fixed_put(GTK_FIXED(fixed), w, 0, 0);
}

static void Place(GtkWidget *w, const WinopPart *b, double f)
{
    int x = (int)lround(b->x * f), y = (int)lround(b->y * f);
    gtk_fixed_move(GTK_FIXED(fixed), w, x, y);
    gtk_widget_set_size_request(w, (int)lround((b->x + b->w) * f) - x, (int)lround((b->y + b->h) * f) - y);
}

// Places every caption and part at its box of the layout table (WinopParts: the captions in order, the parts by id),
// with Segoe UI 9 pt (12 px at 96 DPI). GDK on Windows uses an integer surface scale (1 at 125 %), so the rest of
// DPI / 96 is applied here in logical px
static void Layout(void)
{
    GdkSurface *surface = gtk_native_get_surface(GTK_NATIVE(win));
    UINT dpi = hwnd ? GetDpiForWindow(hwnd) : 96;
    double f = (dpi ? dpi : 96) / 96.0 / (surface ? gdk_surface_get_scale(surface) : 1.0);
    if (f == layoutScale) return;
    layoutScale = f;
    char *s = g_strdup_printf(
        "window, window * { font-family: \"Segoe UI\"; font-size: %ldpx; }"
        "entry { min-height: 0; padding-top: 0; padding-bottom: 0; }"
        "button { min-height: 0; min-width: 0; padding-top: 0; padding-bottom: 0; }"
        "#itemList row { min-height: %ldpx; padding: 0 %ldpx; }",
        lround(12 * f), lround(17 * f), lround(4 * f));
    gtk_css_provider_load_from_string(css, s);
    g_free(s);
    for (int i = 0, c = 0; i < WINOP_NPARTS; i++)
        if (WinopParts[i].id < 0) { if (c < nCaptions) Place(captions[c++], &WinopParts[i], f); }
        else Place(parts[WinopParts[i].id - WINOP_ID_SINGLE], &WinopParts[i], f);
}

static GtkWidget *Scrolled(GtkWidget *child)
{
    GtkWidget *sw = gtk_scrolled_window_new();
    gtk_scrolled_window_set_has_frame(GTK_SCROLLED_WINDOW(sw), TRUE);
    gtk_scrolled_window_set_overlay_scrolling(GTK_SCROLLED_WINDOW(sw), FALSE); // a visible scrollbar, as the other targets
    gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(sw), GTK_POLICY_NEVER, GTK_POLICY_ALWAYS);
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(sw), child);
    return sw;
}

static void Build(void)
{
    win = gtk_window_new();
    gtk_window_set_title(GTK_WINDOW(win), "WinOp Test Target - GTK");
    gtk_window_set_default_size(GTK_WINDOW(win), 420, 560);
    g_signal_connect(win, "close-request", G_CALLBACK(OnCloseRequest), NULL);

    // Font and compact sizes, filled by Layout() for the window's DPI
    css = gtk_css_provider_new();
    gtk_style_context_add_provider_for_display(gdk_display_get_default(), GTK_STYLE_PROVIDER(css),
                                               GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);

    // Absolute positions (Layout); top to bottom = tab order: GTK moves the focus in widget order
    fixed = gtk_fixed_new();
    gtk_window_set_child(GTK_WINDOW(win), fixed);

    GtkWidget *c = Caption("Single line");
    entry = gtk_entry_new();
    Part(SINGLE, entry, c, entry);

    c = Caption("Multi line");
    textView = gtk_text_view_new();
    gtk_text_view_set_accepts_tab(GTK_TEXT_VIEW(textView), FALSE); // Tab moves on; Enter is a newline
    gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(textView), GTK_WRAP_WORD_CHAR);
    gtk_text_view_set_top_margin(GTK_TEXT_VIEW(textView), 2);
    gtk_text_view_set_bottom_margin(GTK_TEXT_VIEW(textView), 2);
    gtk_text_view_set_left_margin(GTK_TEXT_VIEW(textView), 4);
    Part(MULTI, Scrolled(textView), c, textView);

    GtkWidget *button = gtk_button_new_with_label("Increment");
    g_signal_connect(button, "clicked", G_CALLBACK(OnIncrement), NULL);
    Part(BUTTON, button, NULL, NULL);

    GtkWidget *count = gtk_label_new("Count: 0");
    gtk_label_set_xalign(GTK_LABEL(count), 0);
    Part(COUNTER, count, NULL, NULL);

    c = Caption("Items");
    listBox = gtk_list_box_new();
    gtk_list_box_set_selection_mode(GTK_LIST_BOX(listBox), GTK_SELECTION_SINGLE);
    for (int i = 1; i <= 200; i++)
    {
        char t[16];
        g_snprintf(t, sizeof t, "Item %03d", i);
        GtkWidget *l = gtk_label_new(t);
        gtk_label_set_xalign(GTK_LABEL(l), 0);
        gtk_list_box_append(GTK_LIST_BOX(listBox), l);
    }
    Part(LIST, Scrolled(listBox), c, listBox);

    c = Caption("Value");
    scale = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 100, 1);
    gtk_scale_set_draw_value(GTK_SCALE(scale), FALSE);
    gtk_range_set_increments(GTK_RANGE(scale), 1, 10);
    gtk_range_set_round_digits(GTK_RANGE(scale), 0);
    gtk_range_set_value(GTK_RANGE(scale), 0);
    Part(SLIDER, scale, c, scale);
    Layout();
}

int main(void)
{
    // Before anything of GTK: a usage error shows nothing
    WinopArgs args;
    if (!winop_parse_args(&args, USAGE)) return 2;
    targetX = args.x;
    targetY = args.y;
    winop_state_init(&state, args.state, L"gtk");

    // Native (server-side) decorations: the HWND's client area is the GTK surface, with the Windows title bar and frame.
    // The cairo renderer draws the same on any machine (no GL or Vulkan driver needed); GSK_RENDERER still overrides it
    g_setenv("GTK_CSD", "0", TRUE);
    g_setenv("GSK_RENDERER", "cairo", FALSE);
    gtk_init();
    loop = g_main_loop_new(NULL, FALSE);
    Build();

    // Realize creates the HWND; it is shown without activation (NoActivateProc, WS_EX_NOACTIVATE) and is never
    // gtk_window_present()ed, which would call gdk_toplevel_focus (SetForegroundWindow)
    gtk_widget_realize(win);
    hwnd = gdk_win32_surface_get_handle(gtk_native_get_surface(GTK_NATIVE(win)));
    if (!hwnd) return 3;
    SetWindowSubclass(hwnd, NoActivateProc, 1, 0);
    // WS_EX_APPWINDOW keeps the taskbar button, which WS_EX_NOACTIVATE alone would drop
    SetWindowLongPtrW(hwnd, GWL_EXSTYLE, GetWindowLongPtrW(hwnd, GWL_EXSTYLE) | WS_EX_NOACTIVATE | WS_EX_APPWINDOW);
    SetWindowPos(hwnd, NULL, targetX, targetY, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
    Layout(); // for the DPI of the target monitor
    gtk_widget_set_visible(win, TRUE);

    WriteState();
    g_timeout_add(100, Tick, NULL);
    g_main_loop_run(loop);
    return 0;
}
