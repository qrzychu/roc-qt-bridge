// Every service by the name Roc uses (Service.h). One line each.
#include "Clipboard.h"
#include "Files.h"
#include "Http.h"
#include "Devices.h"
#include "Pty.h"
#include "Motion.h"
#include "Service.h"
#include "Tcp.h"
#include "Telemetry.h"
#include "WindowFrame.h"
#include "Taskbar.h"
#include "Translations.h"

std::unique_ptr<Service> makeService(const QString &name)
{
    if (name == "clipboard")
        return makeClipboard();
    if (name == "files")
        return makeFiles();
    if (name == "http")
        return makeHttp();
    if (name == "tcp")
        return makeTcp();
    if (name == "telemetry")
        return makeTelemetry();
    if (name == "devices")
        return makeDevices();
    if (name == "pty")
        return makePty();
    if (name == "window-frame")
        return makeWindowFrame();
    if (name == "motion")
        return makeMotion();
    if (name == "taskbar")
        return makeTaskbar();
    if (name == "translations")
        return makeTranslations();
    return nullptr;
}
