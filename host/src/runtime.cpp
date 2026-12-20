// Roc's runtime symbols and the platform's hosted functions. Linked into the
// app executable; the dev host hands the same functions to app DLLs.

#include <QCoreApplication>
#include <QElapsedTimer>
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
#include <map>
#include <mutex>
#include <unordered_map>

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

// EXPERIMENT (tokens-research): see "Tokens" below.
static void tokenFreed(void *ptr);
static bool g_anyTokens = false;

extern "C" void roc_dealloc(void *ptr, size_t)
{
    if (g_anyTokens)
        tokenFreed(ptr);
    _aligned_free(ptr);
}

extern "C" void *roc_realloc(void *ptr, size_t new_length, size_t alignment)
{
    // Nothing in `Token` makes Roc do this to a token's block. If it does, the block
    // is another one afterwards, which the host doesn't know: the token is lost.
    if (g_anyTokens)
        tokenFreed(ptr);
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

// ---- Tokens (EXPERIMENT, tokens-research) ----------------------------------

namespace {
struct TokenKey
{
    uint64_t kind, id;
    bool operator<(const TokenKey &o) const { return kind != o.kind ? kind < o.kind : id < o.id; }
};
struct TokenTable
{
    std::mutex mutex;
    std::unordered_map<void *, TokenKey> blocks; // the pointer roc_dealloc gets
    std::map<TokenKey, size_t> live;             // blocks and pins of each id
    std::vector<TokenKey> freed;                 // ids that lost a block since the last flush
    std::vector<TokenKey> gone;
    size_t minted = 0;
    uint64_t lastId = roc::tokens::FirstObjectId - 1; // ids the host picked for objects
    bool flushQueued = false;
    void (*handler)(uint64_t, uint64_t) = nullptr;
};
TokenTable &tokenTable()
{
    static TokenTable *table = new TokenTable; // never destroyed: frees come until the process ends
    return *table;
}
constexpr char TokenPrefix[] = "roc-qt:token:";
constexpr size_t TokenTextLen = sizeof(TokenPrefix) - 1 + 8 + 1 + 16;
} // namespace

// One holder of `key` less. Unlocks.
static void tokenReleased(TokenTable &table, std::unique_lock<std::mutex> &lock, TokenKey key)
{
    if (--table.live[key] == 0)
        table.live.erase(key);
    table.freed.push_back(key);
    const bool queue = !table.flushQueued;
    table.flushQueued = true;
    lock.unlock();
    // Not here: Roc is in the middle of a free. After the call that is running.
    if (queue && QCoreApplication::instance())
        QMetaObject::invokeMethod(QCoreApplication::instance(), [] { roc::tokens::flush(); }, Qt::QueuedConnection);
}

static void tokenFreed(void *ptr)
{
    TokenTable &table = tokenTable();
    std::unique_lock lock(table.mutex);
    const auto found = table.blocks.find(ptr);
    if (found == table.blocks.end())
        return;
    const TokenKey key = found->second;
    table.blocks.erase(found);
    tokenReleased(table, lock, key);
}

roc::tokens::Pin::Pin(uint64_t kind, uint64_t id) : kind(kind), id(id) {} // counted by pinOf, under its lock

roc::tokens::Pin::~Pin()
{
    TokenTable &table = tokenTable();
    std::unique_lock lock(table.mutex);
    tokenReleased(table, lock, TokenKey{kind, id});
}

std::shared_ptr<const roc::tokens::Pin> roc::tokens::pinOf(const RocStr &text)
{
    if (!g_anyTokens || roc::strIsSmall(text) || (text.capacity_or_alloc_ptr & 1u))
        return nullptr;
    TokenTable &table = tokenTable();
    std::lock_guard lock(table.mutex);
    const auto found = table.blocks.find(text.bytes - sizeof(size_t));
    if (found == table.blocks.end())
        return nullptr;
    ++table.live[found->second];
    return std::make_shared<const Pin>(found->second.kind, found->second.id);
}

uint64_t roc::tokens::measureMisses(uint64_t times)
{
    // Blocks as Roc frees them, none a token: what every other free pays.
    std::vector<void *> blocks(1000);
    for (void *&block : blocks)
        block = roc_alloc(64, 8);
    QElapsedTimer timer;
    timer.start();
    for (uint64_t i = 0; i < times; ++i)
        tokenFreed(blocks[i % blocks.size()]);
    const uint64_t ns = static_cast<uint64_t>(timer.nsecsElapsed());
    for (void *block : blocks)
        roc_dealloc(block, 8);
    return ns;
}

uint64_t roc::tokens::measureTokens(uint64_t times)
{
    QElapsedTimer timer;
    timer.start();
    for (uint64_t i = 0; i < times; ++i)
        roc::strDecref(mint(99, i));
    const uint64_t ns = static_cast<uint64_t>(timer.nsecsElapsed());
    flush();
    std::lock_guard lock(tokenTable().mutex);
    std::erase_if(tokenTable().gone, [](const TokenKey &key) { return key.kind == 99; });
    return ns;
}

void roc::tokens::flush()
{
    TokenTable &table = tokenTable();
    std::vector<TokenKey> gone;
    {
        std::lock_guard lock(table.mutex);
        table.flushQueued = false;
        std::sort(table.freed.begin(), table.freed.end());
        table.freed.erase(std::unique(table.freed.begin(), table.freed.end(),
                                      [](const TokenKey &a, const TokenKey &b) { return !(a < b) && !(b < a); }),
                          table.freed.end());
        for (const TokenKey &key : table.freed)
            if (!table.live.contains(key))
                gone.push_back(key);
        table.freed.clear();
        table.gone.insert(table.gone.end(), gone.begin(), gone.end());
    }
    for (const TokenKey &key : gone) {
        if (qEnvironmentVariableIsSet("ROC_QT_TOKEN_LOG"))
            qInfo("roc-qt token: %llu/%llu is gone", static_cast<unsigned long long>(key.kind),
                  static_cast<unsigned long long>(key.id));
        if (table.handler)
            table.handler(key.kind, key.id);
    }
}

void roc::tokens::onGone(void (*handler)(uint64_t, uint64_t)) { tokenTable().handler = handler; }

RocStr roc::tokens::mint(uint64_t kind, uint64_t id)
{
    char text[TokenTextLen + 1];
    std::snprintf(text, sizeof text, "%s%08llx:%016llx", TokenPrefix, static_cast<unsigned long long>(kind),
                  static_cast<unsigned long long>(id));
    const RocStr block = roc::strFromUtf8(text, TokenTextLen); // on the heap: longer than a small string
    TokenTable &table = tokenTable();
    std::lock_guard lock(table.mutex);
    table.blocks.emplace(block.bytes - sizeof(size_t), TokenKey{kind, id});
    ++table.live[TokenKey{kind, id}];
    ++table.minted;
    g_anyTokens = true;
    return block;
}

uint64_t roc::tokens::kindOfGroup(const QByteArray &name)
{
    uint64_t hash = 7;
    for (const char byte : name)
        hash = hash * 31 + static_cast<uint8_t>(byte);
    return hash | (uint64_t(1) << 63);
}

bool roc::tokens::isLive(uint64_t kind, uint64_t id)
{
    std::lock_guard lock(tokenTable().mutex);
    return tokenTable().live.contains(TokenKey{kind, id});
}

uint64_t roc::tokens::freshId()
{
    std::lock_guard lock(tokenTable().mutex);
    return ++tokenTable().lastId;
}

size_t roc::tokens::blocks()
{
    std::lock_guard lock(tokenTable().mutex);
    return tokenTable().blocks.size();
}

size_t roc::tokens::minted()
{
    std::lock_guard lock(tokenTable().mutex);
    return tokenTable().minted;
}

std::vector<uint64_t> roc::tokens::liveIds()
{
    std::lock_guard lock(tokenTable().mutex);
    std::vector<uint64_t> ids;
    for (const auto &[key, count] : tokenTable().live)
        ids.push_back(key.id);
    return ids;
}

std::vector<uint64_t> roc::tokens::goneIds()
{
    std::lock_guard lock(tokenTable().mutex);
    std::vector<uint64_t> ids;
    for (const TokenKey &key : tokenTable().gone)
        ids.push_back(key.id);
    return ids;
}

extern "C" RocStr roc_qt_host_token(uint64_t kind, uint64_t id) { return roc::tokens::mint(kind, id); }

extern "C" uint64_t roc_qt_host_token_stat(uint64_t which)
{
    switch (which) {
    case 0: return roc::tokens::liveIds().size();
    case 1: return roc::tokens::blocks();
    case 2: return roc::tokens::goneIds().size();
    case 10: return roc::tokens::measureMisses(1000000);
    case 11: return roc::tokens::measureTokens(100000);
    // EXPERIMENT (owning-research): an id for a new object, and a clock for measurements in Roc.
    case 20: return roc::tokens::freshId();
    case 21: {
        static QElapsedTimer clock;
        if (!clock.isValid())
            clock.start();
        return static_cast<uint64_t>(clock.nsecsElapsed());
    }
    default: return roc::tokens::minted();
    }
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
