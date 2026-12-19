// QtValue nodes (platform/QtValue.roc) on the C++ side: the flat, pre-order
// value list Roc uses for props, signals and messages. The host reads it in
// place (Roc's own memory, no copy) straight into Qt values, and builds it
// straight from QML's JS values; no JSON text and no QVariant detour on
// either side.
//
//   Null | Bool int | Int int | Float int=F64 bits | Str text
//   List  item... End
//   Record (Field text, value)... End
//   Tag text int=payload count, payload...
//   Splice int=first row, Int rows that go, List new rows End   (in prop changes only)
//   Move   int=row, Int the row it becomes                      (in prop changes only)
//
// A tag becomes what QML would send for it: a string without payload
// (`"CounterAtZero"`), `{ Name: payload }` with one, `{ Name: [p1, p2] }` with
// more.
#pragma once

#include <QByteArray>
#include <QJSValue>
#include <QList>
#include <QPair>
#include <QString>
#include <QVariant>

#include <bit>
#include <vector>

#include "roc_rt.h"

// `{ int : I64, kind : U8, text : Str }`; CGlue names it by hash, this is one
// of its stable aliases.
using QtNode = InvokeForHostArg2;

namespace qtvalue {

enum Kind : uint8_t { Null = 0, Bool, Int, Float, Str, List, Record, Field, Tag, End, Splice, Move };

struct Nodes
{
    const QtNode *data = nullptr;
    size_t count = 0;

    Nodes() = default;
    explicit Nodes(const RocList &list) : data(roc::listElements<QtNode>(list)), count(list.length) {}

    // The nodes in [begin, end).
    Nodes slice(size_t begin, size_t end) const
    {
        Nodes part;
        part.data = data + begin;
        part.count = end - begin;
        return part;
    }

    const QtNode &operator[](size_t i) const { return data[i]; }
};

inline double floatOf(const QtNode &node) { return std::bit_cast<double>(node.int_field); }

// The value at `pos` as Qt sees it (records are QVariantMaps, lists
// QVariantLists); `pos` moves past it.
QVariant read(const Nodes &nodes, size_t &pos);

// Position after the value at `pos`.
size_t skip(const Nodes &nodes, size_t pos);

// The fields of the record at `pos`, in order (initial props).
QList<QPair<QString, QVariant>> readRecord(const Nodes &nodes, size_t &pos);

// The tag at `pos` (a signal): its name, and its payloads.
bool readTag(const Nodes &nodes, size_t &pos, QByteArray &name, QVariantList &payloads);

// Builds a fresh Roc `List(Node)`; Roc takes ownership of the result.
class Builder
{
public:
    void add(uint8_t kind, const QString &text = {}, int64_t value = 0);
    void tag(const QString &name, int64_t payloads) { add(Tag, name, payloads); }
    void value(const QJSValue &value);
    void value(const QVariant &value);
    RocList finish();

private:
    std::vector<QtNode> m_nodes;
};

// A deep copy of nodes the host keeps past the Roc call that made them
// (hot-reload snapshots); `toRoc` makes a fresh Roc list again.
struct OwnedNode
{
    uint8_t kind;
    int64_t value;
    QByteArray text;
};
std::vector<OwnedNode> copy(const Nodes &nodes);
RocList toRoc(const std::vector<OwnedNode> &nodes);

// Drop one reference to a node list (and its strings when it's the last).
void release(const RocList &nodes);

// A value copied out of Roc's nodes into bytes the host owns, to be made a Qt
// value later, or never: a list model keeps its rows this way and converts a
// row when QML asks for it (RocListModel.h). Nothing in the bytes points into
// Roc's memory, so they outlive the call, the node list and the app's DLL.
//
// `pack` appends the value at `pos` to `out` and moves `pos` past it. With
// `asRow`, a record is kept without its field names (the row type of the list
// has them), and `packedField` reads one of its values without the others.
// Equal values give equal bytes.
void pack(const Nodes &nodes, size_t &pos, bool asRow, QByteArray &out);
// What `read` would have made of the nodes. A record packed as a row comes
// back as the list of its values.
QVariant unpack(const QByteArray &packed);
bool isPackedRow(const QByteArray &packed);
// The value of field `index` of a record packed as a row; nothing if it has
// no such field.
QVariant packedField(const QByteArray &packed, int index);
QVariantList packedFields(const QByteArray &packed);

} // namespace qtvalue
