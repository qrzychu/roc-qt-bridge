// The host half of a hot-reloadable app DLL (shim.lib, see dev_api.h). No Qt
// and no state of its own: Roc's runtime symbols and the hosted functions
// forward to the dev host through the table `roc_qt_dev_attach` receives.

#include "dev_api.h"

#ifdef _WIN32
#define ROC_QT_EXPORT __declspec(dllexport)
#else
#define ROC_QT_EXPORT __attribute__((visibility("default")))
#endif

namespace {
const RocQtHostApi *g_api = nullptr;
}

extern "C" {

void *roc_alloc(size_t length, size_t alignment) { return g_api->alloc(length, alignment); }
void roc_dealloc(void *ptr, size_t alignment) { g_api->dealloc(ptr, alignment); }
void *roc_realloc(void *ptr, size_t new_length, size_t alignment) { return g_api->realloc(ptr, new_length, alignment); }
void roc_dbg(const uint8_t *bytes, size_t len) { g_api->dbg(bytes, len); }
void roc_expect_failed(const uint8_t *bytes, size_t len) { g_api->expect_failed(bytes, len); }
void roc_crashed(const uint8_t *bytes, size_t len) { g_api->crashed(bytes, len); }

void roc_qt_host_post(RocStr object, RocList message) { g_api->host_post(object, message); }
void roc_qt_host_wait(uint64_t ms) { g_api->host_wait(ms); }
void roc_qt_log_error(Logger logger, RocStr message) { g_api->log_error(logger, message); }
SQLiteExecuteHostResult roc_qt_sqlite_execute(RocStr query) { return g_api->sqlite_execute(query); }
RocList roc_qt_sqlite_query(RocStr file, RocStr sql, RocList params, uint64_t skip, uint64_t limit)
{
    return g_api->sqlite_query(file, sql, params, skip, limit);
}
void roc_qt_sqlite_start(RocStr object, RocList path, uint64_t id, RocStr file, RocStr sql, RocList params,
                         uint64_t skip, uint64_t limit)
{
    g_api->sqlite_start(object, path, id, file, sql, params, skip, limit);
}
void roc_qt_sqlite_cancel(uint64_t id) { g_api->sqlite_cancel(id); }
RocStr roc_qt_file_write(RocStr path, RocStr text) { return g_api->file_write(path, text); }
RocList roc_qt_service_call(RocStr service, RocList request) { return g_api->service_call(service, request); }
void roc_qt_service_start(RocStr service, RocStr object, RocList path, RocStr tag, uint64_t id, RocList request)
{
    g_api->service_start(service, object, path, tag, id, request);
}
void roc_qt_service_tell(RocStr service, uint64_t id, RocList input) { g_api->service_tell(service, id, input); }
void roc_qt_service_stop(RocStr service, uint64_t id) { g_api->service_stop(service, id); }
RocList roc_qt_host_token(uint64_t kind, uint64_t id) { return g_api->host_token(kind, id); }
uint64_t roc_qt_host_token_stat(uint64_t which) { return g_api->host_token_stat(which); }

ROC_QT_EXPORT const RocQtAppApi *roc_qt_dev_attach(const RocQtHostApi *host)
{
    static const RocQtAppApi api = {
        ROC_QT_DEV_API_VERSION,
        {roc_qt_init, roc_qt_describe, roc_qt_invoke, roc_qt_start, roc_qt_snapshot, roc_qt_restore, roc_qt_drop},
    };
    if (!host || host->version != ROC_QT_DEV_API_VERSION)
        return nullptr;
    g_api = host;
    return &api;
}

} // extern "C"
