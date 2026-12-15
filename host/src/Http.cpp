#include "Http.h"

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QSslError>
#include <QStringDecoder>

#include "Clock.h"
#include "Network.h"

namespace {

// The server answered, if only to say no: for Qt, a 404 is an error too.
bool isAnswer(const QNetworkReply &reply)
{
    const int error = reply.error();
    return error == QNetworkReply::NoError
        || (error >= QNetworkReply::ContentAccessDenied && error <= QNetworkReply::UnknownContentError)
        || error == QNetworkReply::ProtocolInvalidOperationError
        || (error >= QNetworkReply::InternalServerError && error <= QNetworkReply::UnknownServerError);
}

QString textOf(const QByteArray &body, const QString &contentType)
{
    const QString charset = contentType.section("charset=", 1, 1, QString::SectionCaseInsensitiveSeps).section(';', 0, 0);
    QStringDecoder decoder(charset.trimmed().remove('"').toLatin1().constData());
    if (!decoder.isValid())
        decoder = QStringDecoder(QStringDecoder::Utf8);
    return decoder(body);
}

class Http : public Service
{
public:
    // `{ body, headers : List({ name, value }), method, timeout_ms, url }`
    void start(quint64 id, const qtvalue::Nodes &nodes, const Reply &answer) override
    {
        size_t pos = 0;
        const QVariantMap wanted = qtvalue::read(nodes, pos).toMap();
        const qint64 started = appclock::now();

        const QUrl url(wanted["url"].toString().trimmed());
        if (!url.isValid() || url.host().isEmpty() || (url.scheme() != "http" && url.scheme() != "https")) {
            fail(answer, started, [&](qtvalue::Builder &out) { out.tag("BadUrl", 0); });
            return;
        }
        QNetworkRequest request(url);
        // Nothing is remembered from one request to the next.
        request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
        request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
        for (const QVariant &header : wanted["headers"].toList()) {
            const QVariantMap pair = header.toMap();
            request.setRawHeader(pair["name"].toString().toUtf8(), pair["value"].toString().toUtf8());
        }
        const QByteArray method = wanted["method"].toString().toUtf8(), body = wanted["body"].toString().toUtf8();
        if (!body.isEmpty() && !request.hasRawHeader("Content-Type"))
            request.setRawHeader("Content-Type", "text/plain; charset=utf-8");

        QNetworkReply *reply = method == "GET" && body.isEmpty() ? m_manager.get(request)
            : method == "HEAD"                                   ? m_manager.head(request)
                                                                 : m_manager.sendCustomRequest(request, method, body);
        m_running.insert(id, reply);
        auto problems = std::make_shared<QList<QSslError>>();
        QObject::connect(reply, &QNetworkReply::sslErrors, reply,
                         [problems](const QList<QSslError> &errors) { *problems = errors; });
        QObject::connect(reply, &QNetworkReply::finished, reply, [=, this] {
            m_running.remove(id);
            reply->deleteLater();
            finish(*reply, *problems, answer, started);
        });
        if (const qint64 limit = wanted["timeout_ms"].toLongLong(); limit > 0)
            appclock::after(limit, reply, [=, this] {
                if (m_running.value(id) != reply)
                    return; // done, and about to be deleted
                stop(id);
                fail(answer, started, [](qtvalue::Builder &out) { out.tag("Timeout", 0); });
            });
    }

    void stop(quint64 id) override
    {
        if (QNetworkReply *reply = m_running.take(id)) {
            // Aborting says `finished`. Disconnect only that: Qt closes the
            // connection through signals of the reply.
            QObject::disconnect(reply, &QNetworkReply::finished, reply, nullptr);
            reply->abort();
            reply->deleteLater();
        }
    }

    bool needsState() const override { return true; }

private:
    static void finish(QNetworkReply &reply, const QList<QSslError> &tls, const Reply &answer, qint64 started)
    {
        using namespace qtvalue;
        if (!isAnswer(reply)) {
            fail(answer, started, [&](Builder &out) {
                switch (reply.error()) {
                case QNetworkReply::ConnectionRefusedError:
                    out.tag("Refused", 0);
                    return;
                case QNetworkReply::HostNotFoundError:
                    out.tag("NameNotFound", 0);
                    return;
                case QNetworkReply::SslHandshakeFailedError:
                    network::addTlsProblem(out, tls, reply.errorString());
                    return;
                default:
                    out.tag("Network", 1);
                    out.add(Str, reply.errorString());
                }
            });
            return;
        }
        const QByteArray body = reply.readAll();
        answer([&](Builder &out) {
            out.tag("Response", 1);
            out.add(Record);
            out.add(Field, "body");
            out.add(Str, textOf(body, reply.header(QNetworkRequest::ContentTypeHeader).toString()));
            out.add(Field, "headers");
            out.add(List);
            for (const auto &[name, value] : reply.rawHeaderPairs()) {
                out.add(Record);
                out.add(Field, "name");
                out.add(Str, QString::fromUtf8(name));
                out.add(Field, "value");
                out.add(Str, QString::fromUtf8(value));
                out.add(End);
            }
            out.add(End);
            out.add(Field, "ms");
            out.add(Int, {}, appclock::now() - started);
            out.add(Field, "size");
            out.add(Int, {}, body.size());
            out.add(Field, "status");
            out.add(Int, {}, reply.attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt());
            out.add(End);
        });
    }

    static void fail(const Reply &answer, qint64 started, const Reply::Fill &problem)
    {
        answer([&](qtvalue::Builder &out) {
            out.tag("Failed", 1);
            out.add(qtvalue::Record);
            out.add(qtvalue::Field, "ms");
            out.add(qtvalue::Int, {}, appclock::now() - started);
            out.add(qtvalue::Field, "problem");
            problem(out);
            out.add(qtvalue::End);
        });
    }

    QNetworkAccessManager m_manager;
    QHash<quint64, QNetworkReply *> m_running; // `m_manager` owns them
};

} // namespace

std::unique_ptr<Service> makeHttp()
{
    network::useWindowsTls();
    return std::make_unique<Http>();
}
