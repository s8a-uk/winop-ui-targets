// Qt Quick standard screen (protocol: PROTOCOL.md). QtQuickTarget.exe --state <path> --x <px> --y <px>
// The screen is Main.qml, compiled into the exe (qt_add_qml_module); this host shows it and writes the state file.
// Qt 6 makes the process PerMonitorV2 DPI aware itself. Item geometry is in device-independent px (96 DPI); the state
// file converts it to physical px through the native window (shared/qt/target_protocol.h).
// AutomationId: Qt's UIA bridge uses QAccessible::Identifier, which Qt Quick takes from Accessible.id (else a dotted
// objectName path), so every standard control gets its standard name as Accessible.id in Main.qml.
#include "target_protocol.h"
#include <QQmlApplicationEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>

class StateWriter : public QObject
{
public:
    StateWriter(QQuickWindow *window, const winop::TargetArgs &args)
        : window(window), placement(args.x, args.y), stateFile(args.statePath, "qtquick")
    {
        for (const char *name : { "singleLine", "multiLine", "incrementButton", "counterLabel", "itemList", "slider" })
        {
            QQuickItem *item = window->findChild<QQuickItem *>(QLatin1String(name));
            if (!item) qFatal("Main.qml has no item %s", name);
            items.append(item);
        }
        multiLineView = window->findChild<QQuickItem *>(QStringLiteral("multiLineView"));
        if (!multiLineView) qFatal("Main.qml has no item multiLineView");
        connect(&timer, &QTimer::timeout, this, &StateWriter::writeState);
    }

    // Places the frame's top-left at physical (x, y) and shows the window without activating it
    void showAt(int x, int y)
    {
        window->setFramePosition(winop::logicalPoint(x, y)); // the right screen, so the window is created at that screen's DPI
        // QWindow has no Qt::WA_ShowWithoutActivating; the Windows platform plugin reads this property (QWidget sets it for
        // that attribute) and shows with SW_SHOWNOACTIVATE. Qt::WindowDoesNotAcceptFocus would keep the window unfocusable.
        window->setProperty("_q_showWithoutActivating", true);
        window->show();
        writeState(); // the placement corrects the exact physical position (rounding, frame margins)
        timer.start(100);
    }

private:
    QQuickWindow *window;
    QList<QQuickItem *> items; // in standard order
    QQuickItem *multiLineView; // the visible 4-row box around the multiLine editor
    QTimer timer;
    winop::Placement placement;
    winop::StateFile stateFile;

    HWND hwnd() const { return reinterpret_cast<HWND>(window->winId()); }
    QQuickItem *item(const char *name) const
    {
        for (QQuickItem *i : items)
            if (i->objectName() == QLatin1String(name)) return i;
        return nullptr;
    }

    // [x, y, w, h] in physical screen px of an item: scene (= client) coordinates scaled by the window's
    // devicePixelRatio, offset by the native client origin
    QJsonArray rectOf(const QQuickItem *i) const
    {
        return winop::physicalRect(hwnd(), i->mapRectToScene(QRectF(0, 0, i->width(), i->height())),
                                   window->devicePixelRatio());
    }

    // Standard name of the item holding active focus, "" when the window is not the focus window
    QString focusedName() const
    {
        if (QGuiApplication::focusWindow() != window) return QString();
        for (const QQuickItem *f = window->activeFocusItem(); f; f = f->parentItem())
            if (items.contains(f)) return f->objectName();
        return QString();
    }

    // Index of the first visible row of the list
    int listTop() const
    {
        QQuickItem *list = item("itemList");
        int index = -1;
        QMetaObject::invokeMethod(list, "indexAt", Q_RETURN_ARG(int, index), Q_ARG(qreal, 1),
                                  Q_ARG(qreal, list->property("contentY").toReal() + 1));
        return index < 0 ? 0 : index;
    }

    // Every 100 ms: writes <path>.tmp and renames it over <path> when the body changed
    void writeState()
    {
        QQuickItem *slider = item("slider");
        QJsonObject state{
            { "singleLine", item("singleLine")->property("text").toString() },
            { "multiLine", item("multiLine")->property("text").toString() }, // plain text: lines separated by \n
            { "counter", window->property("counter").toInt() },
            { "listTop", listTop() },
            { "slider", qRound(slider->property("value").toReal()) },
            { "focused", focusedName() },
        };
        QJsonObject rects;
        for (QQuickItem *i : items)
            rects.insert(i->objectName(), rectOf(i == item("multiLine") ? multiLineView : i));
        if (auto *thumb = slider->property("handle").value<QQuickItem *>()) rects.insert("sliderThumb", rectOf(thumb));

        // ready once the window is visible at its final place and size
        const bool ready = placement.settled(hwnd(), window->size(), window->devicePixelRatio());
        stateFile.write(hwnd(), ready, state, rects);
    }
};

int main(int argc, char *argv[])
{
    winop::TargetArgs args;
    if (!winop::parseArgs(args, L"QtQuickTarget.exe")) return 2; // before any window

    QGuiApplication app(argc, argv); // closing the last window (WM_CLOSE) quits
    QQmlApplicationEngine engine;
    engine.loadFromModule("WinOpQtQuick", "Main"); // from the exe's resources
    auto *window = engine.rootObjects().isEmpty() ? nullptr : qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (!window) return 3;

    StateWriter writer(window, args);
    writer.showAt(args.x, args.y);
    return app.exec();
}
