// Programs in a Windows pseudoconsole (platform/Pty.roc).
#pragma once

#include "Service.h"

std::unique_ptr<Service> makePty();
