using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using WinOp.Targets;

// --mode classic: plain Win32 controls (CreateWindowEx, common controls v5) next to WinForms ones. The tests rely on
// their texts and item data: change them together with the tests
sealed class ClassicForm : TargetForm
{
    readonly ComboBox wf;
    nint tv, tvRoot;

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern nint CreateWindowEx(uint ex, string cls, string? name, uint style, int x, int y, int w, int h, nint parent, nint id, nint inst, nint param);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern nint SendMessage(nint h, uint m, nint w, string l);
    [DllImport("user32.dll")] static extern nint SendMessage(nint h, uint m, nint w, nint l);
    const uint WS_CHILD = 0x40000000, WS_VISIBLE = 0x10000000, WS_BORDER = 0x00800000, WS_VSCROLL = 0x00200000;
    const uint ES_PASSWORD = 0x20, LBS_NOTIFY = 1, LBS_OWNERDRAWFIXED = 0x10, LBS_HASSTRINGS = 0x40;
    const uint LB_ADDSTRING = 0x180, LB_SETITEMDATA = 0x19A;

    [DllImport("comctl32.dll")] static extern bool InitCommonControlsEx(long[] icc);
    public ClassicForm(Dictionary<string, string> a) : base(a, "special", Program.Title(a))
    {
        Width = 780; Height = 460;
        // WinForms ComboBox (has its own UIA provider). For comparison
        wf = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Left = 610, Top = 320, Width = 150, Name = "wfcombo" };
        wf.Items.AddRange(["wf-a", "wf-b"]); wf.SelectedIndex = 0; Controls.Add(wf);
        // WinForms TreeView / ListBoxes (classes WindowsForms10.SysTreeView32.* / WindowsForms10.LISTBOX.*): whether the
        // Win32 messages work on the WinForms-subclassed controls too
        var wtv = new TreeView { Left = 10, Top = 340, Width = 180, Height = 60, Name = "wftree" };
        wtv.Nodes.Add(new TreeNode("wf-root", [new TreeNode("wf-child")])); Controls.Add(wtv);
        var wlb = new ListBox { Left = 200, Top = 340, Width = 150, Height = 60, Name = "wflist" };
        wlb.Items.AddRange(["wfl-a", "wfl-b"]); Controls.Add(wlb);
        var wod = new ListBox { Left = 360, Top = 340, Width = 150, Height = 60, Name = "wfodlist", DrawMode = DrawMode.OwnerDrawFixed };
        wod.Items.AddRange(["wfo-a", "wfo-b"]); Controls.Add(wod);
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        nint Make(string cls, string? text, uint style, int id, int x, int y, int w, int h) =>
            CreateWindowEx(0, cls, text, WS_CHILD | WS_BORDER | style, x, y, w, h, Handle, id, 0, 0);
        Make("EDIT", "plain-text", WS_VISIBLE, 101, 10, 10, 220, 28);
        Make("EDIT", "secret-123", WS_VISIBLE | ES_PASSWORD, 102, 10, 50, 220, 28);
        Make("EDIT", "hidden-text", 0, 105, 10, 90, 220, 28);   // no WS_VISIBLE
        var lb = Make("LISTBOX", null, WS_VISIBLE | WS_VSCROLL | LBS_NOTIFY, 103, 250, 10, 150, 120);
        SendMessage(lb, LB_SETITEMDATA, SendMessage(lb, LB_ADDSTRING, 0, "alpha"), 1001);
        SendMessage(lb, LB_SETITEMDATA, SendMessage(lb, LB_ADDSTRING, 0, "beta"), 1002);
        // Owner-drawn without strings (no LBS_HASSTRINGS). The lParam of LB_ADDSTRING becomes the item data
        var od = Make("LISTBOX", null, WS_VISIBLE | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED, 104, 420, 10, 150, 120);
        SendMessage(od, LB_ADDSTRING, 0, 2001); SendMessage(od, LB_ADDSTRING, 0, 2002);
        // Owner-drawn with strings
        var ods = Make("LISTBOX", null, WS_VISIBLE | WS_VSCROLL | LBS_NOTIFY | LBS_OWNERDRAWFIXED | LBS_HASSTRINGS, 106, 590, 10, 150, 120);
        SendMessage(ods, LB_SETITEMDATA, SendMessage(ods, LB_ADDSTRING, 0, "gamma"), 3001);
        SendMessage(ods, LB_SETITEMDATA, SendMessage(ods, LB_ADDSTRING, 0, "delta"), 3002);

        InitCommonControlsEx([8L | (0xFFL << 32)]); // dwSize=8, all ICC_*
        // ListView (report view). Item lParam 4001/4002
        var lv = Make("SysListView32", null, WS_VISIBLE | 0x1 /*LVS_REPORT*/, 107, 10, 150, 360, 120);
        var mem = Marshal.AllocHGlobal(256);
        try
        {
            foreach (var (i, name) in new[] { (0, "col-a"), (1, "col-b") })
            {
                Clear(mem, 256); var txt = Marshal.StringToHGlobalUni(name);
                Marshal.WriteInt32(mem, 0, 0x2 | 0x4 | 0x8); Marshal.WriteInt32(mem, 8, 120); Marshal.WriteIntPtr(mem, 16, txt); Marshal.WriteInt32(mem, 28, i); // LVCF_WIDTH|TEXT|SUBITEM
                SendMessage(lv, 0x1061 /*LVM_INSERTCOLUMNW*/, i, mem); Marshal.FreeHGlobal(txt);
            }
            foreach (var (i, name, sub, data) in new[] { (0, "lv-one", "sub-one", 4001), (1, "lv-two", "sub-two", 4002) })
            {
                Clear(mem, 256); var txt = Marshal.StringToHGlobalUni(name);
                Marshal.WriteInt32(mem, 0, 0x1 | 0x4); Marshal.WriteInt32(mem, 4, i); Marshal.WriteIntPtr(mem, 24, txt); Marshal.WriteInt64(mem, 40, data); // LVIF_TEXT|LVIF_PARAM
                SendMessage(lv, 0x104D /*LVM_INSERTITEMW*/, 0, mem); Marshal.FreeHGlobal(txt);
                Clear(mem, 256); txt = Marshal.StringToHGlobalUni(sub);
                Marshal.WriteInt32(mem, 8, 1); Marshal.WriteIntPtr(mem, 24, txt);
                SendMessage(lv, 0x1074 /*LVM_SETITEMTEXTW*/, i, mem); Marshal.FreeHGlobal(txt);
            }
            // TreeView. tv-child (5002) under tv-root (5001), collapsed
            tv = Make("SysTreeView32", null, WS_VISIBLE | 0x1 | 0x2 | 0x4 /*HASBUTTONS|HASLINES|LINESATROOT*/, 108, 390, 150, 200, 120);
            nint Insert(nint parent, string name, long data)
            {
                Clear(mem, 256); var txt = Marshal.StringToHGlobalUni(name);
                Marshal.WriteIntPtr(mem, 0, parent); Marshal.WriteIntPtr(mem, 8, -0xFFFE /*TVI_LAST*/);
                Marshal.WriteInt32(mem, 16, 0x1 | 0x4); Marshal.WriteIntPtr(mem, 40, txt); Marshal.WriteInt64(mem, 64, data); // TVIF_TEXT|TVIF_PARAM
                var h = SendMessage(tv, 0x1132 /*TVM_INSERTITEMW*/, 0, mem); Marshal.FreeHGlobal(txt); return h;
            }
            tvRoot = Insert(-0x10000 /*TVI_ROOT*/, "tv-root", 5001);
            Insert(tvRoot, "tv-child", 5002);

            // ComboBox (drop-down list). Item data 8001/8002
            var cb = Make("COMBOBOX", null, WS_VISIBLE | 0x3 /*CBS_DROPDOWNLIST*/, 109, 610, 150, 150, 150);
            SendMessage(cb, 0x151 /*CB_SETITEMDATA*/, SendMessage(cb, 0x143 /*CB_ADDSTRING*/, 0, "combo-a"), 8001);
            SendMessage(cb, 0x151, SendMessage(cb, 0x143, 0, "combo-b"), 8002);
            SendMessage(cb, 0x14E /*CB_SETCURSEL*/, 0, 0);

            // Tab. lParam 7001/7002
            var tab = Make("SysTabControl32", null, WS_VISIBLE, 110, 10, 280, 250, 60);
            foreach (var (i, name, data) in new[] { (0, "tab-one", 7001), (1, "tab-two", 7002) })
            {
                Clear(mem, 256); var txt = Marshal.StringToHGlobalUni(name);
                Marshal.WriteInt32(mem, 0, 0x1 | 0x8); Marshal.WriteIntPtr(mem, 16, txt); Marshal.WriteInt64(mem, 32, data); // TCIF_TEXT|TCIF_PARAM
                SendMessage(tab, 0x133E /*TCM_INSERTITEMW*/, i, mem); Marshal.FreeHGlobal(txt);
            }

            // Toolbar (text buttons, dwData 6001/6002)
            var tb = Make("ToolbarWindow32", null, WS_VISIBLE | 0x1000 /*TBSTYLE_LIST*/ | 0x8 /*CCS_NOPARENTALIGN*/ | 0x4 /*CCS_NORESIZE*/ | 0x40 /*CCS_NODIVIDER*/, 111, 280, 280, 300, 32);
            SendMessage(tb, 0x41E /*TB_BUTTONSTRUCTSIZE*/, 32, 0);
            SendMessage(tb, 0x454 /*TB_SETEXTENDEDSTYLE*/, 0, 0x8 /*TBSTYLE_EX_MIXEDBUTTONS*/);
            foreach (var (cmd, name, data) in new[] { (601, "tb-one", 6001), (602, "tb-two", 6002) })
            {
                Clear(mem, 256); var txt = Marshal.StringToHGlobalUni(name);
                Marshal.WriteInt32(mem, 0, -2 /*I_IMAGENONE*/); Marshal.WriteInt32(mem, 4, cmd);
                Marshal.WriteByte(mem, 8, 4 /*TBSTATE_ENABLED*/); Marshal.WriteByte(mem, 9, 0x10 | 0x40 /*BTNS_AUTOSIZE|BTNS_SHOWTEXT*/);
                Marshal.WriteInt64(mem, 16, data); Marshal.WriteIntPtr(mem, 24, txt);
                SendMessage(tb, 0x444 /*TB_ADDBUTTONSW*/, 1, mem); Marshal.FreeHGlobal(txt);
            }

            // Status bar (2 parts)
            var sb = Make("msctls_statusbar32", null, WS_VISIBLE, 112, 0, 0, 0, 0);
            Marshal.WriteInt32(mem, 0, 200); Marshal.WriteInt32(mem, 4, -1);
            SendMessage(sb, 0x404 /*SB_SETPARTS*/, 2, mem);
            SendMessage(sb, 0x40B /*SB_SETTEXTW*/, 0, "status-one"); SendMessage(sb, 0x40B, 1, "status-two");
        }
        finally { Marshal.FreeHGlobal(mem); }
    }
    protected override void WriteState(Utf8JsonWriter w)
    {
        w.WriteBoolean("treeExpanded", (SendMessage(tv, 0x1127 /*TVM_GETITEMSTATE*/, tvRoot, 0x20 /*TVIS_EXPANDED*/) & 0x20) != 0);
        w.WriteBoolean("comboDropped", wf.DroppedDown);
    }

    static void Clear(nint p, int n) { for (int i = 0; i < n; i++) Marshal.WriteByte(p, i, 0); }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x2C /*WM_MEASUREITEM*/) { Marshal.WriteInt32(m.LParam, 16, 24); m.Result = 1; return; }
        if (m.Msg == 0x2B /*WM_DRAWITEM*/)
        {
            // DRAWITEMSTRUCT (x64): itemID@8, hwndItem@24, hDC@32, rcItem@40, itemData@56
            var itemId = Marshal.ReadInt32(m.LParam, 8);
            if (itemId >= 0)
            {
                var hdc = Marshal.ReadIntPtr(m.LParam, 32);
                int l = Marshal.ReadInt32(m.LParam, 40), t = Marshal.ReadInt32(m.LParam, 44), r = Marshal.ReadInt32(m.LParam, 48), b = Marshal.ReadInt32(m.LParam, 52);
                var data = Marshal.ReadIntPtr(m.LParam, 56);
                using var g = Graphics.FromHdc(hdc);
                g.FillRectangle(Brushes.White, l, t, r - l, b - t);
                g.DrawString($"drawn {data}", SystemFonts.DefaultFont, Brushes.Black, l + 2, t + 4);
            }
            m.Result = 1; return;
        }
        base.WndProc(ref m);
    }

}
