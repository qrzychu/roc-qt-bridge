// Roc's runtime symbols and the platform's hosted functions. Linked into the
// app executable; the dev host hands the same functions to app DLLs.

#include <QSaveFile>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QThread>

#include <algorithm>
#include <cstddef>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <malloc.h>

#include "Host.h"
#include "QtValue.h"
#include "Service.h"
#include "Sqlite.h"
#include "roc_rt.h"

// ---- Roc runtime symbols ---------------------------------------------------

// All Roc allocations go through _aligned_* so alloc/realloc/dealloc agree for
// any alignment.
#ifndef _WIN32
static void *_aligned_malloc(size_t length, size_t alignment)
{
    void *p = nullptr;
    return posix_memalign(&p, alignment, length) == 0 ? p : nullptr;
}
static void _aligned_free(void *ptr) { std::free(ptr); }
static void *_aligned_realloc(void *ptr, size_t new_length, size_t alignment)
{
    if (alignment <= alignof(std::max_align_t))
        return std::realloc(ptr, new_length);
    // realloc may lose a larger alignment.
    void *p = _aligned_malloc(new_length, alignment);
    if (p && ptr) {
        std::memcpy(p, ptr, std::min(malloc_usable_size(ptr), new_length));
        std::free(ptr);
    }
    return p;
}
#endif

static size_t effectiveAlignment(size_t alignment) { return alignment < 16 ? 16 : alignment; }

static size_t g_largestAllocation = 0;

size_t roc::largestAllocation(bool reset)
{
    const size_t largest = g_largestAllocation;
    if (reset)
        g_largestAllocation = 0;
    return largest;
}

extern "C" void *roc_alloc(size_t length, size_t alignment)
{
    if (length > g_largestAllocation)
        g_largestAllocation = length;
    void *p = _aligned_malloc(length ? length : 1, effectiveAlignment(alignment));
    if (!p) {
        std::fputs("roc-qt: out of memory\n", stderr);
        std::abort();
    }
    return p;
}

extern "C" void roc_dealloc(void *ptr, size_t)
{
    _aligned_free(ptr);
}

extern "C" void *roc_realloc(void *ptr, size_t new_length, size_t alignment)
{
    if (new_length > g_largestAllocation)
        g_largestAllocation = new_length;
    void *p = _aligned_realloc(ptr, new_length ? new_length : 1, effectiveAlignment(alignment));
    if (!p) {
        std::fputs("roc-qt: out of memory\n", stderr);
        std::abort();
    }
    return p;
}

extern "C" void roc_dbg(const uint8_t *bytes, size_t len)
{
    qDebug("[roc dbg] %.*s", static_cast<int>(len), reinterpret_cast<const char *>(bytes));
}

extern "C" void roc_expect_failed(const uint8_t *bytes, size_t len)
{
    qWarning("[roc expect failed] %.*s", static_cast<int>(len), reinterpret_cast<const char *>(bytes));
}

extern "C" void roc_crashed(const uint8_t *bytes, size_t len)
{
    std::fprintf(stderr, "[roc crashed] %.*s\n", static_cast<int>(len), reinterpret_cast<const char *>(bytes));
    std::fflush(stderr);
    std::exit(1);
}

void roc::strDecref(const RocStr &s)
{
    uint8_t *alloc = strAllocation(s);
    if (alloc && decrefIsLast(alloc))
        roc_dealloc(alloc - sizeof(size_t), alignof(size_t));
}

RocStr roc::strFromUtf8(const char *bytes, size_t len)
{
    RocStr s{};
    if (len < sizeof(RocStr)) {
        std::memcpy(&s, bytes, len);
        reinterpret_cast<uint8_t *>(&s)[sizeof(RocStr) - 1] = static_cast<uint8_t>(len) | 0x80u;
        return s;
    }
    auto *base = static_cast<uint8_t *>(roc_alloc(sizeof(size_t) + len, alignof(size_t)));
    uint8_t *data = base + sizeof(size_t);
    *refcountOf(data) = 1;
    std::memcpy(data, bytes, len);
    s.bytes = data;
    s.length = len;
    s.capacity_or_alloc_ptr = len << 1;
    return s;
}

// ---- Hosted functions -------------------------------------------------------

extern "C" void roc_qt_host_post(RocStr object, RocList message)
{
    const QString name = roc::strToQString(object);
    roc::strDecref(object);
    if (Host *host = Host::instance())
        host->post(name, message);
    else
        qtvalue::release(message);
}

extern "C" void roc_qt_host_wait(uint64_t ms)
{
    QThread::msleep(static_cast<unsigned long>(ms));
}

extern "C" void roc_qt_log_error(Logger logger, RocStr message)
{
    qWarning("[%s] %s", qPrintable(roc::strToQString(logger.object)), qPrintable(roc::strToQString(message)));
    roc::strDecref(logger.object);
    roc::strDecref(message);
}

extern "C" SQLiteExecuteHostResult roc_qt_sqlite_execute(RocStr queryStr)
{
    const QString sql = roc::strToQString(queryStr);
    roc::strDecref(queryStr);

    Host *host = Host::instance();
    if (!host || !host->db().isOpen())
        return SQLiteExecuteHostResult_make_err(
            BusyOrWriteError_make_write_error(roc::strFromUtf8("database not open", 17)));

    QSqlQuery query(host->db());
    if (!query.exec(sql)) {
        const QSqlError error = query.lastError();
        const QString code = error.nativeErrorCode(); // SQLITE_BUSY = 5, SQLITE_LOCKED = 6
        qWarning("roc-qt: SQL failed: %s: %s", qPrintable(sql), qPrintable(error.text()));
        if (code == "5" || code == "6")
            return SQLiteExecuteHostResult_make_err(BusyOrWriteError_make_busy());
        return SQLiteExecuteHostResult_make_err(
            BusyOrWriteError_make_write_error(roc::strFromQString(error.text())));
    }

    QList<QStringList> rows;
    while (query.next()) {
        QStringList row;
        for (int c = 0; c < query.record().count(); ++c)
            row.append(query.value(c).toString());
        rows.append(row);
    }
    RocList outer = roc::listAllocate<RocList>(static_cast<size_t>(rows.size()), true);
    for (qsizetype r = 0; r < rows.size(); ++r) {
        RocList inner = roc::listAllocate<RocStr>(static_cast<size_t>(rows[r].size()), true);
        for (qsizetype c = 0; c < rows[r].size(); ++c)
            static_cast<RocStr *>(inner.elements)[c] = roc::strFromQString(rows[r][c]);
        static_cast<RocList *>(outer.elements)[r] = inner;
    }
    return SQLiteExecuteHostResult_make_ok(outer);
}

namespace {
QString takeStr(RocStr s)
{
    const QString text = roc::strToQString(s);
    roc::strDecref(s);
    return text;
}
sqlite::Query takeQuery(RocStr file, RocStr sql, RocList params, uint64_t skip, uint64_t limit)
{
    const QVariantList values = sqlite::paramsFrom(qtvalue::Nodes(params));
    qtvalue::release(params);
    return {takeStr(file), takeStr(sql), values, skip, limit};
}
} // namespace

extern "C" RocList roc_qt_sqlite_query(RocStr file, RocStr sql, RocList params, uint64_t skip, uint64_t limit)
{
    return sqlite::run(takeQuery(file, sql, params, skip, limit));
}

extern "C" void roc_qt_sqlite_start(RocStr object, RocList path, uint64_t id, RocStr file, RocStr sql, RocList params,
                                    uint64_t skip, uint64_t limit)
{
    std::vector<qtvalue::OwnedNode> prefix = qtvalue::copy(qtvalue::Nodes(path));
    qtvalue::release(path);
    sqlite::start(id, takeStr(object), std::move(prefix), takeQuery(file, sql, params, skip, limit));
}

extern "C" void roc_qt_sqlite_cancel(uint64_t id) { sqlite::cancel(id); }

extern "C" RocStr roc_qt_file_write(RocStr path, RocStr text)
{
    // Keeps the old file if writing the new one fails halfway.
    QSaveFile file(Host::instance()->filePath(takeStr(path)));
    const QByteArray bytes = takeStr(text).toUtf8();
    const bool ok = file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.commit();
    return roc::strFromQString(ok ? QString() : file.errorString());
}

extern "C" RocList roc_qt_service_call(RocStr service, RocList request)
{
    const RocList answer = Services::instance().call(takeStr(service), qtvalue::Nodes(request));
    qtvalue::release(request);
    return answer;
}

extern "C" void roc_qt_service_start(RocStr service, RocStr object, RocList path, RocStr tag, uint64_t id,
                                     RocList request)
{
    std::vector<qtvalue::OwnedNode> prefix = qtvalue::copy(qtvalue::Nodes(path));
    qtvalue::release(path);
    const QString name = takeStr(service), target = takeStr(object), message = takeStr(tag);
    Services::instance().start(name, target, std::move(prefix), message, id, qtvalue::Nodes(request));
    qtvalue::release(request);
}

extern "C" void roc_qt_service_tell(RocStr service, uint64_t id, RocList input)
{
    Services::instance().tell(takeStr(service), id, qtvalue::Nodes(input));
    qtvalue::release(input);
}

extern "C" void roc_qt_service_stop(RocStr service, uint64_t id) { Services::instance().stop(takeStr(service), id); }
