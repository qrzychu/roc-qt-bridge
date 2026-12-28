// The Roc entry points (`provides` in platform/main.roc) as a table, so the
// host can run either the app linked into the executable (`staticApp`) or one
// loaded from a DLL for hot reload, and swap one for another at runtime.
#pragma once

#include "generated/roc_platform_abi.h"

using AppBox = InitForHost *; // Box({ qml : Str, entities : List(Entity) })

struct RocAppApi
{
    AppBox (*init)(void);
    DescribeForHost (*describe)(AppBox app);
    // `told`: the object the message is for has subscribers (see Entity.invoke!).
    InvokeForHost (*invoke)(AppBox app, uint64_t index, RocList message, bool told);
    // The `init_with!` functions, and with `services` those of `init!` (Bridge.start!).
    AppBox (*start)(AppBox app, bool services);
    RocList (*snapshot)(AppBox app); // List(SnapshotForHost)
    RestoreForHost (*restore)(AppBox app, RocList snapshots);
    void (*drop)(AppBox app); // frees it
};

// The app linked into this executable (static_app.cpp).
const RocAppApi &staticApp();
