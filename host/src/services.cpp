// Every service by the name Roc uses (Service.h). One line each.
#include "Clipboard.h"
#include "Service.h"
#include "Telemetry.h"

std::unique_ptr<Service> makeService(const QString &name)
{
    if (name == "clipboard")
        return makeClipboard();
    if (name == "telemetry")
        return makeTelemetry();
    return nullptr;
}
