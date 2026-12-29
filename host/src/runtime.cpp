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
#include <thread>
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#else
#include <sys/mman.h>
#endif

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

// EXPERIMENT (tokens-research): see "Tokens" below. Token blocks are in an
// address range of the host's own, the slab, and never go to _aligned_free.
namespace {
uintptr_t g_slabBegin = 0; // set before main; until then nothing is in the slab
size_t g_slabBytes = 0;
} // namespace

// What every free pays for tokens: one subtraction and one compare.
static inline bool inSlab(const void *ptr) { return reinterpret_cast<uintptr_t>(ptr) - g_slabBegin < g_slabBytes; }
static void slotFreed(void *ptr);
static void slotReallocated(void *ptr, void *to, size_t new_length);

extern "C" void roc_dealloc(void *ptr, size_t)
{
    if (inSlab(ptr))
        return slotFreed(ptr);
    _aligned_free(ptr);
}

extern "C" void *roc_realloc(void *ptr, size_t new_length, size_t alignment)
{
    // Nothing in `Token` makes Roc do this to a token's block. If it does, the list
    // moves out of the slab, the host can't follow it, and the token is lost: said
    // loudly, and counted as a free.
    if (inSlab(ptr)) {
        void *to = roc_alloc(new_length, alignment);
        slotReallocated(ptr, to, new_length);
        return to;
    }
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

// A token's block is a `List(U8)` of one element in a slot of the slab: one
// address range the host reserves at start and commits as it fills. Roc sees a
// slot as the list's allocation (the refcount, then the element) and frees it
// with `roc_dealloc(slot)`, which knows it by its address alone (`inSlab`); the
// slot itself says whose block it is. Frees of anything else take no lock and
// look nothing up.

namespace {
struct Slot
{
    intptr_t refcount; // Roc's
    uint8_t data[8];   // the list's one element, then nothing
    uint64_t kind;
    uint64_t id; // of a free slot: the next free slot's index + 1, 0 for none
};
static_assert(sizeof(Slot) == 32 && offsetof(Slot, data) == sizeof(intptr_t));
constexpr uint8_t BlockByte = 'T';
constexpr size_t SlabSlots = size_t(1) << 22; // blocks at once: 128 MB of addresses
constexpr size_t CommitSlots = 65536 / sizeof(Slot);

#ifdef _WIN32
void *reserveAddresses(size_t bytes) { return VirtualAlloc(nullptr, bytes, MEM_RESERVE, PAGE_NOACCESS); }
bool commitAddresses(void *at, size_t bytes) { return VirtualAlloc(at, bytes, MEM_COMMIT, PAGE_READWRITE) != nullptr; }
#else
void *reserveAddresses(size_t bytes)
{
    void *p = mmap(nullptr, bytes, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    return p == MAP_FAILED ? nullptr : p;
}
bool commitAddresses(void *at, size_t bytes) { return mprotect(at, bytes, PROT_READ | PROT_WRITE) == 0; }
#endif

// Before main and before any Roc code: the range never moves, and nothing reads
// these two under a lock.
const bool g_slabReserved = [] {
    if (void *p = reserveAddresses(SlabSlots * sizeof(Slot))) {
        g_slabBegin = reinterpret_cast<uintptr_t>(p);
        g_slabBytes = SlabSlots * sizeof(Slot);
        return true;
    }
    return false;
}();

Slot *slabSlot(size_t index) { return reinterpret_cast<Slot *>(g_slabBegin) + index; }

struct TokenKey
{
    uint64_t kind, id;
    bool operator<(const TokenKey &o) const { return kind != o.kind ? kind < o.kind : id < o.id; }
};
struct TokenTable
{
    std::mutex mutex;
    size_t used = 0, committed = 0; // slots handed out at least once, slots with memory
    size_t firstFree = 0;           // index + 1 of a free slot, 0 for none
    size_t blocks = 0;              // slots that are blocks now
    std::map<TokenKey, size_t> live; // blocks and pins of each id
    std::vector<TokenKey> freed;     // ids that lost a block since the last flush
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

// A slot for a new block. Under the table's lock.
Slot *takeSlot(TokenTable &table)
{
    if (table.firstFree) {
        Slot *slot = slabSlot(table.firstFree - 1);
        table.firstFree = static_cast<size_t>(slot->id);
        return slot;
    }
    if (!g_slabReserved || table.used == SlabSlots)
        qFatal("roc-qt: no room for another token's block (%zu at once at most)", SlabSlots);
    if (table.used == table.committed) {
        if (!commitAddresses(slabSlot(table.committed), CommitSlots * sizeof(Slot)))
            qFatal("roc-qt: out of memory for tokens' blocks");
        table.committed += CommitSlots;
    }
    return slabSlot(table.used++);
}

// The id whose block `slot` was; the slot is free again. Under the table's lock.
TokenKey giveSlot(TokenTable &table, void *ptr)
{
    const uintptr_t offset = reinterpret_cast<uintptr_t>(ptr) - g_slabBegin;
    if (offset % sizeof(Slot) != 0 || offset / sizeof(Slot) >= table.used)
        qFatal("roc-qt: Roc freed %p, which is in no token's block", ptr);
    Slot *slot = static_cast<Slot *>(ptr);
    const TokenKey key{slot->kind, slot->id};
    slot->kind = 0;
    slot->id = table.firstFree;
    table.firstFree = offset / sizeof(Slot) + 1;
    --table.blocks;
    return key;
}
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

static void slotFreed(void *ptr)
{
    TokenTable &table = tokenTable();
    std::unique_lock lock(table.mutex);
    tokenReleased(table, lock, giveSlot(table, ptr));
}

static void slotReallocated(void *ptr, void *to, size_t new_length)
{
    const Slot *slot = static_cast<const Slot *>(ptr);
    qCritical("roc-qt: Roc reallocated the block of token %llu/%llu, so it no longer holds it: nothing may change "
              "a Token's block",
              static_cast<unsigned long long>(slot->kind), static_cast<unsigned long long>(slot->id));
    // The refcount and the element, as `realloc` keeps what was there.
    std::memcpy(to, ptr, std::min(new_length, sizeof(intptr_t) + 1));
    slotFreed(ptr);
}

roc::tokens::Pin::Pin(uint64_t kind, uint64_t id) : kind(kind), id(id) {} // counted by pinOf, under its lock

roc::tokens::Pin::~Pin()
{
    TokenTable &table = tokenTable();
    std::unique_lock lock(table.mutex);
    tokenReleased(table, lock, TokenKey{kind, id});
}

std::shared_ptr<const roc::tokens::Pin> roc::tokens::pinOf(const RocList &block)
{
    const uint8_t *alloc = roc::listAllocation(block);
    if (!alloc || !inSlab(alloc - sizeof(intptr_t)))
        return nullptr;
    // The node holds the block, so the slot is this token's while we read it.
    const Slot *slot = reinterpret_cast<const Slot *>(alloc - sizeof(intptr_t));
    const TokenKey key{slot->kind, slot->id};
    TokenTable &table = tokenTable();
    std::lock_guard lock(table.mutex);
    ++table.live[key];
    return std::make_shared<const Pin>(key.kind, key.id);
}

std::shared_ptr<const roc::tokens::Pin> roc::tokens::hold(uint64_t kind, uint64_t id)
{
    TokenTable &table = tokenTable();
    std::lock_guard lock(table.mutex);
    ++table.live[TokenKey{kind, id}];
    return std::make_shared<const Pin>(kind, id);
}

// Out of line, as in `roc_dealloc` the test is inlined but has to be there.
Q_NEVER_INLINE static bool isTokenBlock(const void *ptr) { return inSlab(ptr); }

uint64_t roc::tokens::measureMisses(uint64_t times)
{
    // Blocks as Roc frees them, none a token: what every other free pays.
    std::vector<void *> blocks(1000);
    for (void *&block : blocks)
        block = roc_alloc(64, 8);
    size_t hits = 0;
    QElapsedTimer timer;
    timer.start();
    for (uint64_t i = 0; i < times; ++i)
        hits += isTokenBlock(blocks[i % blocks.size()]);
    const uint64_t ns = static_cast<uint64_t>(timer.nsecsElapsed());
    for (void *block : blocks)
        roc_dealloc(block, 8);
    if (hits)
        qFatal("roc-qt: a heap block in the token slab");
    return ns;
}

uint64_t roc::tokens::measureTokens(uint64_t times)
{
    QElapsedTimer timer;
    timer.start();
    for (uint64_t i = 0; i < times; ++i)
        roc::listDecrefPlain<uint8_t>(mint(99, i));
    const uint64_t ns = static_cast<uint64_t>(timer.nsecsElapsed());
    flush();
    std::lock_guard lock(tokenTable().mutex);
    std::erase_if(tokenTable().gone, [](const TokenKey &key) { return key.kind == 99; });
    return ns;
}

bool roc::tokens::checkRealloc()
{
    // What `roc_realloc` does with a block: moves it out of the slab, keeps its
    // bytes, and the id loses the block.
    const size_t before = blocks();
    RocList block = mint(98, 1);
    auto *alloc = static_cast<uint8_t *>(block.elements) - sizeof(intptr_t);
    auto *moved = static_cast<uint8_t *>(roc_realloc(alloc, 64, 8));
    const bool ok = !inSlab(moved) && *reinterpret_cast<intptr_t *>(moved) == 1 && moved[sizeof(intptr_t)] == BlockByte
                    && blocks() == before && !isLive(98, 1);
    roc_dealloc(moved, 8);
    flush();
    std::lock_guard lock(tokenTable().mutex);
    std::erase_if(tokenTable().gone, [](const TokenKey &key) { return key.kind == 98; });
    return ok;
}

bool roc::tokens::checkThreads()
{
    // Blocks made and freed on threads other than the GUI's, as a worker that lets
    // go of a message does: first each thread makes blocks and frees half of them
    // as it goes, then each frees the rest of another thread's.
    constexpr uint64_t Kind = 97, Threads = 4, PerThread = 20000;
    TokenTable &table = tokenTable();
    const size_t before = blocks();
    size_t usedBefore;
    {
        std::lock_guard lock(table.mutex);
        usedBefore = table.used;
    }
    std::vector<std::vector<RocList>> kept(Threads);
    std::vector<std::thread> threads;
    for (uint64_t t = 0; t < Threads; ++t)
        threads.emplace_back([t, &kept] {
            std::vector<RocList> held;
            for (uint64_t i = 0; i < PerThread; ++i) {
                held.push_back(mint(Kind, t * PerThread + i));
                if (i % 2) { // the one before it, so the free list is not just last in, first out
                    std::swap(held[held.size() - 1], held[held.size() - 2]);
                    roc::listDecrefPlain<uint8_t>(held.back());
                    held.pop_back();
                }
            }
            kept[t] = std::move(held);
        });
    for (std::thread &thread : threads)
        thread.join();
    const bool halfLive = blocks() == before + Threads * PerThread / 2;
    threads.clear();
    for (uint64_t t = 0; t < Threads; ++t)
        threads.emplace_back([&kept, other = (t + 1) % Threads] {
            for (const RocList &block : kept[other])
                roc::listDecrefPlain<uint8_t>(block);
        });
    for (std::thread &thread : threads)
        thread.join();
    flush();
    std::lock_guard lock(table.mutex);
    size_t freeSlots = 0;
    for (size_t at = table.firstFree; at && freeSlots <= table.used; at = static_cast<size_t>(slabSlot(at - 1)->id))
        ++freeSlots;
    const bool none = std::none_of(table.live.begin(), table.live.end(), [](const auto &entry) { return entry.first.kind == Kind; });
    const size_t gone = std::erase_if(table.gone, [](const TokenKey &key) { return key.kind == Kind; });
    if (!halfLive || table.blocks != before || !none || gone != Threads * PerThread
        || freeSlots != table.used - table.blocks || table.used > usedBefore + Threads * PerThread)
        qWarning("roc-qt: tokens on threads: halfLive %d, blocks %zu (before %zu), none live %d, gone %zu, free %zu of %zu",
                 halfLive, table.blocks, before, none, gone, freeSlots, table.used);
    return halfLive && table.blocks == before && none && gone == Threads * PerThread
           && freeSlots == table.used - table.blocks && table.used <= usedBefore + Threads * PerThread;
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

RocList roc::tokens::mint(uint64_t kind, uint64_t id)
{
    TokenTable &table = tokenTable();
    std::lock_guard lock(table.mutex);
    Slot *slot = takeSlot(table);
    slot->refcount = 1;
    std::memset(slot->data, 0, sizeof slot->data);
    slot->data[0] = BlockByte;
    slot->kind = kind;
    slot->id = id;
    ++table.blocks;
    ++table.live[TokenKey{kind, id}];
    ++table.minted;
    RocList block{};
    block.elements = slot->data;
    block.length = 1;
    block.capacity_or_alloc_ptr = 1u << 1;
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
    return tokenTable().blocks;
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

extern "C" RocList roc_qt_host_token(uint64_t kind, uint64_t id) { return roc::tokens::mint(kind, id); }

extern "C" uint64_t roc_qt_host_token_stat(uint64_t which)
{
    switch (which) {
    case 0: return roc::tokens::liveIds().size();
    case 1: return roc::tokens::blocks();
    case 2: return roc::tokens::goneIds().size();
    case 10: return roc::tokens::measureMisses(1000000);
    case 11: return roc::tokens::measureTokens(100000);
    case 12: return roc::tokens::checkRealloc() ? 1 : 0;
    case 13: return roc::tokens::checkThreads() ? 1 : 0;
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
