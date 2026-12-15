// Serial ports and HID devices (platform/Devices.roc).
#pragma once

#include "Service.h"

std::unique_ptr<Service> makeDevices();
