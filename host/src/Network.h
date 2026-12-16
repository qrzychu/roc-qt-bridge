// What Http.cpp and Tcp.cpp have in common.
#pragma once

#include <QSslError>

#include "QtValue.h"

namespace network {

// Use Windows' own TLS (Schannel) rather than OpenSSL: it trusts what Windows
// trusts, and an app only has to come with the plugin tls/qschannelbackend.dll.
// Elsewhere Qt uses OpenSSL, with the certificates of the system.
// Call before anything else that uses TLS.
void useWindowsTls();

// Adds `Tls(..)`, the reason a secure connection wasn't made; `otherwise` says
// it if it wasn't the certificate.
void addTlsProblem(qtvalue::Builder &out, const QList<QSslError> &errors, const QString &otherwise);

} // namespace network
