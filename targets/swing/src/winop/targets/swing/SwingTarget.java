package winop.targets.swing;

import java.awt.AWTKeyStroke;
import java.awt.Component;
import java.awt.Dimension;
import java.awt.KeyboardFocusManager;
import java.awt.Point;
import java.awt.Rectangle;
import java.lang.reflect.Field;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import javax.swing.JButton;
import javax.swing.JComponent;
import javax.swing.JFrame;
import javax.swing.JLabel;
import javax.swing.JList;
import javax.swing.JPanel;
import javax.swing.JScrollPane;
import javax.swing.JSlider;
import javax.swing.JTextArea;
import javax.swing.JTextField;
import javax.swing.KeyStroke;
import javax.swing.ListSelectionModel;
import javax.swing.SwingUtilities;
import javax.swing.Timer;
import javax.swing.UIManager;
import javax.swing.plaf.basic.BasicSliderUI;
import winop.targets.Json;
import winop.targets.Settle;
import winop.targets.StateFile;
import winop.targets.TargetArgs;
import winop.targets.Win32;

/**
 * The standard screen (protocol 1: PROTOCOL.md) in Swing. Command line: --state <path> --x <px> --y <px>.
 * Java has no AutomationIds: each control's accessible name is its protocol label and its accessible description (and
 * Component name) is its standard name. UIA sees them only through the Java Access Bridge, when that is enabled.
 */
public final class SwingTarget {
    static final String TITLE = "WinOp Test Target - Swing";

    public static void main(String[] args) throws Exception {
        var a = TargetArgs.parseOrExit(args); // a usage error ends here with exit code 2, before any window
        Win32.usePerMonitorV2(); // before AWT loads
        UIManager.setLookAndFeel(UIManager.getSystemLookAndFeelClassName());
        SwingUtilities.invokeLater(() -> new SwingTarget(a).start());
    }

    final Map<String, String> args;
    final StateFile file;
    final JFrame frame = new JFrame(TITLE);
    final JTextField single = new JTextField();
    final JTextArea multi = new JTextArea(4, 0);
    final JButton button = new JButton("Increment");
    final JLabel counter = new JLabel("Count: 0");
    final JList<String> list;
    final JSlider slider = new JSlider(0, 100, 0);
    final JScrollPane multiScroll, listScroll;
    // Standard name -> the component that shows the control (a scroll pane for multiLine and itemList)
    final Map<String, JComponent> parts = new LinkedHashMap<>();
    long hwnd;
    Settle settle;
    int count;

    SwingTarget(Map<String, String> args) {
        this.args = args;
        file = new StateFile(args.get("state"), "swing");
        String[] items = new String[200];
        for (int i = 0; i < items.length; i++) items[i] = String.format("Item %03d", i + 1);
        list = new JList<>(items);
        list.setSelectionMode(ListSelectionModel.SINGLE_SELECTION);
        list.setVisibleRowCount(8);
        // Enter is a newline (JTextArea's default); Tab and Shift+Tab move the focus instead of inserting a tab
        multi.setFocusTraversalKeys(KeyboardFocusManager.FORWARD_TRAVERSAL_KEYS, Set.<AWTKeyStroke>of(KeyStroke.getKeyStroke("pressed TAB")));
        multi.setFocusTraversalKeys(KeyboardFocusManager.BACKWARD_TRAVERSAL_KEYS, Set.<AWTKeyStroke>of(KeyStroke.getKeyStroke("shift pressed TAB")));
        multiScroll = new JScrollPane(multi, JScrollPane.VERTICAL_SCROLLBAR_ALWAYS, JScrollPane.HORIZONTAL_SCROLLBAR_NEVER);
        listScroll = new JScrollPane(list, JScrollPane.VERTICAL_SCROLLBAR_AS_NEEDED, JScrollPane.HORIZONTAL_SCROLLBAR_NEVER);
        for (var s : new JScrollPane[] { multiScroll, listScroll }) {
            s.setFocusable(false);
            s.getVerticalScrollBar().setFocusable(false);
        }
        counter.setFocusable(false);
        slider.setMajorTickSpacing(10);
        slider.setPaintTicks(true);
        button.addActionListener(e -> counter.setText("Count: " + ++count));

        // Same geometry as the WinForms target, in 96-DPI px (Swing scales it to the monitor's DPI); each label
        // precedes its field, and the layout order is the tab order
        var panel = new JPanel(null);
        panel.setPreferredSize(new Dimension(420, 560));
        add(panel, label("Single line", single), 10, 10, 200, 20);
        add(panel, part("singleLine", single, single, "Single line"), 10, 30, 400, 24);
        add(panel, label("Multi line", multi), 10, 64, 200, 20);
        add(panel, part("multiLine", multiScroll, multi, "Multi line"), 10, 84, 400, 72);
        add(panel, part("incrementButton", button, button, "Increment"), 10, 166, 120, 30);
        add(panel, part("counterLabel", counter, counter, null), 10, 206, 200, 20);
        add(panel, label("Items", list), 10, 236, 200, 20);
        add(panel, part("itemList", listScroll, list, "Items"), 10, 256, 400, 140);
        add(panel, label("Value", slider), 10, 406, 200, 20);
        add(panel, part("slider", slider, slider, "Value"), 10, 426, 400, 45);
        frame.setContentPane(panel);
        frame.setDefaultCloseOperation(JFrame.EXIT_ON_CLOSE); // WM_CLOSE ends the process
        // Shown with SW_SHOWNA (AWT's Frame.show without autoRequestFocus) and no focus request
        frame.setAutoRequestFocus(false);
    }

    static JLabel label(String text, Component field) {
        var l = new JLabel(text);
        l.setLabelFor(field);
        return l;
    }

    // Accessible name = the protocol label (or the control's own text), description and Component name = standard name
    JComponent part(String name, JComponent shown, JComponent control, String label) {
        parts.put(name, shown);
        control.setName(name);
        if (label != null) control.getAccessibleContext().setAccessibleName(label);
        control.getAccessibleContext().setAccessibleDescription(name);
        return shown;
    }

    static void add(JPanel panel, Component c, int x, int y, int w, int h) {
        c.setBounds(x, y, w, h);
        panel.add(c);
    }

    void start() {
        frame.pack(); // creates the native window, still hidden
        hwnd = Win32.findOwnWindow(TITLE);
        if (hwnd == 0) throw new IllegalStateException("the frame's window was not found");
        int x = Integer.parseInt(args.get("x")), y = Integer.parseInt(args.get("y"));
        Win32.place(hwnd, x, y, Settle.WIDTH, Settle.HEIGHT);
        // AWT shows the window from its toolkit thread: refuse any activation there while it does
        long hook = Win32.blockActivation(Win32.windowThread(hwnd));
        frame.setVisible(true);
        // Written from the first tick that finds the window in place and the root pane filling its client area
        var root = frame.getRootPane();
        settle = new Settle(hwnd, x, y, () -> Math.abs(root.getWidth() - Settle.WIDTH) <= 1
                && Math.abs(root.getHeight() - Settle.HEIGHT) <= 1);
        var shown = new Timer(300, e -> {
            Win32.unhook(hook);
            Win32.place(hwnd, x, y, Settle.WIDTH, Settle.HEIGHT); // again, in case showing (or a DPI change) moved or resized it
            new Timer(100, t -> {
                if (settle.ready()) write();
            }).start();
        });
        shown.setRepeats(false);
        shown.start();
    }

    void write() {
        if (!Win32.isVisible(hwnd)) return;
        var focusOwner = frame.isFocused() ? KeyboardFocusManager.getCurrentKeyboardFocusManager().getFocusOwner() : null;
        String focused = "";
        for (var name : parts.keySet()) {
            var c = parts.get(name);
            if (focusOwner != null && (c == focusOwner || SwingUtilities.isDescendingFrom(focusOwner, c))) focused = name;
        }
        var state = new Json()
                .put("singleLine", single.getText())
                .put("multiLine", StateFile.lines(multi.getText()))
                .put("counter", count)
                .put("listTop", Math.max(0, list.getFirstVisibleIndex()))
                .put("slider", slider.getValue())
                .put("focused", focused);
        file.update(hwnd, state, rects());
    }

    // Swing works in user space (96-DPI px); the client area's origin and the frame's scale give physical px
    Json rects() {
        double s = frame.getGraphicsConfiguration().getDefaultTransform().getScaleX();
        int[] o = Win32.clientOrigin(hwnd);
        var root = frame.getRootPane(); // fills the client area
        var r = new Json();
        for (var e : parts.entrySet()) rect(r, e.getKey(), e.getValue(), new Rectangle(e.getValue().getSize()), root, o, s);
        var thumb = thumbRect();
        if (thumb != null) rect(r, "sliderThumb", slider, thumb, root, o, s);
        return r;
    }

    static void rect(Json r, String name, Component c, Rectangle local, Component root, int[] o, double s) {
        Point p = SwingUtilities.convertPoint(c, local.x, local.y, root);
        r.rect(name, o[0] + p.x * s, o[1] + p.y * s, local.width * s, local.height * s); // rounded edge by edge
    }

    // BasicSliderUI.thumbRect (WindowsSliderUI inherits it) is protected: read through reflection, which needs
    // --add-opens java.desktop/javax.swing.plaf.basic=ALL-UNNAMED (build.ps1 passes it). null if unavailable
    static Field thumbField;
    Rectangle thumbRect() {
        if (!(slider.getUI() instanceof BasicSliderUI ui)) return null;
        try {
            if (thumbField == null) {
                thumbField = BasicSliderUI.class.getDeclaredField("thumbRect");
                thumbField.setAccessible(true);
            }
            return new Rectangle((Rectangle) thumbField.get(ui));
        } catch (ReflectiveOperationException | RuntimeException e) {
            return null;
        }
    }
}
