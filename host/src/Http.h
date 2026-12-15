// HTTP requests (platform/Http.roc), with Qt's QNetworkAccessManager, which
// works in the background by itself.
#pragma once

#include "Service.h"

std::unique_ptr<Service> makeHttp();
