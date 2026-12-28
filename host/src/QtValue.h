// QtValue nodes (platform/QtValue.roc) on the C++ side: the flat, pre-order
// value list Roc uses for props, signals and messages. The host reads it in
// place (Roc's own memory, no copy) straight into Qt values, and builds it
// straight from QML's JS values; no JSON text and no QVariant detour on
// either side.
//
// A node is the tag union `QtValue.Node`; `kind` is its tag, and `number`,
// `text` and `list` read its payload:
//
//   Null | Bool number=0/1 | Int number | Float number=F64 bits
//   Dec number=F64 bits, text=exact digits (QML gets the F64)
//   Str text | Bytes list(U8) | Words list(U32) | DateTime number=ms since 1970 UTC
//   List  item... End                    (also WholeList: all rows of a QtList that isn't a prop)
//   Record (Field text | Prop text, value)... End
//   Tag text number=payload count, payload...
//   Object text=name number=id | Token number=id list=block (List(U8), [] for none) | Member number=id text=maker
//   PropAt number=index, value          (in prop changes only)
//   Splice number=first row, Int rows that go, List new rows End   (in prop changes only)
//   Move   number=row, Int the row it becomes                      (in prop changes only)
//
// A tag becomes what QML would send for it: a string without payload
// (`"CounterAtZero"`), `{ Name: payload }` with one, `{ Name: [p1, p2] }` with
// more.
#pragma once

#include <QByteArray>
#include <QJSValue>
#include <QList>
#include <QObject>
#include <QPair>
#include <QString>
#include <QVariant>

#include <bit>
#include <vector>

#include "roc_rt.h"

// The tag union `QtValue.Node`; CGlue names it by its tags, this is one of its
// stable aliases.
using QtNode = InvokeForHostArg2;

// CGlue's name for a tag of the union. A new variant changes the prefix: it is
// the tags in alphabetical order.
#define QTVALUE_NODE_TAG(name) \
    BoolOrBytesOrDateTimeOrDecOrEndOrFieldOrFloatOrIntOrListStartOrLogOrMemberOrMoveOrNullOrObjectOrPropOrPropAtOrRecordStartOrSpliceOrStrOrTagOrTokenOrWholeListStartOrWordsTag_##name

namespace qtvalue {

// The tags, under the host's names. `Object`: an object Roc names (a
// `Slots.Address`), made the QObject when read.
enum Kind : uint8_t {
    Null = QTVALUE_NODE_TAG(Null),
    Bool = QTVALUE_NODE_TAG(Bool),
    Int = QTVALUE_NODE_TAG(Int),
    Float = QTVALUE_NODE_TAG(Float),
    Dec = QTVALUE_NODE_TAG(Dec),
    Str = QTVALUE_NODE_TAG(Str),
    Bytes = QTVALUE_NODE_TAG(Bytes),
    Words = QTVALUE_NODE_TAG(Words),
    DateTime = QTVALUE_NODE_TAG(DateTime),
    List = QTVALUE_NODE_TAG(ListStart),
    WholeList = QTVALUE_NODE_TAG(WholeListStart),
    Record = QTVALUE_NODE_TAG(RecordStart),
    Field = QTVALUE_NODE_TAG(Field),
    Prop = QTVALUE_NODE_TAG(Prop),
    PropAt = QTVALUE_NODE_TAG(PropAt),
    Tag = QTVALUE_NODE_TAG(Tag),
    End = QTVALUE_NODE_TAG(End),
    Splice = QTVALUE_NODE_TAG(Splice),
    Move = QTVALUE_NODE_TAG(Move),
    Log = QTVALUE_NODE_TAG(Log),
    Object = QTVALUE_NODE_TAG(Object),
    Token = QTVALUE_NODE_TAG(Token),
    Member = QTVALUE_NODE_TAG(Member),
};

inline Kind kind(const QtNode &node) { return static_cast<Kind>(node.tag); }

// The number a node carries (see the top of this file); 0 if it has none.
inline int64_t number(const QtNode &node)
{
    switch (kind(node)) {
    case Bool: return node.payload.bool_field ? 1 : 0;
    case Int: return node.payload.int_field;
    case Float: return static_cast<int64_t>(node.payload.float_field);
    case Dec: return static_cast<int64_t>(node.payload.dec._0);
    case DateTime: return node.payload.date_time;
    case PropAt: return static_cast<int64_t>(node.payload.prop_at);
    case Tag: return static_cast<int64_t>(node.payload.tag._1);
    case Splice: return static_cast<int64_t>(node.payload.splice);
    case Move: return static_cast<int64_t>(node.payload.move);
    case Log: return static_cast<int64_t>(node.payload.log);
    case Object: return node.payload.object._1;
    case Token: return static_cast<int64_t>(node.payload.token._0);
    case Member: return static_cast<int64_t>(node.payload.member._0);
    default: return 0;
    }
}

// The text a node carries (see the top of this file); an empty one if none.
inline const RocStr &text(const QtNode &node)
{
    static const RocStr none{};
    switch (kind(node)) {
    case Str: return node.payload.str;
    case Field: return node.payload.field;
    case Prop: return node.payload.prop;
    case Tag: return node.payload.tag._0;
    case Object: return node.payload.object._0;
    case Dec: return node.payload.dec._1;
    case Member: return node.payload.member._1;
    default: return none;
    }
}

// The list of `Bytes` (U8) or `Words` (U32), or a `Token`'s block (U8); an empty
// one for other nodes.
inline const RocList &list(const QtNode &node)
{
    static const RocList none{};
    switch (kind(node)) {
    case Bytes: return node.payload.bytes;
    case Words: return node.payload.words;
    case Token: return node.payload.token._1;
    default: return none;
    }
}

// The bytes of `Bytes` or `Words` (4 a word, as they are in memory), in place.
inline QByteArrayView rawBytes(const QtNode &node)
{
    const RocList &l = list(node);
    const qsizetype size = static_cast<qsizetype>(l.length) * (kind(node) == Words ? 4 : 1);
    return QByteArrayView(static_cast<const char *>(l.elements), l.length ? size : 0);
}

// A record field: `Field`, or `Prop` (a field of the outer record).
inline bool isField(const QtNode &node) { return kind(node) == Field || kind(node) == Prop; }
// The start of a list: `List`, or `WholeList`.
inline bool isListStart(const QtNode &node) { return kind(node) == List || kind(node) == WholeList; }

inline double floatOf(const QtNode &node) { return std::bit_cast<double>(number(node)); }

// A node of `kind` with `text` and `value` where it has them (see the top of
// this file). It owns `text`. Not for `Bytes`, `Words` and `Token`: see
// `makeList` and `makeToken`.
QtNode make(Kind kind, RocStr text = {}, int64_t value = 0);
// A `Bytes` or `Words` node; it owns `list`.
QtNode makeList(Kind kind, RocList list);
// A `Token` node; it owns `block`.
QtNode makeToken(uint64_t id, RocList block);

// What finds the QObject for an `Object` node (Host::objectFor); null when it is gone.
using ObjectResolver = QObject *(*)(const QString &name, int64_t id);
// And the other way: the name and id of a QObject Roc made, for a value QML sends.
using ObjectNamer = bool (*)(const QObject *object, QString &name, int64_t &id);
void setObjectResolver(ObjectResolver resolver, ObjectNamer namer);
QObject *resolveObject(const QString &name, int64_t id);

// Set by `read` and `unpack` when the value had an `Object` node: such a value
// must be made again when it is read again, as the object may be gone.
bool sawObject();
void clearSawObject();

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
    // A `Bytes` node with a copy of `bytes`.
    void bytes(QByteArrayView bytes);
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
    // The node's text; for `Bytes` and `Words`, their bytes.
    QByteArray text;
    // EXPERIMENT (tokens-research): set for a `Token` node that had a block; `toRoc`
    // then makes a block for the same id.
    std::shared_ptr<const roc::tokens::Pin> pin = {};
};
std::vector<OwnedNode> copy(const Nodes &nodes);
RocList toRoc(const std::vector<OwnedNode> &nodes);

// Drop one reference to a node list (and its strings and lists when it's the last).
void release(const RocList &nodes);

// A value copied out of Roc's nodes into bytes the host owns, to be made a Qt
// value later, or never: a list model keeps its rows this way and converts a
// row when QML asks for it (RocListModel.h). Nothing in the bytes points into
// Roc's memory, so they outlive the call, the node list and the app's DLL.
//
// Equal values give equal bytes.
class Packer
{
public:
    // Appends to `out`, which has its final size when the packer is gone.
    explicit Packer(QByteArray &out);
    ~Packer();

    // Appends the value at `pos` and moves `pos` past it. With `asRow`, a
    // record is kept without its field names (the row type of the list has
    // them), and `packedField` reads one of its values without the others.
    void value(const Nodes &nodes, size_t &pos, bool asRow);
    // The bytes in `out` so far.
    qsizetype size() const { return m_at - m_begin; }

private:
    void room(size_t bytes);
    void byte(uint8_t value);
    void number(int64_t value);
    void length(size_t value);
    void text(const RocStr &str);
    void any(const Nodes &nodes, size_t &pos);

    QByteArray &m_out;
    char *m_begin = nullptr, *m_at = nullptr, *m_end = nullptr;
};

// What `read` would have made of the nodes. A record packed as a row comes
// back as the list of its values.
QVariant unpack(QByteArrayView packed);
bool isPackedRow(QByteArrayView packed);
// The value of field `index` of a record packed as a row; nothing if it has
// no such field.
QVariant packedField(QByteArrayView packed, int index);
QVariantList packedFields(QByteArrayView packed);

} // namespace qtvalue
