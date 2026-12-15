// Every service by the name Roc uses (Service.h). One line each.
#include "Clipboard.h"
#include "Devices.h"
#include "Pty.h"
#include "Service.h"

std::unique_ptr<Service> makeService(const QString &name)
{
    if (name == "clipboard")
        return makeClipboard();
    if (name == "devices")
        return makeDevices();
    if (name == "pty")
        return makePty();
    return nullptr;
}
