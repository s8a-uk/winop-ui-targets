// Protocol 1 for the Qt targets (qt, qtquick). The contract itself (target.json, launch, duties, state file, standard
// screen) is PROTOCOL.md at the repository root: change it there first.
#pragma once

#include <QFile>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRectF>
#include <QScreen>
#include <QSize>
#include <QString>
#include <cmath>
#include <cstdlib>
#include <qt_windows.h>
#include <shellapi.h>

namespace winop
{

// The command line: every argument is a "--name value" pair: --state <path> --x <px> --y <px> [--name value ...]
struct TargetArgs
{
    QString statePath;
    int x = 0, y = 0;
};

// Writes the usage line to stderr: the inherited handle when there is one, else the console of the parent, if any
inline void printUsage(const wchar_t *exe)
{
    const QByteArray line = QStringLiteral("usage: %1 --state <path> --x <px> --y <px> [--name value ...]\n")
                                .arg(QString::fromWCharArray(exe))
                                .toUtf8();
    HANDLE h = GetStdHandle(STD_ERROR_HANDLE);
    bool own = false;
    if ((!h || h == INVALID_HANDLE_VALUE) && AttachConsole(ATTACH_PARENT_PROCESS))
    {
        h = CreateFileW(L"CONOUT$", GENERIC_WRITE, FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, 0, nullptr);
        own = true;
    }
    if (!h || h == INVALID_HANDLE_VALUE) return;
    DWORD written;
    WriteFile(h, line.constData(), DWORD(line.size()), &written, nullptr);
    if (own) CloseHandle(h);
}

// Parses the process's command line before Qt sees it. A missing or invalid --state/--x/--y, a name without a value or
// a name without "--" prints the usage line and returns false: the caller exits with 2 before creating any window
inline bool parseArgs(TargetArgs &a, const wchar_t *exe)
{
    int argc = 0;
    wchar_t **argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    bool ok = argv && argc % 2 == 1, hasState = false, hasX = false, hasY = false;
    for (int i = 1; ok && i + 1 < argc; i += 2)
    {
        const QString name = QString::fromWCharArray(argv[i]), value = QString::fromWCharArray(argv[i + 1]);
        if (!name.startsWith(QLatin1String("--")) || name.size() == 2) ok = false;
        else if (name == QLatin1String("--state")) hasState = !(a.statePath = value).isEmpty();
        else if (name == QLatin1String("--x")) a.x = value.toInt(&hasX);
        else if (name == QLatin1String("--y")) a.y = value.toInt(&hasY);
    }
    LocalFree(argv);
    ok = ok && hasState && hasX && hasY;
    if (!ok) printUsage(exe);
    return ok;
}

// Physical screen px -> Qt's device-independent desktop coordinates: the QScreen of that monitor maps its native origin to
// its logical origin and scales the rest by its devicePixelRatio
inline QPoint logicalPoint(int x, int y)
{
    MONITORINFOEXW mi = {};
    mi.cbSize = sizeof mi;
    if (!GetMonitorInfoW(MonitorFromPoint(POINT{ x, y }, MONITOR_DEFAULTTONEAREST), &mi)) return QPoint(x, y);
    const QString device = QString::fromWCharArray(mi.szDevice);
    QScreen *screen = QGuiApplication::primaryScreen();
    for (QScreen *s : QGuiApplication::screens())
        if (s->name() == device) screen = s;
    const qreal dpr = screen->devicePixelRatio();
    return screen->geometry().topLeft()
           + QPoint(qRound((x - mi.rcMonitor.left) / dpr), qRound((y - mi.rcMonitor.top) / dpr));
}

// [x, y, w, h] in physical screen px of a rect given in the window's client coordinates (device-independent px), rounded
// edge by edge, half away from zero
inline QJsonArray physicalRect(HWND hwnd, const QRectF &r, qreal dpr)
{
    POINT o = { 0, 0 };
    ClientToScreen(hwnd, &o);
    const long left = std::lround(r.left() * dpr), top = std::lround(r.top() * dpr);
    const long right = std::lround((r.left() + r.width()) * dpr), bottom = std::lround((r.top() + r.height()) * dpr);
    return QJsonArray{ qint64(o.x + left), qint64(o.y + top), qint64(right - left), qint64(bottom - top) };
}

// Puts the window frame's top-left at physical (x, y) and tells when the window has settled there
class Placement
{
public:
    Placement(int x, int y) : x(x), y(y) {}

    // Called after show() and then on every tick. Until the window is visible at (x, y) with the native client size of
    // its Qt size, corrects the native position (Qt rounds logical coordinates; frame margins; a DPI change on the way)
    // and returns false. From then on returns true and leaves the window alone
    bool settled(HWND h, const QSize &clientSize, qreal dpr)
    {
        if (done) return true;
        RECT w, c;
        if (!IsWindowVisible(h) || !GetWindowRect(h, &w) || !GetClientRect(h, &c)) return false;
        if (w.left != x || w.top != y)
        {
            SetWindowPos(h, nullptr, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
            return false;
        }
        done = std::abs(c.right - std::lround(clientSize.width() * dpr)) <= 1
               && std::abs(c.bottom - std::lround(clientSize.height() * dpr)) <= 1;
        return done;
    }

private:
    int x, y;
    bool done = false;
};

// Writes the state file when something changed: <path>.tmp, then rename over <path>, UTF-8 without BOM
class StateFile
{
public:
    StateFile(const QString &path, const char *target) : path(path), target(QLatin1String(target)) {}

    void write(HWND hwnd, bool ready, const QJsonObject &state, const QJsonObject &rects)
    {
        QJsonObject body{ { "ready", ready }, { "state", state }, { "rects", rects } };
        const QByteArray bodyText = QJsonDocument(body).toJson(QJsonDocument::Compact);
        if (bodyText == lastBody) return;

        body.insert("protocol", 1);
        body.insert("target", target);
        body.insert("pid", static_cast<qint64>(GetCurrentProcessId()));
        body.insert("hwnd", static_cast<qint64>(reinterpret_cast<quintptr>(hwnd)));
        body.insert("seq", seq + 1);
        const QByteArray text = QJsonDocument(body).toJson(QJsonDocument::Compact); // UTF-8, no BOM

        const QString tmp = path + QStringLiteral(".tmp");
        QFile f(tmp);
        bool ok = f.open(QIODevice::WriteOnly | QIODevice::Truncate) && f.write(text) == text.size();
        f.close();
        // A failed write or rename (a reader holds the file) is retried on the next tick
        if (ok && MoveFileExW(reinterpret_cast<LPCWSTR>(tmp.utf16()), reinterpret_cast<LPCWSTR>(path.utf16()),
                              MOVEFILE_REPLACE_EXISTING))
        {
            lastBody = bodyText;
            seq++;
        }
    }

private:
    QString path, target;
    QByteArray lastBody;
    qint64 seq = 0;
};

} // namespace winop
