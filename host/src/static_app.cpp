#include "RocApp.h"

const RocAppApi &staticApp()
{
    static const RocAppApi api{roc_qt_init, roc_qt_describe, roc_qt_invoke, roc_qt_start, roc_qt_snapshot,
                               roc_qt_restore, roc_qt_drop};
    return api;
}
