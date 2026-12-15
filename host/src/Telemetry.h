// What the computer is doing: processor, memory, disks, network, graphics
// cards and processes (platform/Telemetry.roc). Only reads, and without
// administrator rights.
#pragma once

#include "Service.h"

std::unique_ptr<Service> makeTelemetry();
