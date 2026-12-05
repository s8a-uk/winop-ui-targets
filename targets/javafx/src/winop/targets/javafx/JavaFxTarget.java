package winop.targets.javafx;

import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;
import javafx.animation.Animation;
import javafx.animation.KeyFrame;
import javafx.animation.PauseTransition;
import javafx.animation.Timeline;
import javafx.application.Application;
import javafx.application.Platform;
import javafx.geometry.Bounds;
import javafx.scene.Node;
import javafx.scene.Scene;
import javafx.scene.TraversalDirection;
import javafx.scene.control.Button;
import javafx.scene.control.Control;
import javafx.scene.control.Label;
import javafx.scene.control.ListView;
import javafx.scene.control.Slider;
import javafx.scene.control.TextArea;
import javafx.scene.control.TextField;
import javafx.scene.control.TextInputControl;
import javafx.scene.control.skin.VirtualFlow;
import javafx.scene.input.KeyCode;
import javafx.scene.input.KeyEvent;
import javafx.scene.layout.Pane;
import javafx.stage.Screen;
import javafx.stage.Stage;
import javafx.util.Duration;
import winop.targets.Json;
import winop.targets.Settle;
import winop.targets.StateFile;
import winop.targets.TargetArgs;
import winop.targets.Win32;

/**
 * The standard screen (protocol 1: PROTOCOL.md) in JavaFX. Command line: --state <path> --x <px> --y <px>.
 * JavaFX is its own UIA provider: a control's UIA Name is its accessible text (the protocol label), its HelpText its
 * accessible help (the standard name). Its AutomationId is a number JavaFX assigns at run time, not settable.
 */
public final class JavaFxTarget extends Application {
    static final String TITLE = "WinOp Test Target - JavaFX";
    // Modena, but Segoe UI 12 px (9 pt) like the Win32 reference, and plain list rows that fit the 17 px cells
    static final String STYLE = """
            .root { -fx-font-family: "Segoe UI"; -fx-font-size: 12px; }
            .list-cell { -fx-padding: 0 2 0 2; }
            .list-cell:odd { -fx-background: -fx-control-inner-background; }
            """;

    // Not the Application subclass itself, so the launcher does not insist on JavaFX being on the module path
    public static final class Main {
        public static void main(String[] args) {
            TargetArgs.parseOrExit(args); // a usage error ends here with exit code 2, before the toolkit starts
            Win32.usePerMonitorV2(); // before the JavaFX toolkit starts
            Application.launch(JavaFxTarget.class, args);
        }
    }

    final TextField single = new TextField();
    final TextArea multi = new TextArea();
    final Button button = new Button("Increment");
    final Label counter = new Label("Count: 0");
    final ListView<String> list = new ListView<>();
    final Slider slider = new Slider(0, 100, 0);
    final Map<String, Control> parts = new LinkedHashMap<>();
    StateFile file;
    Stage stage;
    long hwnd;
    int count;

    @Override
    public void start(Stage stage) {
        this.stage = stage;
        var a = TargetArgs.parse(getParameters().getRaw().toArray(String[]::new));
        file = new StateFile(a.get("state"), "javafx");
        int x = Integer.parseInt(a.get("x")), y = Integer.parseInt(a.get("y"));

        for (int i = 1; i <= 200; i++) list.getItems().add(String.format("Item %03d", i));
        list.setFixedCellSize(17); // 140 px: about 8 rows (cell padding and font in STYLE)
        multi.setPrefRowCount(4);
        multi.setWrapText(true);
        // Enter is a newline (TextArea's default); Tab and Shift+Tab move the focus instead of inserting a tab
        multi.addEventFilter(KeyEvent.KEY_PRESSED, e -> {
            if (e.getCode() == KeyCode.TAB && !e.isControlDown() && !e.isAltDown() && !e.isMetaDown()) {
                e.consume();
                multi.requestFocusTraversal(e.isShiftDown() ? TraversalDirection.PREVIOUS : TraversalDirection.NEXT);
            }
        });
        counter.setFocusTraversable(false);
        slider.setBlockIncrement(1); // arrow keys step by 1, like the other targets
        slider.setMajorTickUnit(10);
        slider.setMinorTickCount(0); // 11 ticks, like the Win32 trackbar
        slider.setShowTickMarks(true);
        button.setOnAction(e -> counter.setText("Count: " + ++count));

        // Same geometry as the WinForms target, in 96-DPI px (JavaFX scales it to the monitor's DPI); each label
        // precedes its field, and the order of the children is the tab order
        var root = new Pane();
        add(root, label("Single line", single), 10, 10, 200, 20);
        add(root, part("singleLine", single, "Single line"), 10, 30, 400, 24);
        add(root, label("Multi line", multi), 10, 64, 200, 20);
        add(root, part("multiLine", multi, "Multi line"), 10, 84, 400, 72);
        add(root, part("incrementButton", button, null), 10, 166, 120, 30);
        add(root, part("counterLabel", counter, null), 10, 206, 200, 20);
        add(root, label("Items", list), 10, 236, 200, 20);
        add(root, part("itemList", list, "Items"), 10, 256, 400, 140);
        add(root, label("Value", slider), 10, 406, 200, 20);
        add(root, part("slider", slider, "Value"), 10, 426, 400, 45); // the skin centres track and thumb

        stage.setTitle(TITLE);
        var scene = new Scene(root, 420, 560);
        scene.getStylesheets().add("data:text/css;base64,"
                + Base64.getEncoder().encodeToString(STYLE.getBytes(StandardCharsets.UTF_8)));
        stage.setScene(scene);
        // Close (WM_CLOSE) hides the last window; end the process then
        stage.setOnHidden(e -> Platform.exit());
        // Roughly there already (exact on the primary monitor); Win32.place makes it exact once the window exists
        double scale = Screen.getPrimary().getOutputScaleX();
        stage.setX(x / scale);
        stage.setY(y / scale);

        // JavaFX shows a stage with SW_SHOW and asks for the focus; it has no API to show without activating.
        // The window lives on this (the JavaFX application) thread: refuse every activation here while it is shown
        long hook = Win32.blockActivation(Win32.currentThreadId());
        stage.show();
        hwnd = Win32.findOwnWindow(TITLE);
        if (hwnd == 0) {
            Win32.unhook(hook);
            throw new IllegalStateException("the stage's window was not found");
        }
        Win32.place(hwnd, x, y, Settle.WIDTH, Settle.HEIGHT);
        // Written from the first tick that finds the window in place and the scene filling its client area
        var settle = new Settle(hwnd, x, y, () -> Math.abs(scene.getWidth() - Settle.WIDTH) <= 1
                && Math.abs(scene.getHeight() - Settle.HEIGHT) <= 1
                && Math.abs(stage.getRenderScaleX() - Win32.dpi(hwnd) / 96.0) < 0.01);
        var shown = new PauseTransition(Duration.millis(300));
        shown.setOnFinished(e -> {
            Win32.unhook(hook);
            Win32.place(hwnd, x, y, Settle.WIDTH, Settle.HEIGHT); // again, in case a DPI change moved or resized it
            var timer = new Timeline(new KeyFrame(Duration.millis(100), t -> {
                if (settle.ready()) write();
            }));
            timer.setCycleCount(Animation.INDEFINITE);
            timer.play();
        });
        shown.play();
    }

    static Label label(String text, Node field) {
        var l = new Label(text);
        l.setLabelFor(field);
        return l;
    }

    // Accessible text = the protocol label (else the control's own text), help and id = standard name. Not on a text
    // input: JavaFX reports a TextInputControl's accessible text as its value, so the field's label comes from
    // Label.setLabelFor alone, the usual JavaFX way
    Control part(String name, Control c, String label) {
        parts.put(name, c);
        c.setId(name);
        if (label != null && !(c instanceof TextInputControl)) c.setAccessibleText(label);
        c.setAccessibleHelp(name);
        return c;
    }

    static void add(Pane root, Control c, double x, double y, double w, double h) {
        c.relocate(x, y);
        c.setPrefSize(w, h);
        c.setMinSize(w, h);
        c.setMaxSize(w, h);
        root.getChildren().add(c);
    }

    void write() {
        if (!Win32.isVisible(hwnd)) return;
        var owner = stage.isFocused() ? stage.getScene().getFocusOwner() : null;
        String focused = "";
        for (var e : parts.entrySet()) {
            for (Node n = owner; n != null; n = n.getParent()) {
                if (n == e.getValue()) focused = e.getKey();
            }
        }
        int top = list.lookup(".virtual-flow") instanceof VirtualFlow<?> f && f.getFirstVisibleCell() != null
                ? f.getFirstVisibleCell().getIndex() : 0;
        var state = new Json()
                .put("singleLine", single.getText())
                .put("multiLine", StateFile.lines(multi.getText()))
                .put("counter", count)
                .put("listTop", Math.max(0, top))
                .put("slider", Math.round(slider.getValue()))
                .put("focused", focused);
        file.update(hwnd, state, rects());
    }

    // Scene coordinates are 96-DPI px from the client area's origin; the render scale gives physical px
    Json rects() {
        double sx = stage.getRenderScaleX(), sy = stage.getRenderScaleY();
        int[] o = Win32.clientOrigin(hwnd);
        var r = new Json();
        for (var e : parts.entrySet()) rect(r, e.getKey(), e.getValue(), o, sx, sy);
        var thumb = slider.lookup(".thumb");
        if (thumb != null) rect(r, "sliderThumb", thumb, o, sx, sy);
        return r;
    }

    static void rect(Json r, String name, Node n, int[] o, double sx, double sy) {
        Bounds b = n.localToScene(n.getLayoutBounds());
        r.rect(name, o[0] + b.getMinX() * sx, o[1] + b.getMinY() * sy, b.getWidth() * sx, b.getHeight() * sy); // edge by edge
    }
}
