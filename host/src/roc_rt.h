// Roc runtime values on the C++ side: reading, building and releasing Str,
// List and Box. The struct layouts come from generated/roc_platform_abi.h
// (`roc glue` with CGlue.roc); this file adds the refcount rules CGlue doesn't
// emit helpers for yet (see roc/src/builtins/{str,list,utils}.zig).
//
// - Every heap value has an isize refcount just before its data pointer;
//   0 means static data, never freed.
// - A list whose elements are refcounted has one more word before that:
//   the element count of the whole allocation (read when a seamless slice
//   frees it).
// - Str: a set high bit in `length` means a small string, stored inline with
//   its length in the last byte. The low bit of `capacity_or_alloc_ptr` marks
//   a seamless slice (Str and List), whose allocation pointer is the rest.
#pragma once

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <memory>
#include <vector>

#include <QByteArray>
#include <QString>

#include "generated/roc_platform_abi.h"

// EXPERIMENT (tokens-research): not in the generated header.
extern "C" RocList roc_qt_host_token(uint64_t kind, uint64_t id);
extern "C" uint64_t roc_qt_host_token_stat(uint64_t which);

namespace roc {

// EXPERIMENT (tokens-research, ideas/tokens.md): blocks the host gives to Roc
// inside a `Token` and hears the freeing of. Several blocks can stand for one
// (kind, id): the host makes a new one where it copied nodes out of Roc's memory
// and makes Roc nodes of them again (a hot reload, a message to one of a group),
// and holds a `Pin` in between. When the last block and the last pin of an id
// are gone, the id is "gone", which is found out after the call that freed it
// (queued), not inside Roc's free.
namespace tokens {
// A new block for the id: a `List(U8)` of one element with one reference, in
// the host's slab (runtime.cpp), so `roc_dealloc` knows it by its address.
RocList mint(uint64_t kind, uint64_t id);
// What the host holds of a token while it has no block of it: the id counts as
// held until the last copy of the pin is gone. Made and dropped on any thread.
struct Pin
{
    uint64_t kind, id;
    Pin(uint64_t kind, uint64_t id);
    ~Pin();
    Pin(const Pin &) = delete;
};
// A pin for the id whose block `block` is; null for any other list.
std::shared_ptr<const Pin> pinOf(const RocList &block);
// A pin for the id without a block: an object QML made holds its id with one, as
// Roc holds one it made with a block (RocGroup).
std::shared_ptr<const Pin> hold(uint64_t kind, uint64_t id);
// For the measurements: nanoseconds for `times` of the test `roc_dealloc` makes
// of a block that is no token's (whether it is in the slab), and for `times`
// tokens made and freed.
uint64_t measureMisses(uint64_t times);
uint64_t measureTokens(uint64_t times);
// Whether `roc_realloc` of a block moves it out of the slab, keeps its bytes and
// counts as its free (it says so loudly as well).
bool checkRealloc();
// Whether blocks made and freed on other threads, some freed on another than made
// them, leave the counts and the free list right and are all gone after a flush.
bool checkThreads();
// EXPERIMENT (owning-research): ids the host picks for objects made with a
// handle start here, so they are told apart from ids the app picked.
constexpr uint64_t FirstObjectId = 1000000;
uint64_t freshId();
// The kind of the tokens that stand for the objects of the group `name`: the same
// number `Slots.kind_of` makes of the name in Roc.
uint64_t kindOfGroup(const QByteArray &name);
// Whether the id has a block or a pin.
bool isLive(uint64_t kind, uint64_t id);
size_t blocks();
size_t minted();
// Ids with a block, in order; ids that are gone, in the order they went.
std::vector<uint64_t> liveIds();
std::vector<uint64_t> goneIds();
// Looks now at the ids whose blocks were freed since the last time.
void flush();
// Called for each id that is gone (kind, id), on the GUI thread.
void onGone(void (*handler)(uint64_t kind, uint64_t id));
} // namespace tokens

// The largest block Roc asked for since the last call with `reset`, in bytes.
// A UI test checks with it that a handler changed a long list where it is: a
// copy of the list would be a block of the list's size (UiScript.h).
size_t largestAllocation(bool reset);

inline bool strIsSmall(const RocStr &s) { return static_cast<intptr_t>(s.length) < 0; }

inline size_t strLen(const RocStr &s)
{
    if (strIsSmall(s))
        return reinterpret_cast<const uint8_t *>(&s)[sizeof(RocStr) - 1] & 0x7Fu;
    return s.length;
}

inline const char *strData(const RocStr &s)
{
    return strIsSmall(s) ? reinterpret_cast<const char *>(&s) : reinterpret_cast<const char *>(s.bytes);
}

inline QByteArray strToBytes(const RocStr &s) { return QByteArray(strData(s), static_cast<qsizetype>(strLen(s))); }
inline QString strToQString(const RocStr &s) { return QString::fromUtf8(strData(s), static_cast<qsizetype>(strLen(s))); }

inline intptr_t *refcountOf(void *data) { return reinterpret_cast<intptr_t *>(static_cast<uint8_t *>(data) - sizeof(intptr_t)); }

inline void incref(void *data)
{
    if (!data)
        return;
    intptr_t *rc = refcountOf(data);
    if (*rc != 0)
        *rc += 1;
}

// Drops one reference; true if it was the last one and the caller must free.
inline bool decrefIsLast(void *data)
{
    intptr_t *rc = refcountOf(data);
    if (*rc == 0)
        return false;
    *rc -= 1;
    return *rc == 0;
}

inline uint8_t *strAllocation(const RocStr &s)
{
    if (strIsSmall(s))
        return nullptr;
    if (s.capacity_or_alloc_ptr & 1u)
        return reinterpret_cast<uint8_t *>(s.capacity_or_alloc_ptr & ~uintptr_t(1));
    return s.bytes;
}

void strDecref(const RocStr &s);
RocStr strFromUtf8(const char *bytes, size_t len);
inline RocStr strFromBytes(const QByteArray &b) { return strFromUtf8(b.constData(), static_cast<size_t>(b.size())); }
inline RocStr strFromQString(const QString &s) { return strFromBytes(s.toUtf8()); }

inline uint8_t *listAllocation(const RocList &l)
{
    if (l.capacity_or_alloc_ptr & 1u)
        return reinterpret_cast<uint8_t *>(l.capacity_or_alloc_ptr & ~uintptr_t(1));
    return static_cast<uint8_t *>(l.elements);
}

inline size_t headerBytes(size_t elementAlign, bool elementsRefcounted)
{
    const size_t required = elementsRefcounted ? 2 * sizeof(size_t) : sizeof(size_t);
    return required > elementAlign ? required : elementAlign;
}

// A fresh list with refcount 1 and room for `count` elements of `T`, length
// set to `count`. The caller fills every element.
template <typename T>
RocList listAllocate(size_t count, bool elementsRefcounted)
{
    RocList list{nullptr, 0, 0};
    if (count == 0)
        return list;
    const size_t extra = headerBytes(alignof(T), elementsRefcounted);
    const size_t align = alignof(T) > sizeof(size_t) ? alignof(T) : sizeof(size_t);
    auto *base = static_cast<uint8_t *>(roc_alloc(extra + count * sizeof(T), align));
    uint8_t *data = base + extra;
    *refcountOf(data) = 1;
    if (elementsRefcounted)
        reinterpret_cast<size_t *>(data)[-2] = count;
    list.elements = data;
    list.length = count;
    list.capacity_or_alloc_ptr = count << 1;
    return list;
}

// Release a list whose elements are refcounted; `release` drops one element.
template <typename T, typename Release>
void listDecref(const RocList &l, Release release)
{
    uint8_t *alloc = listAllocation(l);
    if (!alloc || !decrefIsLast(alloc))
        return;
    const size_t count = (l.capacity_or_alloc_ptr & 1u) ? reinterpret_cast<size_t *>(alloc)[-2] : l.length;
    T *elements = reinterpret_cast<T *>(alloc);
    for (size_t i = 0; i < count; ++i)
        release(elements[i]);
    const size_t align = alignof(T) > sizeof(size_t) ? alignof(T) : sizeof(size_t);
    roc_dealloc(alloc - headerBytes(alignof(T), true), align);
}

// Release a list whose elements are not refcounted (List(U8), List(U32)).
template <typename T>
void listDecrefPlain(const RocList &l)
{
    uint8_t *alloc = listAllocation(l);
    if (!alloc || !decrefIsLast(alloc))
        return;
    const size_t align = alignof(T) > sizeof(size_t) ? alignof(T) : sizeof(size_t);
    roc_dealloc(alloc - headerBytes(alignof(T), false), align);
}

template <typename T>
const T *listElements(const RocList &l) { return static_cast<const T *>(l.elements); }

} // namespace roc
