#include "TestServer.h"

#include <QFile>
#include <QFileInfo>
#include <QLocalSocket>
#include <QNetworkProxy>
#include <QSslConfiguration>
#include <QSslKey>
#include <QUuid>

#include <functional>
#include <memory>

#include "TestCertificates.h"

#ifdef Q_OS_WIN
#include <winsock2.h>
#pragma comment(lib, "ws2_32.lib")
#else
#include <sys/socket.h>
#define SD_SEND SHUT_WR
#endif

namespace {

class Listener : public QTcpServer
{
public:
    Listener(QObject *parent, std::function<void(QSslSocket *)> accept) : QTcpServer(parent), m_accept(std::move(accept)) {}

protected:
    void incomingConnection(qintptr descriptor) override
    {
        auto *socket = new QSslSocket(this);
        socket->setProxy(QNetworkProxy::NoProxy);
        socket->setSocketDescriptor(descriptor);
        connect(socket, &QSslSocket::disconnected, socket, &QObject::deleteLater);
        m_accept(socket);
    }

private:
    std::function<void(QSslSocket *)> m_accept;
};

bool onThisComputer(const QString &host)
{
    QHostAddress address;
    return host == "localhost" || (address.setAddress(host) && address.isLoopback());
}

QString keyFor(const QString &host, quint16 port) { return QString("%1:%2").arg(host.toLower()).arg(port); }

// So that https://example.com and https://example.com/ are the same.
QString normal(QUrl url)
{
    if (url.path().isEmpty())
        url.setPath("/");
    return url.toString(QUrl::FullyEncoded);
}

// The text between the first and the last quote of a fixture's line.
QByteArray quoted(const QString &line)
{
    const QString raw = line.mid(line.indexOf('"') + 1, line.lastIndexOf('"') - line.indexOf('"') - 1);
    QString text;
    for (qsizetype i = 0; i < raw.size(); ++i) {
        if (raw[i] != '\\' || i + 1 == raw.size()) {
            text += raw[i];
            continue;
        }
        const QChar c = raw[++i];
        text += c == 'n' ? QChar('\n') : c == 'r' ? QChar('\r') : c == 't' ? QChar('\t') : c;
    }
    return text.toUtf8();
}

} // namespace

TestServer::TestServer(const QString &file, const Spec &test)
{
    // The app under test has Windows' TLS. This side can't: there, Qt leaves
    // the server's key behind in the user's profile.
    if (QSslSocket::activeBackend() != "openssl")
        QSslSocket::setActiveBackend("openssl");

    for (const Spec &part : test.items) {
        if (part.head() == "steps")
            m_steps = part.items.mid(1);
        else if (part.head() == "setup")
            for (const Spec &setting : part.items)
                if (setting.head() == "tcp-fixture" && setting.items.size() == 4) {
                    const auto port = static_cast<quint16>(setting.items[2].text.toUInt());
                    addFixture(keyFor(setting.items[1].text, port), setting.items[3].text, QFileInfo(file).absoluteDir());
                    if (onThisComputer(setting.items[1].text))
                        listen(port);
                }
    }

    m_proxy = new Listener(this, [this](QSslSocket *socket) {
        auto received = std::make_shared<QByteArray>();
        connect(socket, &QSslSocket::readyRead, this, [=, this] { socks(socket, *received); });
    });
    if (!m_proxy->listen(QHostAddress::LocalHost))
        m_problems.append("the test server can't listen: " + m_proxy->errorString());

    // The app under test sends the number of a step, and gets `0` or `1` (try
    // again later) and what is wrong.
    m_control.setSocketOptions(QLocalServer::UserAccessOption);
    m_control.listen("roc-qt-test-" + QUuid::createUuid().toString(QUuid::WithoutBraces));
    connect(&m_control, &QLocalServer::newConnection, this, [this] {
        QLocalSocket *socket = m_control.nextPendingConnection();
        connect(socket, &QLocalSocket::readyRead, this, [this, socket] {
            while (socket->canReadLine()) {
                bool retry = false;
                QString problem = run(m_steps.value(socket->readLine().trimmed().toInt()), retry);
                problem.replace('\n', ' ');
                socket->write((QString::number(retry) + problem + '\n').toUtf8());
            }
        });
    });
}

QString TestServer::address() const { return QString("%1 %2").arg(m_proxy->serverPort()).arg(m_control.fullServerName()); }

bool TestServer::knows(const QString &step)
{
    static const QStringList steps{"stub-http", "run-effect", "expect-request", "expect-cancelled", "expect-pending-effects"};
    return steps.contains(step);
}

void TestServer::addFixture(const QString &key, QString path, QDir folder)
{
    // Relative to the app's folder, which is somewhere above the test.
    while (!folder.exists(path) && folder.cdUp()) {}
    QFile file(folder.filePath(path));
    if (!file.open(QIODevice::ReadOnly)) {
        m_problems.append("can't read the fixture " + path);
        return;
    }
    Fixture fixture;
    int number = 0;
    for (const QString &raw : QString::fromUtf8(file.readAll()).split('\n')) {
        ++number;
        const QString line = raw.trimmed(), word = line.section(' ', 0, 0), rest = line.section(' ', 1);
        if (line.isEmpty() || line.startsWith('#') || word == "roc-spec-io")
            continue;
        if (word == "connection")
            fixture.conversations.append(Conversation{});
        else if (fixture.conversations.isEmpty())
            m_problems.append(QString("%1:%2: expected `connection` first").arg(path).arg(number));
        else if (word == "connect" && (rest == "refused" || rest == "hold"))
            fixture.conversations.last().connect = rest;
        else if (word == "tls" && QStringList{"ok", "expired", "unknown-issuer", "name-mismatch"}.contains(rest))
            fixture.conversations.last().tls = rest;
        else if ((word == "send" || word == "recv") && rest.startsWith("text \""))
            fixture.conversations.last().lines.append({word, quoted(line)});
        else if (word == "end" && (rest == "clean" || rest == "truncated"))
            fixture.conversations.last().end = rest;
        else
            m_problems.append(QString("%1:%2: don't know %3").arg(path).arg(number).arg(line));
    }
    m_fixtures.insert(key, fixture);
}

bool TestServer::listen(quint16 port)
{
    if (m_listening.contains(port))
        return true;
    auto *server = new Listener(this, [this, port](QSslSocket *socket) { serve(socket, "127.0.0.1", port, false); });
    if (!server->listen(QHostAddress::LocalHost, port)) {
        m_problems.append(QString("the test server can't listen on port %1: %2").arg(port).arg(server->errorString()));
        return false;
    }
    m_listening.insert(port, server);
    return true;
}

// SOCKS 5 (RFC 1928): a greeting, then where to connect to.
void TestServer::socks(QSslSocket *socket, QByteArray &received)
{
    received += socket->readAll();
    const auto byte = [&](qsizetype i) { return static_cast<quint8>(received.at(i)); };
    if (received.size() >= 2 && received.size() == 2 + byte(1)) {
        received.clear();
        socket->write(QByteArray("\x05\x00", 2));
        return;
    }
    if (received.size() < 5 || byte(1) != 1)
        return;
    const quint8 kind = byte(3);
    const qsizetype start = kind == 3 ? 5 : 4, length = kind == 3 ? byte(4) : kind == 4 ? 16 : 4;
    if (received.size() < start + length + 2)
        return;
    const QByteArray name = received.mid(start, length);
    QString host = QString::fromUtf8(name);
    if (kind == 1)
        host = QHostAddress(qFromBigEndian<quint32>(name.constData())).toString();
    else if (kind == 4)
        host = QHostAddress(reinterpret_cast<const quint8 *>(name.constData())).toString();
    const auto port = static_cast<quint16>(byte(start + length) << 8 | byte(start + length + 1));
    socket->disconnect(this);
    serve(socket, host, port, true);
}

void TestServer::serve(QSslSocket *socket, const QString &host, quint16 port, bool throughProxy)
{
    Conversation conversation;
    const auto fixture = m_fixtures.find(keyFor(host, port));
    const bool http = fixture == m_fixtures.end();
    if (http) {
        conversation.tls = port == 443 ? "ok" : QString();
    } else if (fixture->used < fixture->conversations.size()) {
        conversation = fixture->conversations[fixture->used++];
    } else {
        m_problems.append(QString("the fixture has no more connections to %1:%2").arg(host).arg(port));
        conversation.connect = "refused";
    }
    if (conversation.connect == "hold")
        return;
    const bool refused = conversation.connect == "refused";
    if (throughProxy)
        socket->write(QByteArray(refused ? "\x05\x05\x00\x01\x00\x00\x00\x00\x00\x00" : "\x05\x00\x00\x01\x00\x00\x00\x00\x00\x00", 10));
    if (refused) {
        socket->disconnectFromHost();
        return;
    }
    if (!conversation.tls.isEmpty())
        startTls(socket, conversation.tls);
    if (http)
        readRequest(socket, host, port, port == 443);
    else
        play(socket, conversation);
}

void TestServer::startTls(QSslSocket *socket, const QString &certificate)
{
    if (QSslSocket::activeBackend() != "openssl") {
        m_problems.append("the test server needs Qt's OpenSSL plugin for TLS");
        socket->abort();
        return;
    }
    const QByteArray pem = certificate == "expired"    ? testcertificates::expired
        : certificate == "unknown-issuer"              ? testcertificates::unknownIssuer
        : certificate == "name-mismatch"               ? testcertificates::nameMismatch
                                                       : testcertificates::ok;
    QSslConfiguration configuration = QSslConfiguration::defaultConfiguration();
    configuration.setPeerVerifyMode(QSslSocket::VerifyNone);
    configuration.setLocalCertificate(QSslCertificate(pem));
    configuration.setPrivateKey(QSslKey(testcertificates::key, QSsl::Rsa));
    socket->setSslConfiguration(configuration);
    socket->flush();
    socket->startServerEncryption();
}

void TestServer::play(QSslSocket *socket, const Conversation &conversation)
{
    struct State
    {
        Conversation left;
        QByteArray received;
    };
    auto state = std::make_shared<State>(State{conversation, {}});
    const auto go = [this, socket, state] {
        auto &[left, received] = *state;
        received += socket->readAll();
        if (!left.tls.isEmpty() && !socket->isEncrypted())
            return;
        while (!left.lines.isEmpty()) {
            const auto &[who, bytes] = left.lines.first();
            if (who == "recv") {
                socket->write(bytes);
                socket->flush(); // in a piece of its own
            } else {
                if (!bytes.startsWith(received.left(bytes.size()))) {
                    m_problems.append(QString("the app sent\n%1\nbut the fixture has\n%2")
                                          .arg(QString::fromUtf8(received), QString::fromUtf8(bytes)));
                    socket->abort();
                    return;
                }
                if (received.size() < bytes.size())
                    return;
                received.remove(0, bytes.size());
            }
            left.lines.removeFirst();
        }
        const QString end = std::exchange(left.end, QString());
        if (end == "truncated")
            ::shutdown(socket->socketDescriptor(), SD_SEND);
        else if (end == "clean")
            socket->disconnectFromHost();
    };
    connect(socket, &QSslSocket::readyRead, this, go);
    connect(socket, &QSslSocket::encrypted, this, go);
    go();
}

void TestServer::readRequest(QSslSocket *socket, const QString &host, quint16 port, bool tls)
{
    auto received = std::make_shared<QByteArray>();
    const auto read = [=, this] {
        *received += socket->readAll();
        const qsizetype end = received->indexOf("\r\n\r\n");
        if (end < 0)
            return;
        const QList<QByteArray> head = received->left(end).split('\n');
        qsizetype length = 0;
        for (const QByteArray &line : head)
            if (line.toLower().startsWith("content-length:"))
                length = line.mid(15).trimmed().toLongLong();
        if (received->size() < end + 4 + length)
            return;
        Request request;
        request.method = head.first().split(' ').value(0);
        request.body = received->mid(end + 4, length);
        request.url = QUrl(QString("%1://%2%3%4")
                               .arg(tls ? "https" : "http", host, port == (tls ? 443 : 80) ? QString() : QString(":%1").arg(port),
                                    QString::fromUtf8(head.first().split(' ').value(1))));
        request.socket = socket;
        const qsizetype index = m_requests.size();
        m_requests.append(request);
        received->clear();
        connect(socket, &QSslSocket::disconnected, this, [this, index] {
            if (m_requests[index].state == Request::Pending)
                m_requests[index].state = Request::Cancelled;
        });
    };
    connect(socket, &QSslSocket::readyRead, this, read);
}

QString TestServer::run(const Spec &step, bool &retry)
{
    const QString verb = step.head();
    const auto option = [&](const char *name) -> const Spec * {
        for (qsizetype i = 1; i + 1 < step.items.size(); ++i)
            if (step.items[i].text == name)
                return &step.items[i + 1];
        return nullptr;
    };
    static const QStringList options{":url", ":status", ":body", ":method"};
    for (const Spec &item : step.items)
        if (item.text.startsWith(':') && !options.contains(item.text))
            return QString("(%1 ...) has no %2").arg(verb, item.text);

    if (verb == "stub-http") {
        if (!option(":url"))
            return "a stub needs a :url";
        const QUrl url(option(":url")->text);
        Stub stub;
        if (const Spec *status = option(":status"))
            stub.status = status->text.toInt();
        if (const Spec *body = option(":body"))
            stub.body = body->text.toUtf8();
        m_stubs.insert(normal(url), stub);
        if (onThisComputer(url.host()) && !listen(static_cast<quint16>(url.port(80))))
            return m_problems.last();
        return {};
    }
    const int number = step.items.value(1).text.toInt();
    retry = true;
    if (verb == "expect-pending-effects") {
        const auto pending = std::count_if(m_requests.begin(), m_requests.end(),
                                           [](const Request &r) { return r.state == Request::Pending; });
        return pending == number ? QString() : QString("%1 requests wait for an answer").arg(pending);
    }
    if (number < 1 || number > m_requests.size())
        return QString("there were %1 requests").arg(m_requests.size());
    Request &request = m_requests[number - 1];
    const QString name = QString("request %1 (%2 %3)").arg(number).arg(QString::fromUtf8(request.method), normal(request.url));
    if (verb == "expect-cancelled")
        return request.state == Request::Cancelled ? QString() : name + " wasn't cancelled";
    retry = false;
    if (verb == "expect-request") {
        if (const Spec *method = option(":method"); method && method->text != QString::fromUtf8(request.method))
            return name + " has another method";
        if (const Spec *url = option(":url"); url && normal(QUrl(url->text)) != normal(request.url))
            return name + " has another URL";
        if (const Spec *body = option(":body"); body && body->text.toUtf8() != request.body)
            return name + " has the body " + QString::fromUtf8(request.body);
        return {};
    }
    // run-effect
    if (request.state != Request::Pending || !request.socket)
        return name + (request.state == Request::Cancelled ? " was cancelled" : " was answered already");
    const auto stub = m_stubs.constFind(normal(request.url));
    if (stub == m_stubs.cend())
        return "there is no stub for " + name;
    request.state = Request::Answered;
    request.socket->write(QString("HTTP/1.1 %1 Stub\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: %2\r\n"
                                  "Connection: close\r\n\r\n").arg(stub->status).arg(stub->body.size()).toUtf8() + stub->body);
    request.socket->disconnectFromHost();
    return {};
}
