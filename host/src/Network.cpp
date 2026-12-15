#include "Network.h"

#include <QSslSocket>

void network::useWindowsTls()
{
    static const bool once = [] {
        const QString schannel = QStringLiteral("schannel");
        return QSslSocket::availableBackends().contains(schannel) && QSslSocket::setActiveBackend(schannel);
    }();
    Q_UNUSED(once);
}

void network::addTlsProblem(qtvalue::Builder &out, const QList<QSslError> &errors, const QString &otherwise)
{
    out.tag("Tls", 1);
    for (const QSslError &error : errors) {
        switch (error.error()) {
        case QSslError::CertificateExpired:
        case QSslError::CertificateNotYetValid:
            out.tag("Expired", 0);
            return;
        case QSslError::HostNameMismatch:
            out.tag("NameMismatch", 0);
            return;
        case QSslError::SelfSignedCertificate:
        case QSslError::SelfSignedCertificateInChain:
        case QSslError::UnableToGetIssuerCertificate:
        case QSslError::UnableToGetLocalIssuerCertificate:
        case QSslError::UnableToVerifyFirstCertificate:
        case QSslError::CertificateUntrusted:
            out.tag("UnknownIssuer", 0);
            return;
        default:
            break;
        }
    }
    out.tag("Handshake", 1);
    out.add(qtvalue::Str, errors.isEmpty() ? otherwise : errors.first().errorString());
}
