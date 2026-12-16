// Whether Windows' animations are off (platform/Motion.roc).
#pragma once

#include <memory>

#include "Service.h"

std::unique_ptr<Service> makeMotion();

// For UI tests, which don't look at this computer's setting: as if the user changed it.
void setAnimationsForTest(bool on);
