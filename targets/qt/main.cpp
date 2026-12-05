// Qt Widgets standard screen (protocol: PROTOCOL.md). QtTarget.exe --state <path> --x <px> --y <px>
// Qt 6 makes the process PerMonitorV2 DPI aware itself. Widget geometry is in device-independent px (96 DPI); the state
// file converts it to physical px through the native window (shared/qt/target_protocol.h).
// AutomationId: Qt's UIA bridge uses QAccessible::Identifier (QWidget::accessibleIdentifier) when set, else a dotted
// objectName path ("a.b.singleLine"), so every standard control gets its standard name as accessibleIdentifier.
#include "target_protocol.h"
#include <QApplication>
#include <QLabel>
#include <QLineEdit>
#include <QListWidget>
#include <QPlainTextEdit>
#include <QPushButton>
#include <QSlider>
#include <QStyle>
#include <QStyleOptionSlider>
#include <QTimer>
#include <QWidget>

// Exposes the handle rect, which needs the protected initStyleOption
class Slider : public QSlider
{
public:
    using QSlider::QSlider;
    QRect thumb() const
    {
        QStyleOptionSlider o;
        initStyleOption(&o);
        return style()->subControlRect(QStyle::CC_Slider, &o, QStyle::SC_SliderHandle, this);
    }
};

class StandardWindow : public QWidget
{
public:
    explicit StandardWindow(const winop::TargetArgs &args) : placement(args.x, args.y), stateFile(args.statePath, "qt")
    {
        setWindowTitle(QStringLiteral("WinOp Test Target - Qt"));
        resize(420, 560); // client area, device-independent px
        setAttribute(Qt::WA_ShowWithoutActivating); // SW_SHOWNOACTIVATE: the user's typing must not go to a test window

        // Created in tab order; each label precedes its field and is its buddy. Layout in 96-DPI px as the Win32 target
        label(QStringLiteral("Single line"), 10, 10, single);
        place(single, "singleLine", 10, 30, 400, 24);
        single->setAccessibleName(QStringLiteral("Single line"));

        label(QStringLiteral("Multi line"), 10, 64, multi);
        place(multi, "multiLine", 10, 84, 400, 72);
        multi->setAccessibleName(QStringLiteral("Multi line"));
        multi->setTabChangesFocus(true); // Enter is a newline, Tab moves on
        multi->setLineWrapMode(QPlainTextEdit::WidgetWidth);

        place(button, "incrementButton", 10, 166, 120, 30);
        connect(button, &QPushButton::clicked, this, [this] { counterLabel->setText(QStringLiteral("Count: %1").arg(++count)); });

        place(counterLabel, "counterLabel", 10, 206, 200, 20);

        label(QStringLiteral("Items"), 10, 236, list);
        place(list, "itemList", 10, 256, 400, 140);
        list->setAccessibleName(QStringLiteral("Items"));
        // The windows11 style pads rows to ~30 px; 17 px rows show about 8 as a Win32 list box does
        list->setUniformItemSizes(true);
        for (int i = 1; i <= 200; i++)
        {
            auto *item = new QListWidgetItem(QStringLiteral("Item %1").arg(i, 3, 10, QLatin1Char('0')), list);
            item->setSizeHint(QSize(0, 17));
        }

        label(QStringLiteral("Value"), 10, 406, slider);
        place(slider, "slider", 10, 426, 400, 45);
        slider->setAccessibleName(QStringLiteral("Value"));
        slider->setRange(0, 100);
        slider->setValue(0);
        slider->setTickPosition(QSlider::TicksBelow);
        slider->setTickInterval(10);
        slider->setFocusPolicy(Qt::StrongFocus);

        setTabOrder({ single, multi, button, list, slider });
        connect(&timer, &QTimer::timeout, this, &StandardWindow::writeState);
    }

    // Places the frame's top-left at physical (x, y) and shows the window without activating it
    void showAt(int x, int y)
    {
        move(winop::logicalPoint(x, y)); // puts the window on the right screen, so it is created at that screen's DPI
        show();
        writeState(); // the placement corrects the exact physical position (rounding, frame margins)
        timer.start(100);
    }

private:
    QLineEdit *single = new QLineEdit(this);
    QPlainTextEdit *multi = new QPlainTextEdit(this);
    QPushButton *button = new QPushButton(QStringLiteral("Increment"), this);
    QLabel *counterLabel = new QLabel(QStringLiteral("Count: 0"), this);
    QListWidget *list = new QListWidget(this);
    Slider *slider = new Slider(Qt::Horizontal, this);
    QTimer timer;
    winop::Placement placement;
    winop::StateFile stateFile;
    int count = 0;

    HWND hwnd() const { return reinterpret_cast<HWND>(winId()); }

    void label(const QString &text, int x, int y, QWidget *buddy)
    {
        auto *l = new QLabel(text, this);
        l->setGeometry(x, y, 200, 20);
        l->setBuddy(buddy);
    }

    void place(QWidget *w, const char *name, int x, int y, int width, int height)
    {
        w->setObjectName(QLatin1String(name));
        w->setAccessibleIdentifier(QLatin1String(name));
        w->setGeometry(x, y, width, height);
    }

    // [x, y, w, h] in physical screen px of a rect given in this window's client coordinates
    QJsonArray physical(const QRect &r) const { return winop::physicalRect(hwnd(), QRectF(r), devicePixelRatioF()); }

    QJsonArray rectOf(const QWidget *w) const { return physical(QRect(w->mapTo(this, QPoint(0, 0)), w->size())); }

    QString focusedName() const
    {
        const QWidget *f = QApplication::focusWidget();
        if (!f || !isActiveWindow()) return QString();
        for (const QWidget *w : std::initializer_list<const QWidget *>{ single, multi, button, counterLabel, list, slider })
            if (w == f || w->isAncestorOf(f)) return w->objectName();
        return QString();
    }

    int listTop() const
    {
        const QModelIndex i = list->indexAt(QPoint(1, 1));
        return i.isValid() ? i.row() : 0;
    }

    // Every 100 ms: writes <path>.tmp and renames it over <path> when the body changed
    void writeState()
    {
        QJsonObject state{
            { "singleLine", single->text() },
            { "multiLine", multi->toPlainText() }, // paragraphs are separated by \n
            { "counter", count },
            { "listTop", listTop() },
            { "slider", slider->value() },
            { "focused", focusedName() },
        };
        const QRect t = slider->thumb();
        QJsonObject rects{
            { "singleLine", rectOf(single) },
            { "multiLine", rectOf(multi) },
            { "incrementButton", rectOf(button) },
            { "counterLabel", rectOf(counterLabel) },
            { "itemList", rectOf(list) },
            { "slider", rectOf(slider) },
            { "sliderThumb", physical(QRect(slider->mapTo(this, t.topLeft()), t.size())) },
        };
        // ready once the window is visible at its final place and size
        const bool ready = placement.settled(hwnd(), size(), devicePixelRatioF());
        stateFile.write(hwnd(), ready, state, rects);
    }
};

int main(int argc, char *argv[])
{
    winop::TargetArgs args;
    if (!winop::parseArgs(args, L"QtTarget.exe")) return 2; // before any window

    QApplication app(argc, argv); // closing the last window (WM_CLOSE) quits
    StandardWindow w(args);
    w.showAt(args.x, args.y);
    return app.exec();
}
