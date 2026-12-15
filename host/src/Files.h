// Looking at files and folders in the background (platform/Files.roc). Nothing
// here writes or deletes.
#pragma once

#include "Service.h"

std::unique_ptr<Service> makeFiles();
