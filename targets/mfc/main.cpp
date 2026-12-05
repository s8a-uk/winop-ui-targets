// MFC standard screen (protocol: PROTOCOL.md). MfcTarget.exe --state <path> --x <px> --y <px>
// Static MFC (/MT, no _AFXDLL). The main window is a CFrameWnd with an "Afx:..." window class (AfxRegisterWndClass); the
// controls are MFC objects (CStatic, CEdit, CMFCButton, CListBox, CSliderCtrl) wired through message maps.
// incrementButton is a CMFCButton: still a "Button" window (so AutomationId 1003, name "Increment", Invoke via BM_CLICK),
// but owner-drawn by the MFC visual manager, which plain Win32 buttons are not.
// Control IDs 1001-1006 are the AutomationIds (mapped in target.json); the layout and the controls are WinopParts
// (shared/native), as in the win32 target. Common controls v6 and PerMonitorV2 come from app.manifest
#include <afxwin.h>
#include <afxcmn.h>
#include <afxbutton.h>
#include "winop_target.h"

#define USAGE "usage: MfcTarget.exe --state <path> --x <px> --y <px>"

class CMainFrame : public CFrameWnd
{
public:
    void Layout(UINT dpi);
    void WriteState();
    void InitState(const wchar_t *path) { winop_state_init(&m_state, path, L"mfc"); }

protected:
    // Created in this order (tab order and z-order: each label precedes its field, so UIA names the field after it)
    CStatic m_singleLabel, m_multiLabel, m_counter, m_itemsLabel, m_valueLabel;
    CEdit m_single, m_multi;
    CMFCButton m_button;
    CListBox m_list;
    CSliderCtrl m_slider;
    CFont m_font;
    HWND m_lastFocus = nullptr;
    WinopState m_state = {};
    int m_count = 0;

    // The MFC object of each entry of WinopParts (the layout and the Win32 controls, shared/native)
    CWnd *m_parts[WINOP_NPARTS] = { &m_singleLabel, &m_single, &m_multiLabel, &m_multi, &m_button,
                                    &m_counter, &m_itemsLabel, &m_list, &m_valueLabel, &m_slider };

    BOOL PreCreateWindow(CREATESTRUCT &cs) override;
    BOOL PreTranslateMessage(MSG *msg) override;
    afx_msg int OnCreate(LPCREATESTRUCT cs);
    afx_msg void OnActivate(UINT state, CWnd *other, BOOL minimized);
    afx_msg void OnIncrement();
    afx_msg void OnTimer(UINT_PTR id);
    afx_msg LRESULT OnDpiChanged(WPARAM wp, LPARAM lp);
    afx_msg void OnClose();
    DECLARE_MESSAGE_MAP()
};

BEGIN_MESSAGE_MAP(CMainFrame, CFrameWnd)
    ON_WM_CREATE()
    ON_WM_ACTIVATE()
    ON_BN_CLICKED(WINOP_ID_BUTTON, &CMainFrame::OnIncrement)
    ON_WM_TIMER()
    ON_MESSAGE(WM_DPICHANGED, &CMainFrame::OnDpiChanged)
    ON_WM_CLOSE()
END_MESSAGE_MAP()

BOOL CMainFrame::PreCreateWindow(CREATESTRUCT &cs)
{
    if (!CFrameWnd::PreCreateWindow(cs)) return FALSE;
    cs.dwExStyle &= ~WS_EX_CLIENTEDGE; // CFrameWnd adds a sunken client edge; the client area must be exactly 420x560
    return TRUE;
}

// Dialog keyboard navigation (Tab, arrows, mnemonics) for the controls of a frame window
BOOL CMainFrame::PreTranslateMessage(MSG *msg)
{
    if (CFrameWnd::PreTranslateMessage(msg)) return TRUE;
    return ::IsDialogMessageW(m_hWnd, msg);
}

int CMainFrame::OnCreate(LPCREATESTRUCT cs)
{
    if (CFrameWnd::OnCreate(cs) == -1) return -1;
    for (int i = 0; i < WINOP_NPARTS; i++)
    {
        const WinopPart &p = WinopParts[i];
        if (!m_parts[i]->CreateEx(p.exStyle, p.cls, p.text, WS_CHILD | WS_VISIBLE | p.style, CRect(0, 0, 0, 0), this,
                                  p.id < 0 ? (UINT)IDC_STATIC : (UINT)p.id))
            return -1;
    }
    for (int i = 1; i <= 200; i++)
    {
        CStringW t;
        t.Format(L"Item %03d", i);
        m_list.AddString(t);
    }
    m_slider.SetRange(0, 100, TRUE);
    m_slider.SetTicFreq(10);
    return 0;
}

void CMainFrame::Layout(UINT dpi)
{
    for (int i = 0; i < WINOP_NPARTS; i++)
    {
        const WinopPart &p = WinopParts[i];
        m_parts[i]->MoveWindow(MulDiv(p.x, dpi, 96), MulDiv(p.y, dpi, 96), MulDiv(p.w, dpi, 96), MulDiv(p.h, dpi, 96), TRUE);
    }
    m_font.DeleteObject();
    m_font.CreateFontW(-MulDiv(9, dpi, 72), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"Segoe UI");
    for (CWnd *w : m_parts) w->SetFont(&m_font, TRUE);
}

// As a dialog does: keep the focused control across deactivation, the first field on the first activation.
// CFrameWnd::OnActivate is not called (it would hand the focus to an active view, which this frame has not)
void CMainFrame::OnActivate(UINT state, CWnd *, BOOL)
{
    if (state == WA_INACTIVE) m_lastFocus = ::GetFocus();
    else ::SetFocus(m_lastFocus && ::IsChild(m_hWnd, m_lastFocus) ? m_lastFocus : m_single.m_hWnd);
}

void CMainFrame::OnIncrement()
{
    CStringW t;
    t.Format(L"Count: %d", ++m_count);
    m_counter.SetWindowTextW(t);
}

void CMainFrame::OnTimer(UINT_PTR) { WriteState(); }

LRESULT CMainFrame::OnDpiChanged(WPARAM wp, LPARAM lp)
{
    const RECT *r = reinterpret_cast<const RECT *>(lp);
    SetWindowPos(nullptr, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
    Layout(HIWORD(wp));
    return 0;
}

// WM_CLOSE ends the process: the frame is the main window, so destroying it posts WM_QUIT
void CMainFrame::OnClose() { DestroyWindow(); }

// Every 100 ms (and once right after the window is shown at its place and size, so ready is true from the first write)
void CMainFrame::WriteState()
{
    if (!IsWindowVisible()) return;
    WinopBuf b = {};
    winop_puts(&b, "\"ready\":true,\"state\":{\"singleLine\":");
    winop_put_window_text(&b, m_single.m_hWnd);
    winop_puts(&b, ",\"multiLine\":");
    winop_put_window_text(&b, m_multi.m_hWnd);
    winop_putf(&b, ",\"counter\":%d,\"listTop\":%d,\"slider\":%d,\"focused\":", m_count, m_list.GetTopIndex(), m_slider.GetPos());
    winop_put_str(&b, winop_focused(m_hWnd));
    winop_puts(&b, "},\"rects\":{");
    for (int id = WINOP_ID_SINGLE; id <= WINOP_ID_SLIDER; id++)
    {
        CRect r;
        GetDlgItem(id)->GetWindowRect(&r);
        winop_put_rect(&b, WinopNames[id - WINOP_ID_SINGLE], r);
        winop_puts(&b, ",");
    }
    CRect thumb;
    m_slider.GetThumbRect(&thumb);
    m_slider.ClientToScreen(&thumb);
    winop_put_rect(&b, "sliderThumb", thumb);
    winop_puts(&b, "}}");
    winop_state_write(&m_state, m_hWnd, b.p);
    free(b.p);
}

class CTargetApp : public CWinApp
{
    int m_exitCode = 0;

public:
    BOOL InitInstance() override
    {
        CWinApp::InitInstance();
        WinopArgs args;
        if (!winop_parse_args(&args, USAGE)) { m_exitCode = 2; return FALSE; }
        int x = args.x, y = args.y;

        // An "Afx:<instance>:<style>:<cursor>:<brush>:<icon>" class, as MFC names the classes it registers
        CString cls = AfxRegisterWndClass(CS_DBLCLKS, ::LoadCursor(nullptr, IDC_ARROW), (HBRUSH)(COLOR_BTNFACE + 1),
                                          ::LoadIcon(nullptr, IDI_APPLICATION));
        CMainFrame *frame = new CMainFrame; // deleted by CFrameWnd::PostNcDestroy
        // No FWS_ADDTOTITLE: the title stays fixed
        if (!frame->Create(cls, L"WinOp Test Target - MFC", WS_OVERLAPPEDWINDOW, CRect(x, y, x + 100, y + 100)))
        {
            m_exitCode = 3;
            return FALSE;
        }
        m_pMainWnd = frame;
        frame->InitState(args.state);

        // Client area 420x560 at 96 DPI, scaled to the DPI of the monitor it was created on
        UINT dpi = GetDpiForWindow(frame->m_hWnd);
        RECT r = { 0, 0, MulDiv(420, dpi, 96), MulDiv(560, dpi, 96) };
        AdjustWindowRectExForDpi(&r, frame->GetStyle(), FALSE, frame->GetExStyle(), dpi);
        frame->SetWindowPos(nullptr, 0, 0, r.right - r.left, r.bottom - r.top, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
        frame->Layout(dpi);
        // Not m_nCmdShow / ActivateFrame: the user's typing must not go to a test window
        frame->ShowWindow(SW_SHOWNOACTIVATE);
        frame->UpdateWindow();
        frame->WriteState();
        frame->SetTimer(1, 100, nullptr);
        return TRUE;
    }

    int ExitInstance() override
    {
        int code = CWinApp::ExitInstance();
        return m_exitCode ? m_exitCode : code;
    }
};

CTargetApp theApp;
