#include "UiScript.h"

#include <QAccessible>
#include <QClipboard>
#include <QCoreApplication>
#include <QDirIterator>
#include <QDropEvent>
#include <QFile>
#include <QEventLoop>
#include <QGuiApplication>
#include <QImage>
#include <QKeyEvent>
#include <QKeySequence>
#include <QMimeData>
#include <QMouseEvent>
#include <QNetworkProxy>
#include <QProcess>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSslCertificate>
#include <QSslConfiguration>
#include <QTemporaryDir>

#include <cstdio>
#include <cstring>
#include <stdexcept>

#include "UiDialogs.h"
#include "Clock.h"
#include "Network.h"
#include "TestCertificates.h"
#include "TestServer.h"

namespace {

constexpr int StepMs = 40;
constexpr int PatienceMs = 10000;
constexpr int HoldMs = 1000; // longer than Qt's 800 ms for a press and hold

void print(const QString &line)
{
    std::fputs(qUtf8Printable(line + '\n'), stdout);
    std::fflush(stdout);
}

class Reader
{
public:
    explicit Reader(const QString &text) : m_text(text) {}

    // Everything in the file.
    QList<Spec> all()
    {
        QList<Spec> specs;
        while (space(), m_pos < m_text.size())
            specs.append(one());
        return specs;
    }

private:
    [[noreturn]] void fail(const QString &why) const
    {
        throw std::runtime_error(QString("line %1: %2").arg(m_line).arg(why).toStdString());
    }
    void space()
    {
        for (; m_pos < m_text.size(); ++m_pos) {
            if (m_text[m_pos] == ';') {
                while (m_pos < m_text.size() && m_text[m_pos] != '\n')
                    ++m_pos;
                --m_pos;
            } else if (m_text[m_pos] == '\n') {
                ++m_line;
            } else if (!m_text[m_pos].isSpace()) {
                return;
            }
        }
    }
    Spec one()
    {
        Spec spec;
        spec.line = m_line;
        const QChar c = m_text[m_pos];
        if (c == ')')
            fail("unexpected )");
        if (c == '(') {
            ++m_pos;
            spec.list = true;
            for (space(); m_pos < m_text.size() && m_text[m_pos] != ')'; space())
                spec.items.append(one());
            if (m_pos >= m_text.size())
                fail(QString("the ( of line %1 is never closed").arg(spec.line));
            ++m_pos;
            return spec;
        }
        if (c == '"') {
            for (++m_pos; m_pos < m_text.size() && m_text[m_pos] != '"'; ++m_pos) {
                if (m_text[m_pos] == '\\' && m_pos + 1 < m_text.size()) {
                    ++m_pos;
                    spec.text += m_text[m_pos] == 'n' ? QChar('\n') : m_text[m_pos] == 'r' ? QChar('\r') : m_text[m_pos];
                } else {
                    spec.text += m_text[m_pos];
                }
            }
            ++m_pos;
            return spec;
        }
        while (m_pos < m_text.size() && !m_text[m_pos].isSpace() && m_text[m_pos] != '(' && m_text[m_pos] != ')')
            spec.text += m_text[m_pos++];
        return spec;
    }

    QString m_text;
    qsizetype m_pos = 0;
    int m_line = 1;
};

// The tests in a file. Throws std::runtime_error.
QList<Spec> testsOf(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        throw std::runtime_error("can't read it");
    QList<Spec> tests;
    for (const Spec &spec : Reader(QString::fromUtf8(file.readAll())).all()) {
        if (spec.head() != "test" || spec.items.size() < 3)
            throw std::runtime_error(QString("line %1: expected (test \"name\" ... (steps ...))").arg(spec.line).toStdString());
        tests.append(spec);
    }
    return tests;
}

struct Control
{
    QString role, name, value;
    bool checked = false, enabled = true;
    QQuickItem *item = nullptr;
};

bool isA(const QObject *object, const char *className)
{
    for (const QMetaObject *meta = object->metaObject(); meta; meta = meta->superClass())
        if (std::strcmp(meta->className(), className) == 0)
            return true;
    return false;
}

QString roleOf(const QQuickItem *item)
{
    // The most specific first: a CheckBox is an AbstractButton too.
    static constexpr std::pair<const char *, const char *> roles[] = {
        {"QQuickCheckBox", "checkbox"},     {"QQuickCheckDelegate", "checkbox"}, {"QQuickSwitch", "toggle-switch"},
        {"QQuickRadioButton", "radio-button"}, {"QQuickAbstractButton", "button"}, {"QQuickComboBox", "combo-box"},
        {"QQuickSpinBox", "spin-box"},
        {"QQuickSlider", "slider"},         {"QQuickProgressBar", "progress-bar"}, {"QQuickTextField", "text-field"},
        {"QQuickTextArea", "text-area"},    {"QQuickTextInput", "text-field"},   {"QQuickTextEdit", "text-area"},
        {"QQuickText", "text"}};
    for (const auto &[className, role] : roles)
        if (isA(item, className))
            return QString::fromLatin1(role);
    return {};
}

// Something with an `Accessible.name` that isn't one control: "item", or what its
// `Accessible.role` says. (item "..") finds these too.
QString partRole(const QQuickItem *item, QAccessible::Role role)
{
    if (isA(item, "QQuickDropArea"))
        return "file-drop-target";
    switch (role) {
    case QAccessible::List: return "list-view";
    case QAccessible::Tree: return "tree-view";
    case QAccessible::PageTabList: return "tabs";
    case QAccessible::Grouping: return "radio-group";
    case QAccessible::Graphic: return "image";
    default: return "item";
    }
}

bool matches(const Control &control, const QString &role, const QString &name)
{
    static const QStringList parts{"list-view", "tree-view", "tabs", "radio-group", "image", "file-drop-target"};
    return control.name == name
        && (control.role == role || (role == "list-box" && control.role == "list-view") || (role == "item" && parts.contains(control.role)));
}

void collect(QQuickItem *item, QList<Control> &out)
{
    if (!item->isVisible() || item->opacity() == 0)
        return;
    const QString role = roleOf(item);
    if (!role.isEmpty()) {
        Control control{role, {}, {}, item->property("checked").toBool(), item->isEnabled(), item};
        // Only finds `Accessible.name`: controls name themselves after their
        // text, but not without a window.
        if (QAccessibleInterface *accessible = QAccessible::queryAccessibleInterface(item))
            control.name = accessible->text(QAccessible::Name);
        const bool field = role == "text-field" || role == "text-area";
        if (control.name.isEmpty())
            control.name = item->property(field ? "placeholderText" : role == "combo-box" ? "displayText" : "text").toString();
        control.value = item->property(role == "combo-box" ? "displayText"
                                           : role == "slider" || role == "progress-bar" || role == "spin-box" ? "value" : "text").toString();
        // Its text is edited in an item of its own.
        if (role == "spin-box")
            if (auto *editor = item->property("contentItem").value<QQuickItem *>())
                control.item = editor;
        out.append(control);
        // What is inside a control (a button's label) is part of it.
        return;
    }
    if (QAccessibleInterface *accessible = QAccessible::queryAccessibleInterface(item))
        if (const QString name = accessible->text(QAccessible::Name); !name.isEmpty())
            out.append({partRole(item, accessible->role()), name, {}, false, item->isEnabled(), item});
    for (QQuickItem *child : item->childItems())
        collect(child, out);
}

QQuickWindow *appWindow()
{
    for (QWindow *window : QGuiApplication::topLevelWindows())
        if (auto *quick = qobject_cast<QQuickWindow *>(window); quick && quick->isVisible())
            return quick;
    return nullptr;
}

// What is in the window with this title, or in all of them.
QList<Control> screen(const QString &title = {})
{
    QList<Control> controls;
    for (QWindow *window : QGuiApplication::topLevelWindows())
        if (auto *quick = qobject_cast<QQuickWindow *>(window); quick && quick->isVisible() && (title.isEmpty() || quick->title() == title))
            collect(quick->contentItem(), controls);
    return controls;
}

QQuickWindow *windowTitled(const QString &title)
{
    for (QWindow *window : QGuiApplication::topLevelWindows())
        if (auto *quick = qobject_cast<QQuickWindow *>(window); quick && quick->isVisible() && quick->title() == title)
            return quick;
    return nullptr;
}

// The rows, tabs or choices in `container`, by the `objectName` of their delegates.
// Scrolls a list to make its rows, and leaves it where it was.
QList<QQuickItem *> entriesOf(QQuickItem *container)
{
    QList<QQuickItem *> entries;
    if (isA(container, "QQuickListView")) {
        const QVariant position = container->property("contentY");
        for (int i = 0; i < container->property("count").toInt(); ++i) {
            QQuickItem *row = nullptr;
            QMetaObject::invokeMethod(container, "itemAtIndex", Q_RETURN_ARG(QQuickItem *, row), Q_ARG(int, i));
            if (!row) {
                QMetaObject::invokeMethod(container, "positionViewAtIndex", Q_ARG(int, i), Q_ARG(int, 4)); // ListView.Contain
                QMetaObject::invokeMethod(container, "itemAtIndex", Q_RETURN_ARG(QQuickItem *, row), Q_ARG(int, i));
            }
            if (row)
                entries.append(row);
        }
        container->setProperty("contentY", position);
        return entries;
    }
    for (QQuickItem *child : container->childItems()) {
        if (!child->isVisible())
            continue;
        if (!child->objectName().isEmpty())
            entries.append(child);
        entries.append(entriesOf(child));
    }
    return entries;
}

QString keysOf(const QList<QQuickItem *> &entries)
{
    QStringList keys;
    for (const QQuickItem *entry : entries)
        keys.append('"' + entry->objectName() + '"');
    return keys.join(' ');
}

QQuickItem *entryOf(QQuickItem *container, const QString &key)
{
    const QList<QQuickItem *> entries = entriesOf(container);
    for (QQuickItem *entry : entries) {
        if (entry->objectName() != key)
            continue;
        if (isA(container, "QQuickListView")) {
            for (int i = 0; i < container->property("count").toInt(); ++i) {
                QMetaObject::invokeMethod(container, "positionViewAtIndex", Q_ARG(int, i), Q_ARG(int, 4));
                QQuickItem *row = nullptr;
                QMetaObject::invokeMethod(container, "itemAtIndex", Q_RETURN_ARG(QQuickItem *, row), Q_ARG(int, i));
                if (row && row->objectName() == key)
                    return row;
            }
        }
        return entry;
    }
    return nullptr;
}

void mouse(QQuickWindow *window, QEvent::Type type, const QPointF &position)
{
    QMouseEvent event(type, position, window->mapToGlobal(position), Qt::LeftButton,
                      type == QEvent::MouseButtonPress ? Qt::LeftButton : Qt::NoButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window, &event);
}

QString clickOn(QQuickItem *item, const QString &label)
{
    const QPointF center = item->mapToScene(QPointF(item->width() / 2, item->height() / 2));
    if (!QRectF(QPointF(), item->window()->size()).contains(center))
        return label + " is outside the window";
    mouse(item->window(), QEvent::MouseButtonPress, center);
    mouse(item->window(), QEvent::MouseButtonRelease, center);
    return {};
}

// As if files were dragged from another program and dropped here.
void drop(QQuickWindow *window, const QPointF &position, const QList<QUrl> &files)
{
    QMimeData data;
    data.setUrls(files);
    QDragEnterEvent enter(position.toPoint(), Qt::CopyAction, &data, Qt::LeftButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window, &enter);
    QDragMoveEvent move(position.toPoint(), Qt::CopyAction, &data, Qt::LeftButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window, &move);
    QDropEvent released(position, Qt::CopyAction, &data, Qt::LeftButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window, &released);
}

// The test's own folder, with a copy of `tests/fixtures`. Deleted after the test.
QDir testFolder() { return QDir(qEnvironmentVariable("ROC_QT_TEST_FOLDER")); }

// A path in that folder, or "" if it points anywhere else.
QString testFile(const QString &path)
{
    const QString clean = QDir::cleanPath(path);
    if (qEnvironmentVariable("ROC_QT_TEST_FOLDER").isEmpty() || clean.isEmpty() || !QDir::isRelativePath(clean) || clean.contains(':') || clean == ".."
        || clean.startsWith("../"))
        return {};
    return testFolder().absoluteFilePath(clean);
}

void copyFixtures(const QString &from, const QString &to)
{
    QDirIterator it(from, QDir::Files | QDir::Hidden, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString path = it.next(), target = QDir(to).filePath(QDir(from).relativeFilePath(path));
        if (!QDir().mkpath(QFileInfo(target).path()) || !QFile::copy(path, target))
            print("can't copy " + path);
        QFile::setPermissions(target, QFile::ReadOwner | QFile::WriteOwner);
    }
}

void show()
{
    for (const Control &c : screen()) {
        QString line = QString("    (%1 \"%2\")").arg(c.role, c.name);
        if (c.role == "checkbox" || c.role == "toggle-switch" || c.role == "radio-button")
            line += c.checked ? " checked" : "";
        else if (c.role != "button" && c.role != "text")
            line += " = \"" + c.value + '"';
        print(line + (c.enabled ? "" : " disabled"));
    }
}

void press(QQuickWindow *window, int key, Qt::KeyboardModifiers modifiers, const QString &text)
{
    for (const QEvent::Type type : {QEvent::KeyPress, QEvent::KeyRelease}) {
        QKeyEvent event(type, key, modifiers, text);
        QCoreApplication::sendEvent(window, &event);
    }
}

} // namespace

int UiScript::runAll(const QString &path, const QStringList &arguments)
{
    QStringList files;
    if (QFileInfo(path).isDir()) {
        QDirIterator it(path, {"*.scm"}, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext())
            files.append(it.next());
        files.sort();
    } else {
        files.append(path);
    }
    int passed = 0, failed = 0;
    for (const QString &file : files) {
        QList<Spec> tests;
        try {
            tests = testsOf(file);
        } catch (const std::exception &problem) {
            print(QString("%1: %2").arg(QDir::toNativeSeparators(file), problem.what()));
            ++failed;
            continue;
        }
        for (int i = 0; i < tests.size(); ++i) {
            // Not the app's real database.
            const QTemporaryDir data;
            TestServer server(file, tests[i]);
            QProcess child;
            QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
            environment.insert("ROC_QT_SQLITE", data.filePath("test.sqlite"));
            environment.insert("ROC_QT_TEST_FOLDER", data.filePath("files"));
            QDir(data.path()).mkdir("files");
            copyFixtures(QFileInfo(file).absoluteDir().filePath("fixtures"), data.filePath("files/tests/fixtures"));
            environment.insert(TestServer::Variable, server.address());
            // Not the real measurements of this computer (Telemetry.cpp).
            if (const QFileInfo fixed(QFileInfo(file).dir(), "measurements.json"); fixed.exists())
                environment.insert("ROC_QT_MEASUREMENTS", fixed.absoluteFilePath());
            child.setProcessEnvironment(environment);
            child.setProcessChannelMode(QProcess::MergedChannels);
            // Not waitForFinished: the server has to run meanwhile.
            QEventLoop running;
            QObject::connect(&child, &QProcess::finished, &running, &QEventLoop::quit);
            QObject::connect(&child, &QProcess::errorOccurred, &running, &QEventLoop::quit);
            child.start(QCoreApplication::applicationFilePath(),
                        arguments + QStringList{"--test", QString("%1#%2").arg(file).arg(i)});
            running.exec();
            const bool ok = child.exitStatus() == QProcess::NormalExit && child.exitCode() == 0
                && child.error() == QProcess::UnknownError && server.problems().isEmpty();
            print(QString("%1 %2").arg(ok ? "pass" : "FAIL", tests[i].items[1].text));
            ok ? ++passed : ++failed;
            for (const QString &problem : server.problems())
                print("  " + problem);
            const QString output = QString::fromLocal8Bit(child.readAll());
            for (const QString &line : output.split('\n', Qt::SkipEmptyParts)) {
                // What `show` prints, and everything about a failure.
                static const QStringList noise{"QFontDatabase:", "Note that Qt no longer ships fonts", "roc-qt dev: watching"};
                const bool skip = std::any_of(noise.begin(), noise.end(), [&](const QString &n) { return line.startsWith(n); });
                if (!skip && (!ok || line.startsWith("    (") || line.contains("Error")))
                    print("  " + line.trimmed());
            }
        }
    }
    print(QString("ui-test: %1 passed, %2 failed").arg(passed).arg(failed));
    return failed == 0 && passed > 0 ? 0 : 1;
}

void UiScript::prepare()
{
    qputenv("QT_QPA_PLATFORM", "offscreen");
#ifdef Q_OS_WIN
    // On Windows this mode doesn't look for the system's fonts by itself, and
    // without any, text gets a wrong size and moves everything else.
    if (!qEnvironmentVariableIsSet("QT_QPA_FONTDIR"))
        qputenv("QT_QPA_FONTDIR", qgetenv("SystemRoot") + "\\Fonts");
#endif
    // The native Windows style can't draw without a window.
    if (!qEnvironmentVariableIsSet("QT_QUICK_CONTROLS_STYLE"))
        qputenv("QT_QUICK_CONTROLS_STYLE", "Fusion");
}

void UiScript::useTestServer()
{
    appclock::freeze();
    network::useWindowsTls();
    QNetworkProxy proxy(QNetworkProxy::Socks5Proxy, "127.0.0.1",
                        qEnvironmentVariable(TestServer::Variable).section(' ', 0, 0).toUShort());
    QNetworkProxy::setApplicationProxy(proxy);
    QSslConfiguration configuration = QSslConfiguration::defaultConfiguration();
    configuration.addCaCertificate(QSslCertificate(testcertificates::authority));
    QSslConfiguration::setDefaultConfiguration(configuration);
}

UiScript::UiScript(const QString &test, const QDir &project)
    : m_file(test.section('#', 0, -2)), m_index(test.section('#', -1).toInt()), m_project(project)
{
}

bool UiScript::start()
{
    try {
        const Spec test = testsOf(m_file).value(m_index);
        for (const Spec &part : test.items) {
            if (part.head() == "steps")
                m_steps = part.items.mid(1);
            else if (part.head() == "setup")
                for (const Spec &setting : part.items)
                    if (setting.head() == "window-size" && setting.items.size() == 3 && appWindow())
                        appWindow()->resize(setting.items[1].text.toInt(), setting.items[2].text.toInt());
        }
    } catch (const std::exception &problem) {
        qCritical("%s", problem.what());
        return false;
    }
    uidialogs::install();
    // Closing the last window would end the app and skip the steps after it.
    QGuiApplication::setQuitOnLastWindowClosed(false);
    connect(qApp, &QGuiApplication::lastWindowClosed, this, [this] { m_closed = true; });
    connect(QGuiApplication::clipboard(), &QClipboard::dataChanged, this, [this] { m_copies += !m_settingClipboard; });
    m_waiting.start();
    connect(&m_timer, &QTimer::timeout, this, &UiScript::step);
    m_timer.start(StepMs);
    return true;
}

void UiScript::finish(const QString &problem)
{
    m_timer.stop();
    for (auto it = m_originals.cbegin(); it != m_originals.cend(); ++it) {
        QFile file(it.key());
        if (!file.open(QIODevice::WriteOnly) || file.write(it.value()) != it.value().size())
            print("couldn't restore " + it.key());
    }
    if (!problem.isEmpty()) {
        print(problem);
        print("on the screen:");
        show();
    }
    QCoreApplication::exit(problem.isEmpty() ? 0 : 1);
}

void UiScript::step()
{
    if (m_next == m_steps.size()) {
        finish({});
        return;
    }
    const Spec &current = m_steps[m_next];
    bool retry = false;
    const QString problem = run(current, retry);
    if (problem.isEmpty()) {
        ++m_next;
        m_waiting.restart();
    } else if (!retry || m_waiting.elapsed() > PatienceMs) {
        finish(QString("%1:%2: %3").arg(QDir::toNativeSeparators(m_file)).arg(current.line).arg(problem));
    }
}

QString UiScript::testFiles(const Spec &step, int first, QList<QUrl> &files) const
{
    for (const Spec &argument : step.items.mid(first)) {
        const QString path = testFile(argument.text);
        if (path.isEmpty())
            return '"' + argument.text + "\" isn't in the test's folder";
        files.append(QUrl::fromLocalFile(path));
    }
    return {};
}

// Steps about what is around the controls: files, dialogs, the clipboard, windows.
QString UiScript::runOutside(const Spec &step, bool &retry, bool &known)
{
    const QString verb = step.head();
    const auto argument = [&](int i) { return step.items.value(i); };
    known = true;
    if (verb == "await-work")
        return {}; // the steps after it wait by themselves

    if (verb == "files" || verb == "folder" || verb == "save-file-at") {
        QList<QUrl> files;
        if (const QString problem = testFiles(step, 1, files); !problem.isEmpty())
            return problem;
        retry = true; // the window may not be there yet
        return uidialogs::answer(verb == "files" ? uidialogs::OpenFiles : verb == "folder" ? uidialogs::Folder : uidialogs::SaveFile, files);
    }
    if (verb == "drop-files-outside") {
        QList<QUrl> files;
        if (const QString problem = testFiles(step, 1, files); !problem.isEmpty())
            return problem;
        QQuickWindow *window = appWindow();
        if (!window) {
            retry = true;
            return "the app has no window";
        }
        drop(window, QPointF(2, 2), files);
        return {};
    }
    if (verb == "write-file" || verb == "delete-file" || verb == "expect-file") {
        const QString path = testFile(argument(1).text);
        if (path.isEmpty())
            return '"' + argument(1).text + "\" isn't in the test's folder";
        QFile file(path);
        if (verb == "delete-file")
            return file.remove() ? QString() : "can't delete " + path;
        if (verb == "expect-file") {
            retry = true;
            if (!file.open(QIODevice::ReadOnly))
                return "there is no " + path;
            const QString text = QString::fromUtf8(file.readAll());
            return text == argument(2).text ? QString() : path + " has \"" + text + '"';
        }
        const QByteArray text = argument(2).text.toUtf8();
        return QDir().mkpath(QFileInfo(path).path()) && file.open(QIODevice::WriteOnly) && file.write(text) == text.size() ? QString() : "can't write " + path;
    }

    if (verb == "set-clipboard-text" || verb == "set-clipboard-image") {
        // Not the real one: without a window, Qt has a clipboard of its own.
        if (QGuiApplication::platformName() != "offscreen")
            return "tests don't use the real clipboard";
        const bool isImage = verb == "set-clipboard-image";
        const QImage image = isImage ? QImage(testFile(argument(1).text)) : QImage();
        if (isImage && image.isNull())
            return "can't read the image " + argument(1).text;
        m_settingClipboard = true;
        if (isImage)
            QGuiApplication::clipboard()->setImage(image);
        else
            QGuiApplication::clipboard()->setText(argument(1).text);
        m_settingClipboard = false;
        return {};
    }
    if (verb == "expect-clipboard") {
        retry = true;
        const QString text = QGuiApplication::clipboard()->text();
        if (m_copies != argument(1).text.toInt())
            return QString("the app copied %1 times").arg(m_copies);
        return text == argument(2).text ? QString() : "the clipboard has \"" + text + '"';
    }

    const Spec target = argument(1);
    const bool aboutWindow = target.head() == "window" && target.items.size() == 2;
    if (aboutWindow && (verb == "close-window" || verb == "expect-visible" || verb == "expect-absent")) {
        retry = true;
        const QString title = target.items[1].text;
        QQuickWindow *window = windowTitled(title);
        if (verb == "expect-absent")
            return window ? "the window \"" + title + "\" is still there" : QString();
        if (!window)
            return "there is no window \"" + title + '"';
        if (verb == "close-window")
            window->close();
        return {};
    }
    if (verb == "expect-exit") {
        retry = true;
        return m_closed && !appWindow() ? QString() : "the last window wasn't closed";
    }
    known = false;
    return {};
}

QString UiScript::askServer(bool &retry)
{
    if (m_server.state() == QLocalSocket::UnconnectedState) {
        m_server.connectToServer(qEnvironmentVariable(TestServer::Variable).section(' ', 1));
        m_server.waitForConnected();
    }
    m_server.write(QByteArray::number(m_next) + '\n');
    while (!m_server.canReadLine())
        if (!m_server.waitForReadyRead())
            return "no answer from the test server: " + m_server.errorString();
    const QString answer = QString::fromUtf8(m_server.readLine()).trimmed();
    retry = answer.startsWith('1');
    return answer.mid(1);
}

QString UiScript::run(const Spec &step, bool &retry)
{
    const QString verb = step.head();
    const auto argument = [&](int i) { return step.items.value(i); };
    if (verb == "show") {
        show();
        return {};
    }
    if (verb == "wait") {
        retry = true;
        return m_waiting.elapsed() >= qMin(argument(1).text.toInt(), PatienceMs - StepMs) ? QString() : "waiting";
    }
    if (TestServer::knows(verb))
        return askServer(retry);
    if (verb == "advance-time") {
        appclock::advance(argument(1).text.toLongLong());
        return {};
    }
    if (verb == "edit-file") {
        QFile file(m_project.filePath(argument(1).text));
        if (!file.open(QIODevice::ReadOnly))
            return "can't read " + file.fileName();
        const QByteArray before = file.readAll();
        file.close();
        QString text = QString::fromUtf8(before);
        if (!text.contains(argument(2).text))
            return QString("\"%1\" isn't in %2").arg(argument(2).text, argument(1).text);
        text.replace(argument(2).text, argument(3).text);
        if (!m_originals.contains(file.fileName()))
            m_originals.insert(file.fileName(), before);
        if (!file.open(QIODevice::WriteOnly) || file.write(text.toUtf8()) < 0)
            return "can't write " + file.fileName();
        return {};
    }
    bool known = false;
    const QString outside = runOutside(step, retry, known);
    if (known)
        return outside;
    QQuickWindow *window = appWindow();
    if (!window) {
        retry = true;
        return "the app has no window";
    }
    if (verb == "screenshot") {
        const QString path = QDir::current().absoluteFilePath(argument(1).text);
        return window->grabWindow().save(path) ? QString() : "can't write " + path;
    }
    if (verb == "key-press") {
        const QKeyCombination key = QKeySequence::fromString(argument(1).text)[0];
        press(window, key.key(), key.keyboardModifiers(), key.key() == Qt::Key_Return ? "\r" : QString());
        return {};
    }

    static const QStringList verbs{"click", "hold", "set-slider", "toggle", "fill", "type", "expect-visible", "expect-absent",
                                   "expect-checked", "expect-unchecked", "expect-enabled", "expect-disabled", "expect-text",
                                   "select", "select-row", "expect-selection", "expect-list-rows", "expand", "collapse", "expect-expanded",
                                   "drop-files", "expect-progress", "press-enter"};
    Spec which = argument(1);
    QString title;
    if (which.head() == "within" && which.items.size() == 3 && which.items[1].head() == "window") {
        title = which.items[1].items.value(1).text;
        which = Spec(which.items[2]);
    }
    if (!verbs.contains(verb) || !which.list || which.items.size() != 2)
        return "don't know the step (" + verb + " ...)";
    const QString role = which.head(), name = which.items[1].text;
    const QString label = QString("(%1 \"%2\")").arg(role, name);
    const QList<Control> controls = screen(title);
    const auto found = std::find_if(controls.begin(), controls.end(), [&](const Control &c) { return matches(c, role, name); });
    retry = true;
    if (verb == "expect-absent")
        return found == controls.end() ? QString() : label + " is still there";
    if (found == controls.end())
        return "there is no " + label;
    if (verb == "expect-visible")
        return {};
    if (verb == "expect-checked" || verb == "expect-unchecked")
        return found->checked == (verb == "expect-checked") ? QString() : label + (found->checked ? " is checked" : " isn't checked");
    if (verb == "expect-enabled" || verb == "expect-disabled")
        return found->enabled == (verb == "expect-enabled") ? QString() : label + (found->enabled ? " is enabled" : " is disabled");
    if (verb == "expect-text")
        return found->value == argument(2).text ? QString() : QString("%1 is \"%2\"").arg(label, found->value);

    if (verb == "expect-list-rows" || verb == "expect-selection") {
        QList<QQuickItem *> entries;
        QStringList expected;
        for (int i = 2; i < step.items.size(); ++i)
            if (verb == "expect-list-rows" || !argument(i).text.isEmpty())
                expected.append('"' + argument(i).text + '"');
        for (QQuickItem *entry : entriesOf(found->item))
            if (verb == "expect-list-rows" || entry->property("checked").toBool() || entry->property("highlighted").toBool())
                entries.append(entry);
        const QString keys = keysOf(entries);
        return keys == expected.join(' ') ? QString() : label + (verb == "expect-list-rows" ? " has the rows " : " has selected ") + (keys.isEmpty() ? "none" : keys);
    }
    if (!found->enabled)
        return label + " is disabled";
    window = found->item->window();
    if (role == "combo-box" && verb == "select") {
        // As if picked from the list.
        int index = -1;
        QMetaObject::invokeMethod(found->item, "indexOfValue", Q_RETURN_ARG(int, index), Q_ARG(QVariant, argument(2).text));
        if (index < 0)
            return label + " has no choice \"" + argument(2).text + '"';
        found->item->setProperty("currentIndex", index);
        QMetaObject::invokeMethod(found->item, "activated", Q_ARG(int, index));
        return {};
    }
    if (verb == "select" || verb == "select-row" || verb == "expand" || verb == "collapse" || verb == "expect-expanded") {
        const QString key = argument(2).text;
        QQuickItem *entry = entryOf(found->item, key);
        if (!entry)
            return label + " has no \"" + key + "\", only " + keysOf(entriesOf(found->item));
        if (verb == "select" || verb == "select-row")
            return clickOn(entry, '"' + key + '"');
        const bool expanded = entry->property("expanded").toBool();
        if (verb == "expect-expanded")
            return expanded == (argument(3).text != "false") ? QString() : '"' + key + (expanded ? "\" is expanded" : "\" isn't expanded");
        if (expanded == (verb == "expand"))
            return {};
        auto *expander = entry->findChild<QQuickItem *>("expander");
        return expander ? clickOn(expander, '"' + key + "\"'s expander") : '"' + key + "\" can't be expanded";
    }
    if (verb == "drop-files") {
        retry = false;
        QList<QUrl> files;
        if (const QString problem = testFiles(step, 2, files); !problem.isEmpty())
            return problem;
        drop(window, found->item->mapToScene(QPointF(found->item->width() / 2, found->item->height() / 2)), files);
        return {};
    }
    if (verb == "expect-progress") {
        const bool busy = found->item->property("indeterminate").toBool();
        return busy == (argument(2).text == "indeterminate") ? QString() : label + (busy ? " is busy" : " is idle");
    }

    if (verb == "press-enter") {
        retry = false;
        found->item->forceActiveFocus();
        press(window, Qt::Key_Return, Qt::NoModifier, "\r");
        return {};
    }
    if (verb == "set-slider") {
        retry = false;
        // As if dragged: the value changes, then the slider says so.
        found->item->setProperty("value", argument(2).text.toDouble());
        QMetaObject::invokeMethod(found->item, "moved");
        return {};
    }
    if (verb == "click" || verb == "toggle" || verb == "hold") {
        // Real mouse events, so something on top of the control gets them
        // instead, as it would for a user.
        const QPointF center = found->item->mapToScene(QPointF(found->item->width() / 2, found->item->height() / 2));
        if (!QRectF(QPointF(), window->size()).contains(center))
            return label + " is outside the window";
        const auto send = [&](QEvent::Type type) { mouse(window, type, center); };
        if (!m_holding) {
            send(QEvent::MouseButtonPress);
            m_holding = true;
            m_waiting.restart();
        }
        if (verb == "hold" && m_waiting.elapsed() < HoldMs)
            return "holding"; // come back later
        m_holding = false;
        send(QEvent::MouseButtonRelease);
        return {};
    }
    // fill, type
    retry = false;
    found->item->forceActiveFocus();
    if (verb == "fill") {
        QMetaObject::invokeMethod(found->item, "selectAll");
        if (argument(2).text.isEmpty())
            press(window, Qt::Key_Delete, Qt::NoModifier, {});
    }
    for (const QChar c : argument(2).text)
        press(window, 0, Qt::NoModifier, QString(c));
    return {};
}
