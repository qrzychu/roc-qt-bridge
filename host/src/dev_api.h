// The contract between the dev host (roc_qt_dev.exe, owns Qt) and a hot-
// reloadable app DLL (the app built against platform/dev.roc, linked with
// shim.lib).
//
// The exe loads the DLL and calls its one export, `roc_qt_dev_attach`, with
// the host's table. The DLL keeps it for Roc's runtime symbols and the hosted
// functions, and returns the Roc entry points. Every Roc allocation goes
// through the exe's allocator, so values made by one DLL generation can be
// used and freed after the next one is loaded.
#pragma once

#include <cstddef>
#include <cstdint>

#include "RocApp.h"

// Bump when either table or the platform's host-facing types change; the exe
// refuses a DLL built against another version.
#define ROC_QT_DEV_API_VERSION 10u

struct RocQtHostApi
{
    uint32_t version;
    void *(*alloc)(size_t length, size_t alignment);
    void (*dealloc)(void *ptr, size_t alignment);
    void *(*realloc)(void *ptr, size_t new_length, size_t alignment);
    void (*dbg)(const uint8_t *bytes, size_t len);
    void (*expect_failed)(const uint8_t *bytes, size_t len);
    void (*crashed)(const uint8_t *bytes, size_t len);
    void (*host_post)(RocStr object, RocList message);
    void (*host_wait)(uint64_t ms);
    void (*log_error)(Logger logger, RocStr message);
    SQLiteExecuteHostResult (*sqlite_execute)(RocStr query);
    RocList (*sqlite_query)(RocStr file, RocStr sql, RocList params, uint64_t skip, uint64_t limit);
    void (*sqlite_start)(RocStr object, RocList path, uint64_t id, RocStr file, RocStr sql, RocList params,
                         uint64_t skip, uint64_t limit);
    void (*sqlite_cancel)(uint64_t id);
    RocStr (*file_write)(RocStr path, RocStr text);
    RocList (*service_call)(RocStr service, RocList request);
    void (*service_start)(RocStr service, RocStr object, RocList path, RocStr tag, uint64_t id, RocList request);
    void (*service_tell)(RocStr service, uint64_t id, RocList input);
    void (*service_stop)(RocStr service, uint64_t id);
    RocList (*host_token)(uint64_t kind, uint64_t id);
    uint64_t (*host_token_stat)(uint64_t which);
};

struct RocQtAppApi
{
    uint32_t version;
    RocAppApi app;
};

using RocQtAttachFn = const RocQtAppApi *(*)(const RocQtHostApi *host);
