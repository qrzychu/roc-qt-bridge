// Progress on the app's taskbar button (platform/Taskbar.roc).
#pragma once

#include <memory>

#include "Service.h"

std::unique_ptr<Service> makeTaskbar();

// What the app last showed, for UI tests: "none", or the state and percentage ("normal 40").
QString taskbarProgress();
