// The hot-reload dev host (roc_qt_dev.exe), started by `roc-qt dev`. It owns
// Qt and the QObjects; the app is a DLL (platform/dev.roc + shim.lib) that is
// swapped for each new build:
//
// - A save in a watched .roc folder (or Ctrl+R) runs the build command, then
//   loads the new DLL and calls Host::reload: the state survives if every
//   object's snapshot parses into the new code's state types, else the whole
//   app starts fresh. The QML is kept unless an object changed shape.
// - A save of a QML file (or F5) reloads the QML only.
// - A save of a text in the app's i18n folder (--watch-i18n) makes the texts
//   again (--translate, `roc-qt translations`) and loads them: the window
//   shows them at once, in the language it has; the state stays.
// - Ctrl+Shift+R exits with 82; `roc-qt dev` then rebuilds everything, the
//   C++ host included, and starts again with fresh state.
//
// With --check, the app's QML files are also run through qmllint after every
// reload, so mistakes the engine only notices when a binding runs are printed
// right away. `roc-qt build` uses the same check (--types-only --check) to fail
// the build.
//
// With --docs, the app's Roc types are read with every build (DocsProbe.h), for
// the slot methods and row types QML gets.
//
// Each build is loaded from its own copy (build/loaded/), so the next build can
// overwrite the DLL. After a reload nothing uses the old copy any more (Host::reload), and it is
// unloaded and deleted.

#include <QCommandLineParser>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QFont>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QLibrary>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QThread>
#include <QTimer>
#include <QWindow>

#include <cstdio>
#include <cstring>
#include <future>
#include <memory>
#include <vector>

#include "DocsProbe.h"
#include "Translations.h"
#include "Host.h"
#include "UiScript.h"
#include "dev_api.h"

extern "C" {
void *roc_alloc(size_t length, size_t alignment);
void roc_dealloc(void *ptr, size_t alignment);
void *roc_realloc(void *ptr, size_t new_length, size_t alignment);
void roc_dbg(const uint8_t *bytes, size_t len);
void roc_expect_failed(const uint8_t *bytes, size_t len);
void roc_crashed(const uint8_t *bytes, size_t len);
}

namespace {

constexpr int RestartExitCode = 82;
constexpr int ProblemsExitCode = 3; // --types-only --check

// runtime.cpp's definitions, handed to every DLL generation.
const RocQtHostApi g_hostApi = {
    ROC_QT_DEV_API_VERSION,
    roc_alloc,
    roc_dealloc,
    roc_realloc,
    roc_dbg,
    roc_expect_failed,
    roc_crashed,
    roc_qt_host_post,
    roc_qt_host_wait,
    roc_qt_log_error,
    roc_qt_sqlite_execute,
    roc_qt_sqlite_query,
    roc_qt_sqlite_start,
    roc_qt_sqlite_cancel,
    roc_qt_file_write,
    roc_qt_service_call,
    roc_qt_service_start,
    roc_qt_service_tell,
    roc_qt_service_stop,
    roc_qt_host_token,
    roc_qt_host_token_stat,
};

struct Options
{
    QString dll;
    QString buildCommand;
    QStringList rocDirs;
    QString checkCommand;
    QString mainRoc; // to read the types of; may be empty
    QString i18nDir;          // the app's texts (`<app>/i18n`); may not exist
    QString translateCommand; // makes Tr.roc, Tr.qml and the .qm files from them
};

class DevSession : public QObject
{
public:
    DevSession(Host &host, Options options) : m_host(host), m_options(std::move(options)) {}

    // `roc-qt types`: describe the app to the QML tools and stop.
    bool writeTypes()
    {
        m_loaded = load();
        startProbe();
        saveTypes();
        return m_loaded && m_host.writeTypes(m_loaded->api) && m_typeProblems.isEmpty();
    }

    // Check the QML against the types just written; the problems go to stderr.
    int checkQml()
    {
        if (m_options.checkCommand.isEmpty())
            return 0;
        QProcess check;
        const qsizetype files = prepareCheck(check);
        check.start();
        if (!check.waitForStarted() || !check.waitForFinished(-1) || check.exitStatus() != QProcess::NormalExit) {
            qCritical("roc-qt: couldn't check the QML: %s", qPrintable(check.errorString()));
            return 1;
        }
        if (check.exitCode() != 0)
            return ProblemsExitCode;
        qInfo("roc-qt: no problems in %lld QML file(s)", static_cast<long long>(files));
        return 0;
    }

    bool start()
    {
        m_loaded = load();
        if (!m_loaded)
            return false;
        startProbe();
        saveTypes();
        if (!m_typeProblems.isEmpty())
            return false;
        refreshTexts();
        m_host.setDevMode(true);
        if (!m_host.start(m_loaded->api))
            return false;

        QGuiApplication::instance()->installEventFilter(this);
        m_qmlDebounce.setSingleShot(true);
        m_qmlDebounce.setInterval(100);
        connect(&m_qmlDebounce, &QTimer::timeout, this, [this] { reloadQml(); });
        m_rocDebounce.setSingleShot(true);
        m_rocDebounce.setInterval(300);
        connect(&m_rocDebounce, &QTimer::timeout, this, [this] {
            // Directory events also fire for other files (the SQLite database
            // lives next to the app): build only if a .roc file changed.
            if (rocStamp() == m_builtStamp)
                watchRoc();
            else
                rebuild();
        });
        connect(&m_qmlWatcher, &QFileSystemWatcher::fileChanged, &m_qmlDebounce, qOverload<>(&QTimer::start));
        connect(&m_qmlWatcher, &QFileSystemWatcher::directoryChanged, &m_qmlDebounce, qOverload<>(&QTimer::start));
        connect(&m_rocWatcher, &QFileSystemWatcher::fileChanged, &m_rocDebounce, qOverload<>(&QTimer::start));
        connect(&m_rocWatcher, &QFileSystemWatcher::directoryChanged, &m_rocDebounce, qOverload<>(&QTimer::start));
        watchQml();
        watchRoc();
        m_builtStamp = rocStamp();
        watchTexts();
        checkQmlLater();
        qInfo("roc-qt dev: watching QML in %s and Roc in %s. Ctrl+R: rebuild Roc, F5: reload QML, "
              "Ctrl+Shift+R: restart",
              qPrintable(QDir::toNativeSeparators(qmlDir())), qPrintable(m_options.rocDirs.join(", ")));
        return true;
    }

protected:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (event->type() == QEvent::KeyPress && qobject_cast<QWindow *>(watched)) {
            const auto *key = static_cast<QKeyEvent *>(event);
            const auto mods = key->modifiers();
            if (key->key() == Qt::Key_R && mods == (Qt::ControlModifier | Qt::ShiftModifier)) {
                qInfo("roc-qt dev: Ctrl+Shift+R, restarting");
                QCoreApplication::exit(RestartExitCode);
                return true;
            }
            if (key->key() == Qt::Key_R && mods == Qt::ControlModifier && !key->isAutoRepeat()) {
                rebuild();
                return true;
            }
            if (key->key() == Qt::Key_F5 && mods == Qt::NoModifier) {
                reloadQml();
                return true;
            }
        }
        return QObject::eventFilter(watched, event);
    }

private:
    void startProbe()
    {
        if (!m_options.mainRoc.isEmpty())
            m_probe = std::async(std::launch::async, probeTypes, m_options.mainRoc);
    }

    // Waits for the probe and puts the types where the host looks for them.
    // Without them the app still works, only through `send`: better than
    // methods for slots that may be gone.
    void saveTypes()
    {
        if (!m_probe.valid())
            return;
        const ProbedTypes types = m_probe.get();
        // Said at each build; only the first one stops the session.
        m_typeProblems = types.problemsAllowed ? QStringList() : types.problems;
        for (const QString &problem : types.problems)
            if (types.problemsAllowed)
                qWarning("roc-qt: %s (allowed in main.roc)", qPrintable(problem));
            else
                qCritical("roc-qt: %s", qPrintable(problem));
        const QDir build(QFileInfo(m_options.mainRoc).absoluteDir().filePath("build"));
        QFile file(build.filePath(Host::TypeInfoFile));
        if (types.json.isEmpty()) {
            qWarning("roc-qt: no typed slots, the Roc types couldn't be read: %s", qPrintable(types.error));
            file.remove();
        } else if (!build.mkpath(".") || !file.open(QIODevice::WriteOnly) || file.write(types.json) < 0) {
            qWarning("roc-qt: can't write %s", qPrintable(file.fileName()));
        }
    }

    // `check` set up for every QML file of the app; returns how many.
    qsizetype prepareCheck(QProcess &check) const
    {
        QStringList command = QProcess::splitCommand(m_options.checkCommand);
        check.setProgram(command.takeFirst());
        // Also the copies of the QML in here, if the main file is in the app folder.
        const QString build = QDir::cleanPath(m_host.projectDir().absoluteFilePath("build")) + '/';
        QStringList files;
        QDirIterator it(qmlDir(), {"*.qml"}, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString file = it.next();
            if (!file.startsWith(build))
                files.append(file);
        }
        files.sort();
        check.setArguments(command + files);
        check.setProcessChannelMode(QProcess::ForwardedChannels);
        return files.size();
    }

    // The same without waiting; a newer reload replaces a check still running.
    void checkQmlLater()
    {
        if (m_options.checkCommand.isEmpty())
            return;
        m_check = std::make_unique<QProcess>();
        prepareCheck(*m_check);
        connect(m_check.get(), &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart)
                qWarning("roc-qt dev: couldn't check the QML: %s", qPrintable(m_check->errorString()));
        });
        m_check->start();
    }

    QString qmlDir() const { return QFileInfo(m_host.qmlFile()).absolutePath(); }

    // Editors often save by replacing the file, which drops it from the
    // watcher: add whatever isn't watched (any more) after each change.
    // Re-adding paths still watched reports spurious changes on Windows.
    static void watchAll(QFileSystemWatcher &watcher, const QStringList &dirs, const QStringList &patterns)
    {
        QStringList paths;
        for (const QString &d : dirs) {
            const QDir dir(d);
            paths.append(dir.absolutePath());
            for (const QFileInfo &file : dir.entryInfoList(patterns, QDir::Files))
                if (!file.fileName().startsWith(ProbeFilePrefix))
                    paths.append(file.absoluteFilePath());
        }
        const QStringList watched = watcher.files() + watcher.directories();
        paths.removeIf([&](const QString &path) { return watched.contains(path); });
        if (!paths.isEmpty())
            watcher.addPaths(paths);
    }
    void watchQml() { watchAll(m_qmlWatcher, {qmlDir()}, {"*.qml", "*.js"}); }
    void watchRoc() { watchAll(m_rocWatcher, m_options.rocDirs, {"*.roc"}); }

    // The app's texts (`i18n/*.txt`): a save makes Tr.roc, Tr.qml and the .qm
    // files again (`roc-qt translations`), then the translators are loaded
    // again and the window retranslated. A file is only written when it
    // changes, so a new or renamed text rebuilds the Roc (Tr.roc is watched with
    // the rest) and reloads the QML (Tr.qml), and a changed text does neither.
    void watchTexts()
    {
        if (m_options.i18nDir.isEmpty() || m_options.translateCommand.isEmpty() || !QDir(m_options.i18nDir).exists())
            return;
        if (m_textsStamp.isEmpty()) {
            m_textsStamp = textsStamp();
            m_textsDebounce.setSingleShot(true);
            m_textsDebounce.setInterval(300);
            connect(&m_textsDebounce, &QTimer::timeout, this, [this] {
                if (textsStamp() == m_textsStamp)
                    watchTexts();
                else
                    translate();
            });
            connect(&m_textsWatcher, &QFileSystemWatcher::fileChanged, &m_textsDebounce, qOverload<>(&QTimer::start));
            connect(&m_textsWatcher, &QFileSystemWatcher::directoryChanged, &m_textsDebounce, qOverload<>(&QTimer::start));
            qInfo("roc-qt dev: watching the texts in %s", qPrintable(QDir::toNativeSeparators(m_options.i18nDir)));
        }
        watchAll(m_textsWatcher, {m_options.i18nDir}, {"*.txt"});
    }

    QString textsStamp() const
    {
        QStringList parts;
        for (const QFileInfo &file : QDir(m_options.i18nDir).entryInfoList({"*.txt"}, QDir::Files, QDir::Name))
            parts.append(QString("%1|%2|%3").arg(file.fileName()).arg(file.lastModified().toMSecsSinceEpoch()).arg(file.size()));
        return parts.join('\n');
    }

    // What the texts were last made from, so that a start after they changed
    // (edited while `dev` didn't run, or put back by a UI test) makes them again.
    QString textsStampFile() const { return m_host.projectDir().filePath("build/i18n/texts.stamp"); }

    void saveTextsStamp() const
    {
        QFile file(textsStampFile());
        if (QDir().mkpath(QFileInfo(file).absolutePath()) && file.open(QIODevice::WriteOnly))
            file.write(textsStamp().toUtf8());
    }

    // At the start, before the QML loads: the texts as they are now, if they
    // aren't what the files the app loads were made from.
    void refreshTexts()
    {
        if (m_options.i18nDir.isEmpty() || m_options.translateCommand.isEmpty() || !QDir(m_options.i18nDir).exists())
            return;
        QFile file(textsStampFile());
        if (file.open(QIODevice::ReadOnly) && QString::fromUtf8(file.readAll()) == textsStamp())
            return;
        file.close();
        QProcess run;
        QStringList command = QProcess::splitCommand(m_options.translateCommand);
        run.setProgram(command.takeFirst());
        run.setArguments(command);
        run.setProcessChannelMode(QProcess::ForwardedChannels);
        run.start();
        if (run.waitForFinished(120000) && run.exitStatus() == QProcess::NormalExit && run.exitCode() == 0)
            saveTextsStamp();
        else
            qWarning("roc-qt dev: the texts have problems (above); the app starts with the ones it had");
    }

    // In the background: the window goes on while the CLI runs.
    void translate()
    {
        if (m_translate) {
            m_textsAgain = true;
            return;
        }
        m_textsStamp = textsStamp();
        qInfo("roc-qt dev: the texts changed, making them again");
        m_translate = std::make_unique<QProcess>();
        QStringList command = QProcess::splitCommand(m_options.translateCommand);
        m_translate->setProgram(command.takeFirst());
        m_translate->setArguments(command);
        m_translate->setProcessChannelMode(QProcess::ForwardedChannels);
        connect(m_translate.get(), &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
            if (status == QProcess::NormalExit && code == 0) {
                translations::reload();
                saveTextsStamp();
                qInfo("roc-qt dev: texts reloaded");
            } else {
                qWarning("roc-qt dev: the texts have problems (above); the app keeps the ones it had");
            }
            m_translate.release()->deleteLater();
            watchTexts();
            if (std::exchange(m_textsAgain, false))
                translate();
        });
        connect(m_translate.get(), &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error != QProcess::FailedToStart)
                return;
            qWarning("roc-qt dev: couldn't make the texts: %s", qPrintable(m_translate->errorString()));
            m_translate.release()->deleteLater();
            watchTexts();
        });
        m_translate->start();
    }

    QString rocStamp() const
    {
        QStringList parts;
        for (const QString &d : m_options.rocDirs)
            for (const QFileInfo &file : QDir(d).entryInfoList({"*.roc"}, QDir::Files, QDir::Name))
                if (!file.fileName().startsWith(ProbeFilePrefix))
                    parts.append(QString("%1|%2|%3")
                                 .arg(file.absoluteFilePath())
                                 .arg(file.lastModified().toMSecsSinceEpoch())
                                 .arg(file.size()));
        return parts.join('\n');
    }

    void reloadQml()
    {
        QElapsedTimer timer;
        timer.start();
        m_host.reloadQml();
        watchQml();
        qInfo("roc-qt dev: QML reloaded in %lld ms", static_cast<long long>(timer.elapsed()));
        checkQmlLater();
    }

    // A copy of the DLL per generation, so the build can overwrite the original.
    // Stays loaded until `unload`.
    struct Loaded
    {
        QLibrary library;
        RocAppApi api;

        void unload()
        {
            if (library.unload())
                QFile::remove(library.fileName());
            else
                qWarning("roc-qt dev: cannot unload %s", qPrintable(library.errorString()));
        }
    };
    std::unique_ptr<Loaded> load()
    {
        const QFileInfo built(m_options.dll);
        if (!built.exists()) {
            qCritical("roc-qt dev: %s doesn't exist", qPrintable(m_options.dll));
            return nullptr;
        }
        QDir loadedDir(built.absolutePath() + "/loaded");
        loadedDir.mkpath(".");
        if (m_generation == 0) {
            // Copies from earlier sessions; any still loaded elsewhere stay.
            for (const QString &stale : loadedDir.entryList({"*." + built.suffix()}, QDir::Files))
                loadedDir.remove(stale);
        }
        const QString copy = loadedDir.filePath(QString("%1-%2-%3.%4")
                                                    .arg(built.completeBaseName())
                                                    .arg(QCoreApplication::applicationPid())
                                                    .arg(++m_generation)
                                                    .arg(built.suffix()));
        QFile::remove(copy);
        if (!QFile::copy(built.absoluteFilePath(), copy)) {
            qCritical("roc-qt dev: cannot copy %s to %s", qPrintable(built.absoluteFilePath()), qPrintable(copy));
            return nullptr;
        }
        auto loaded = std::make_unique<Loaded>();
        QLibrary &library = loaded->library;
        library.setFileName(copy);
        if (!library.load()) {
            qCritical("roc-qt dev: %s", qPrintable(library.errorString()));
            return nullptr;
        }
        auto attach = reinterpret_cast<RocQtAttachFn>(library.resolve("roc_qt_dev_attach"));
        const RocQtAppApi *api = attach ? attach(&g_hostApi) : nullptr;
        if (!api) {
            qCritical("roc-qt dev: %s has no roc_qt_dev_attach or another dev API version; restart with "
                      "Ctrl+Shift+R to rebuild the dev host",
                      qPrintable(copy));
            loaded->unload();
            return nullptr;
        }
        loaded->api = api->app;
        return loaded;
    }

    void rebuild()
    {
        watchRoc();
        if (m_options.buildCommand.trimmed().isEmpty()) {
            reloadRoc();
            return;
        }
        if (m_build) {
            m_buildAgain = true; // saved during a build: build once more after it
            return;
        }
        qInfo("roc-qt dev: building");
        m_builtStamp = rocStamp();
        m_build = new QProcess(this);
        m_build->setProcessChannelMode(QProcess::ForwardedChannels);
        m_buildTimer.start();
        startProbe(); // meanwhile
        connect(m_build, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
            const qint64 ms = m_buildTimer.elapsed();
            m_build->deleteLater();
            m_build = nullptr;
            // roc exits with 2 when the build succeeded with warnings.
            if (status != QProcess::NormalExit || (code != 0 && code != 2))
                qWarning("roc-qt dev: build failed (exit %d) after %lld ms; the last good build keeps running", code,
                         static_cast<long long>(ms));
            else {
                qInfo("roc-qt dev: built in %lld ms", static_cast<long long>(ms));
                saveTypes();
                reloadRoc();
            }
            if (m_buildAgain) {
                m_buildAgain = false;
                rebuild();
            }
        });
        QStringList command = QProcess::splitCommand(m_options.buildCommand);
        m_build->setProgram(command.takeFirst());
        m_build->setArguments(command);
        m_build->start();
    }

    void reloadRoc()
    {
        QElapsedTimer timer;
        timer.start();
        std::unique_ptr<Loaded> loaded = load();
        if (!loaded)
            return;
        const Host::ReloadResult result = m_host.reload(loaded->api);
        m_loaded.swap(loaded);
        loaded->unload(); // the old one
        watchQml();
        qInfo("roc-qt dev: Roc reloaded in %lld ms: %s%s", static_cast<long long>(timer.elapsed()),
              result.newFields ? "state kept, new fields have their initial values"
              : result.stateKept ? "state kept"
                               : "FRESH STATE (an object's state doesn't parse into its new state type)",
              result.qmlReloaded ? ", objects changed shape so they and the QML were rebuilt" : "");
        if (result.qmlReloaded)
            checkQmlLater();
    }

    Host &m_host;
    Options m_options;
    std::unique_ptr<Loaded> m_loaded;
    quint64 m_generation = 0;
    QFileSystemWatcher m_qmlWatcher, m_rocWatcher;
    QTimer m_qmlDebounce, m_rocDebounce, m_textsDebounce;
    QFileSystemWatcher m_textsWatcher;
    std::unique_ptr<QProcess> m_translate;
    QString m_textsStamp; // the i18n/*.txt files as of the last translation
    bool m_textsAgain = false; // they changed while it ran
    QProcess *m_build = nullptr;
    std::unique_ptr<QProcess> m_check;
    std::future<ProbedTypes> m_probe;
    QStringList m_typeProblems; // of the last probe
    bool m_buildAgain = false;
    QElapsedTimer m_buildTimer;
    QString m_builtStamp; // the .roc files as of the last build
};

} // namespace

int main(int argc, char **argv)
{
    // A UI test runs without a window, so it doesn't get in anyone's way.
    // Qt reads this when the application is created.
    for (int i = 1; i < argc; ++i)
        if (std::strcmp(argv[i], "--test") == 0)
            UiScript::prepare();
    QGuiApplication app(argc, argv);
    if (QGuiApplication::platformName() == "offscreen") {
        UiScript::setTheme();
#ifdef Q_OS_WIN
        // Without a window, Qt takes the first font it finds.
        QGuiApplication::setFont(QFont("Segoe UI", 9));
#endif
    }
    QCommandLineParser parser;
    parser.setApplicationDescription("Roc + Qt Quick dev host with hot reload (run by `roc-qt dev`)");
    parser.addHelpOption();
    QCommandLineOption dllOption("app", "The app DLL the build command writes.", "dll");
    QCommandLineOption buildOption("build", "Command line that rebuilds the app DLL (no shell).", "command");
    QCommandLineOption watchOption("watch-roc", "Folder whose *.roc files trigger a rebuild (repeatable).", "dir");
    QCommandLineOption typesOption("types-only", "Write the QML type file (ROC_QT_TYPES) and exit.");
    QCommandLineOption checkOption("check", "Command line that checks the QML files appended to it.", "command");
    QCommandLineOption docsOption("docs", "The app's main.roc, to read its types with roc docs.", "file");
    QCommandLineOption testsOption("tests", "Run the UI tests (.scm) in this file or folder, then exit.", "path");
    QCommandLineOption testOption("test", "Run one of them in this process.", "file#n");
    QCommandLineOption i18nOption("watch-i18n", "The app's i18n folder, whose *.txt files make the texts again.", "dir");
    QCommandLineOption translateOption("translate", "Command line that makes the texts from the i18n folder.", "command");
    parser.addOptions({dllOption, buildOption, watchOption, typesOption, checkOption, docsOption, testsOption, testOption,
                      i18nOption, translateOption});
    parser.process(app);
    if (!parser.isSet(dllOption)) {
        std::fputs("roc_qt_dev: --app <dll> is required\n", stderr);
        return 2;
    }

    if (parser.isSet(testsOption) && !parser.isSet(testOption))
        return UiScript::runAll(parser.value(testsOption), app.arguments().mid(1));

    if (parser.isSet(testOption))
        UiScript::useTestServer();

    QQmlApplicationEngine engine;
    Host host(engine);
    DevSession session(host, {parser.value(dllOption), parser.value(buildOption), parser.values(watchOption),
                              parser.value(checkOption), parser.value(docsOption), parser.value(i18nOption),
                              parser.value(translateOption)});
    if (parser.isSet(typesOption))
        return session.writeTypes() ? session.checkQml() : 1;
    if (!session.start())
        return 1;
    UiScript test(parser.value(testOption), host.projectDir());
    if (parser.isSet(testOption) && !test.start())
        return 1;
    return app.exec();
}
