#include "PackageCheck.h"

#include <QDir>
#include <QDirIterator>
#include <QGuiApplication>
#include <QLibraryInfo>
#include <QPluginLoader>
#include <QQmlApplicationEngine>
#include <QSqlDatabase>
#include <QTemporaryDir>
#include <QTimer>

#include <cstdio>

#include "Host.h"

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#endif

namespace {

QStringList g_problems;

void say(const QString &line)
{
    std::fputs((line + '\n').toUtf8().constData(), stdout);
    std::fflush(stdout);
}

// Every warning counts as a problem: a QML error, a missing module, a plugin
// Qt can't load.
void onMessage(QtMsgType type, const QMessageLogContext &, const QString &message)
{
    if (type == QtDebugMsg || type == QtInfoMsg)
        return;
    // The native Windows style asks Windows for its theme, which needs a real window.
    if (message.startsWith("OpenThemeData() failed"))
        return;
    // The check has no window, so there is no tray either. The app has one.
    if (message.contains("No native SystemTrayIcon implementation available")) {
        say("note:     a tray icon can't be checked without a window");
        return;
    }
    g_problems.append(message);
}

// Loads each DLL of the package, so one that needs a DLL that isn't there
// fails here and not on the user's computer. Nothing is created from them.
// A development build has only DLLs next to the exe; its other folders aren't its own.
void loadEveryDll(const QDir &folder, bool everyFolder)
{
#ifdef Q_OS_WIN
    // No "DLL not found" dialog.
    SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOOPENFILEERRORBOX);
    int loaded = 0;
    QDirIterator it(folder.absolutePath(), {"*.dll"}, QDir::Files,
                    everyFolder ? QDirIterator::Subdirectories : QDirIterator::NoIteratorFlags);
    while (it.hasNext()) {
        const QString path = QDir::toNativeSeparators(it.next());
        const QString name = QDir::toNativeSeparators(folder.relativeFilePath(path));
        if (LoadLibraryW(reinterpret_cast<const wchar_t *>(path.utf16()))) {
            ++loaded;
            continue;
        }
        const DWORD error = GetLastError();
        g_problems.append(QString("%1 doesn't load: %2%3")
                              .arg(name, qt_error_string(static_cast<int>(error)).trimmed(),
                                   error == ERROR_MOD_NOT_FOUND ? " (a DLL it needs is missing)" : ""));
    }
    say(QString("DLLs:     %1 load").arg(loaded));
#else
    Q_UNUSED(folder);
    Q_UNUSED(everyFolder);
#endif
}

// The plugin of the real platform is never used here (that would open a
// window), so ask Qt whether it accepts it.
void checkPlugin(const QString &file)
{
    const QString path = QDir(QLibraryInfo::path(QLibraryInfo::PluginsPath)).filePath(file);
    QPluginLoader loader(path);
    if (loader.load())
        say(QString("plugin:   %1 loads").arg(QDir::toNativeSeparators(file)));
    else
        g_problems.append(QString("%1: %2").arg(QDir::toNativeSeparators(path), loader.errorString()));
}

} // namespace

int packageCheck(int argc, char **argv)
{
    // Without a window, whatever the environment says.
    qputenv("QT_QPA_PLATFORM", "offscreen");
#ifdef Q_OS_WIN
    if (!qEnvironmentVariableIsSet("QT_QPA_FONTDIR"))
        qputenv("QT_QPA_FONTDIR", qgetenv("SystemRoot") + "\\Fonts");
#endif
    // Leave nothing behind: no compiled QML in the user's cache folder.
    qputenv("QML_DISABLE_DISK_CACHE", "1");
    qInstallMessageHandler(onMessage);

    QGuiApplication app(argc, argv);
    const QDir folder(QCoreApplication::applicationDirPath());
    say(QString("roc-qt check of %1").arg(QDir::toNativeSeparators(QCoreApplication::applicationFilePath())));
    say(QString("started in %1").arg(QDir::toNativeSeparators(QDir::currentPath())));

    QTemporaryDir data;
    bool started = false;
    bool packaged = false;
    {
        QQmlApplicationEngine engine;
        Host host(engine);
        host.setDataDir(data.path());
        started = host.start(staticApp());
        say(host.packaged() ? QString("layout:   package")
                            : QString("layout:   development build, the app is in %1")
                                  .arg(QDir::toNativeSeparators(host.projectDir().absolutePath())));
        packaged = host.packaged();
        if (started) {
            // Let the app do what it does when it starts.
            QTimer::singleShot(500, &app, &QCoreApplication::quit);
            app.exec();
            say(QString("QML:      %1 loaded")
                    .arg(packaged ? QString("%1 (in %2)").arg(Host::qmlUrl(host.qmlFile()).toString(), Host::PackageResources)
                              : QDir::toNativeSeparators(host.qmlFile())));
            const QStringList objects = host.objectSummaries();
            say(QString("Roc:      %1 object(s) answered").arg(objects.size()));
            for (const QString &line : objects)
                say("            " + line);
            if (objects.isEmpty())
                g_problems.append("Roc described no objects");
        } else {
            g_problems.append("the app didn't start");
        }
        if (host.typesFound())
            say(QString("types:    %1 found").arg(Host::TypeInfoFile));
        else
            g_problems.append(QString("%1 isn't next to the exe: QML has no slot methods or typed rows")
                                  .arg(Host::TypeInfoFile));
    }

    if (QSqlDatabase::isDriverAvailable("QSQLITE"))
        say("SQLite:   Qt lists the driver");
    else
        g_problems.append("Qt doesn't find the SQLite driver (the plugin qsqlite in sqldrivers)");
#ifdef Q_OS_WIN
    checkPlugin("platforms/qwindows.dll");
#else
    checkPlugin("platforms/libqxcb.so");
#endif
    loadEveryDll(folder, packaged);

    for (const QString &problem : std::as_const(g_problems))
        say("PROBLEM:  " + problem);
    say(g_problems.isEmpty() ? "roc-qt check: ok" : QString("roc-qt check: %1 problem(s)").arg(g_problems.size()));
    return g_problems.isEmpty() ? 0 : 1;
}
