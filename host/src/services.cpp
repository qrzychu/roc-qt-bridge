// Every service by the name Roc uses (Service.h). One line each.
#include "Clipboard.h"
#include "Files.h"
#include "Motion.h"
#include "Service.h"
#include "Taskbar.h"

std::unique_ptr<Service> makeService(const QString &name)
{
    if (name == "clipboard")
        return makeClipboard();
    if (name == "files")
        return makeFiles();
    if (name == "motion")
        return makeMotion();
    if (name == "taskbar")
        return makeTaskbar();
    return nullptr;
}
