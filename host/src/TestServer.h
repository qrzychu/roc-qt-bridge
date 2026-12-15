// The internet, as far as a UI test is concerned: a server on 127.0.0.1 that
// stands in for every host. The app under test uses it as its proxy, so its
// real network code runs, TLS and all, and nothing leaves the computer. It runs
// in the process that starts the tests, not in the app's.
//
// Setup: (tcp-fixture "example.com" 443 "tests/fixtures/x.tcp") plays back a
//   conversation to whoever connects to that host and port:
//
//     roc-spec-io 1 tcp
//     connection                  one for each connection, in this order
//     connect refused | hold      hold: never answers
//     tls ok | expired | unknown-issuer | name-mismatch
//     send text "HELLO\r\n"       what the app has to send
//     recv text "HI\r\n"          what it gets
//     end clean | truncated       truncated: TLS ends without saying so
//
// Steps: an HTTP request to any other host waits here until the test answers it.
//   (stub-http "name" :url "https://.." :status 200 :body "..")   says what the answer will be
//   (run-effect 1)                answers the first request
//   (expect-request 1 :method "GET" :url ".." :body "..")
//   (expect-cancelled 1)          the app closed the connection before the answer
//   (expect-pending-effects 1)    how many wait
#pragma once

#include <QHash>
#include <QLocalServer>
#include <QPointer>
#include <QSslSocket>
#include <QTcpServer>
#include <QUrl>

#include "UiScript.h"

class TestServer : public QObject
{
public:
    // For one test of `file`.
    TestServer(const QString &file, const Spec &test);

    // Passed to the app under test (UiScript::useTestServer).
    static constexpr const char *Variable = "ROC_QT_TEST_SERVER";
    QString address() const;

    static bool knows(const QString &step);

    // What went wrong here, if anything.
    QStringList problems() const { return m_problems; }

private:
    // One block of a fixture.
    struct Conversation
    {
        QString connect, tls, end;
        QList<std::pair<QString, QByteArray>> lines; // "send" or "recv"
    };
    struct Fixture
    {
        QList<Conversation> conversations;
        qsizetype used = 0;
    };
    struct Stub
    {
        int status = 200;
        QByteArray body;
    };
    struct Request
    {
        QByteArray method, body;
        QUrl url;
        QPointer<QSslSocket> socket;
        enum { Pending, Answered, Cancelled } state = Pending;
    };

    void addFixture(const QString &key, QString path, QDir folder);
    bool listen(quint16 port);
    void accept(QSslSocket *socket, quint16 port);
    void socks(QSslSocket *socket, QByteArray &received);
    void serve(QSslSocket *socket, const QString &host, quint16 port, bool throughProxy);
    void startTls(QSslSocket *socket, const QString &certificate);
    void play(QSslSocket *socket, const Conversation &conversation);
    void readRequest(QSslSocket *socket, const QString &host, quint16 port, bool tls);
    QString run(const Spec &step, bool &retry);

    QList<Spec> m_steps;
    QTcpServer *m_proxy = nullptr;
    QHash<quint16, QTcpServer *> m_listening; // for addresses on this computer, which a proxy never sees
    QLocalServer m_control;
    QHash<QString, Fixture> m_fixtures;
    QHash<QString, Stub> m_stubs;
    QList<Request> m_requests;
    QStringList m_problems;
};
