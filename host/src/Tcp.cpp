#include "Tcp.h"

#include <QSslSocket>
#include <QTimer>

#include "Clock.h"
#include "Network.h"

namespace {

// How much to take in before the app has seen it; the server has to wait then.
constexpr qint64 ReadAtOnce = 16 * 1024;
// For what is still to be sent when the app closes a connection.
constexpr int LingerMs = 5000;

// One connection; `done` after it ended by itself.
class Connection : public QObject
{
public:
    Connection(const QVariantMap &wanted, const Reply &reply, std::function<void()> done)
        : m_reply(reply), m_done(std::move(done)), m_tls(wanted["security"] == "Tls"),
          m_answerMs(wanted["answer_timeout_ms"].toLongLong())
    {
        m_socket.setReadBufferSize(ReadAtOnce);
        m_socket.setSocketOption(QAbstractSocket::LowDelayOption, 1);
        connect(&m_socket, &QSslSocket::connected, this, [this] { if (!m_tls) opened(); });
        connect(&m_socket, &QSslSocket::encrypted, this, &Connection::opened);
        connect(&m_socket, &QSslSocket::sslErrors, this, [this](const auto &errors) { m_tlsErrors = errors; });
        connect(&m_socket, &QSslSocket::readyRead, this, &Connection::receive);
        connect(&m_socket, &QSslSocket::errorOccurred, this, &Connection::failed);
        connect(&m_socket, &QSslSocket::disconnected, this, [this] { end([](auto &out) { out.tag("Closed", 0); }); });

        const QString host = wanted["host"].toString();
        const auto port = static_cast<quint16>(wanted["port"].toUInt());
        if (const qint64 limit = wanted["connect_timeout_ms"].toLongLong(); limit > 0)
            appclock::after(limit, this, [this] {
                if (!m_open)
                    fail([](auto &out) { out.tag("TimedOut", 0); });
            });
        if (m_tls)
            m_socket.connectToHostEncrypted(host, port);
        else
            m_socket.connectToHost(host, port);
    }

    ~Connection() override { m_ended = true; } // the socket still says `disconnected`

    void send(const QByteArray &bytes)
    {
        m_socket.write(bytes);
        if (m_answerMs > 0)
            appclock::after(m_answerMs, this, [this, waiting = ++m_waiting] {
                if (waiting == m_waiting)
                    fail([](auto &out) { out.tag("TimedOut", 0); });
            });
    }

    // Sends what is left, then goes away.
    void close()
    {
        m_ended = true;
        m_socket.disconnect(this);
        if (!m_open) {
            deleteLater();
            return;
        }
        connect(&m_socket, &QSslSocket::disconnected, this, &QObject::deleteLater);
        QTimer::singleShot(LingerMs, this, &QObject::deleteLater);
        m_socket.disconnectFromHost();
    }

private:
    void opened()
    {
        m_open = true;
        m_reply([](qtvalue::Builder &out) { out.tag("Connected", 0); });
    }

    void receive()
    {
        if (m_ended || m_socket.bytesAvailable() == 0)
            return;
        ++m_waiting;
        const QByteArray bytes = m_socket.readAll();
        m_reply([&](qtvalue::Builder &out) {
            out.tag("Received", 1);
            out.add(qtvalue::List);
            for (const char byte : bytes)
                out.add(qtvalue::Int, {}, static_cast<uint8_t>(byte));
            out.add(qtvalue::End);
        });
    }

    void failed(QAbstractSocket::SocketError error)
    {
        const QString message = m_socket.errorString();
        // With TLS, the server says that it is done before it closes the
        // connection; else someone may have cut it. Once it said so, Schannel
        // closes our side, which may fail, and OpenSSL has a message for it.
        const bool saidSo = m_open && m_tls
            && (m_socket.state() == QAbstractSocket::ClosingState
                || message == QSslSocket::tr("The TLS/SSL connection has been closed"));
        if (saidSo || (m_open && error == QAbstractSocket::RemoteHostClosedError)) {
            if (!m_tls || saidSo)
                end([](auto &out) { out.tag("Closed", 0); });
            else
                fail([](auto &out) { out.tag("Truncated", 0); });
            return;
        }
        fail([&](qtvalue::Builder &out) {
            switch (error) {
            case QAbstractSocket::ConnectionRefusedError:
                out.tag("Refused", 0);
                return;
            case QAbstractSocket::HostNotFoundError:
                out.tag("NameNotFound", 0);
                return;
            case QAbstractSocket::NetworkError:
                out.tag("Unreachable", 0);
                return;
            case QAbstractSocket::SocketTimeoutError:
                out.tag("TimedOut", 0);
                return;
            default:
                break;
            }
            if (m_tls && !m_open) {
                network::addTlsProblem(out, m_tlsErrors, message);
                return;
            }
            out.tag("Other", 1);
            out.add(qtvalue::Str, message);
        });
    }

    void fail(const Reply::Fill &problem)
    {
        end([&](qtvalue::Builder &out) {
            out.tag("Failed", 1);
            problem(out);
        });
    }

    // The last answer, after everything that arrived before it.
    void end(const Reply::Fill &last)
    {
        if (m_ended)
            return;
        while (m_open && m_socket.bytesAvailable() > 0)
            receive();
        m_ended = true;
        m_reply(last);
        m_done();
        deleteLater();
    }

    Reply m_reply;
    std::function<void()> m_done;
    const bool m_tls;
    const qint64 m_answerMs;
    bool m_open = false, m_ended = false;
    quint64 m_waiting = 0; // changes with everything sent and received
    QList<QSslError> m_tlsErrors;
    QSslSocket m_socket;
};

class Tcp : public Service
{
public:
    // `{ answer_timeout_ms, connect_timeout_ms, host, port, security : [Plain, Tls] }`
    void start(quint64 id, const qtvalue::Nodes &nodes, const Reply &reply) override
    {
        size_t pos = 0;
        auto *connection = new Connection(qtvalue::read(nodes, pos).toMap(), reply, [this, id] { m_open.remove(id); });
        connection->setParent(m_all.get());
        m_open.insert(id, connection);
    }

    // The bytes to send.
    void tell(quint64 id, const qtvalue::Nodes &nodes) override
    {
        Connection *connection = m_open.value(id);
        if (!connection)
            return;
        QByteArray bytes;
        bytes.reserve(static_cast<qsizetype>(nodes.count));
        for (size_t i = 0; i < nodes.count; ++i)
            if (qtvalue::kind(nodes[i]) == qtvalue::Int)
                bytes.append(static_cast<char>(qtvalue::number(nodes[i])));
        connection->send(bytes);
    }

    void stop(quint64 id) override
    {
        if (Connection *connection = m_open.take(id))
            connection->close();
    }

    bool needsState() const override { return true; }

private:
    QHash<quint64, Connection *> m_open;
    std::unique_ptr<QObject> m_all = std::make_unique<QObject>(); // owns them, also those closing
};

} // namespace

std::unique_ptr<Service> makeTcp()
{
    network::useWindowsTls();
    return std::make_unique<Tcp>();
}
