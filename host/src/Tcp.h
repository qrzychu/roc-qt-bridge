// TCP connections, with or without TLS (platform/Tcp.roc).
#pragma once

#include "Service.h"

std::unique_ptr<Service> makeTcp();
