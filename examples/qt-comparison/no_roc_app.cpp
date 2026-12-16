// The test runner is made of parts of roc-qt's host. There is no Roc app here, so
// what those parts would ask of one is never called.
#include "Host.h"
#include "Service.h"

Host *Host::instance() { return nullptr; }
void Host::post(const QString &, RocList, std::function<bool()>) {}
void Host::openDatabase() {}
QString Host::filePath(const QString &) const { return {}; }
std::unique_ptr<Service> makeService(const QString &) { return nullptr; }
