#include "UiScript.h"

#include <QAccessible>
#include <QClipboard>
#include <QCoreApplication>
#include <QDirIterator>
#include <QFile>
#include <QEventLoop>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QKeySequence>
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
                    spec.text += m_text[m_pos] == 'n' ? QChar('\n') : m_text[m_pos];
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
            out.append({"item", name, {}, false, item->isEnabled(), item});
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

QList<Control> screen()
{
    QList<Control> controls;
    if (QQuickWindow *window = appWindow())
        collect(window->contentItem(), controls);
    return controls;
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
            environment.insert(TestServer::Variable, server.address());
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
    // This mode doesn't look for the system's fonts by itself, and without any,
    // text gets a wrong size and moves everything else.
    if (!qEnvironmentVariableIsSet("QT_QPA_FONTDIR"))
        qputenv("QT_QPA_FONTDIR", qgetenv("SystemRoot") + "\\Fonts");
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
    if (verb == "await-work")
        return {};
    if (verb == "advance-time") {
        appclock::advance(argument(1).text.toLongLong());
        return {};
    }
    if (verb == "expect-clipboard") {
        // Without a window, this is not the system's.
        retry = true;
        const QString text = QGuiApplication::clipboard()->text();
        return text == argument(2).text ? QString() : QString("the clipboard has \"%1\"").arg(text);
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
                                   "expect-progress", "press-enter"};
    const Spec which = argument(1);
    if (!verbs.contains(verb) || !which.list || which.items.size() != 2)
        return "don't know the step (" + verb + " ...)";
    const QString role = which.head(), name = which.items[1].text;
    const QString label = QString("(%1 \"%2\")").arg(role, name);
    const QList<Control> controls = screen();
    const auto found = std::find_if(controls.begin(), controls.end(),
                                    [&](const Control &c) { return c.role == role && c.name == name; });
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

    if (verb == "expect-progress") {
        const bool busy = found->item->property("indeterminate").toBool();
        return busy == (argument(2).text == "indeterminate") ? QString() : label + (busy ? " is busy" : " is idle");
    }

    if (!found->enabled)
        return label + " is disabled";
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
        const auto send = [&](QEvent::Type type) {
            QMouseEvent event(type, center, window->mapToGlobal(center), Qt::LeftButton,
                              type == QEvent::MouseButtonPress ? Qt::LeftButton : Qt::NoButton, Qt::NoModifier);
            QCoreApplication::sendEvent(window, &event);
        };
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
