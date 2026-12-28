#include "QtValue.h"

#include <QDateTime>
#include <QJSValueIterator>
#include <QMetaType>
#include <QTimeZone>
#include <QVariantList>
#include <QVariantMap>

#include <cmath>
#include <cstring>
#include <limits>

#include "RowType.h"

namespace qtvalue {

namespace {

QString textOf(const QtNode &node) { return roc::strToQString(text(node)); }

QVariant intVariant(int64_t value)
{
    // QML numbers: plain int where it fits keeps arithmetic integral in JS.
    if (value >= std::numeric_limits<int>::min() && value <= std::numeric_limits<int>::max())
        return QVariant(static_cast<int>(value));
    return QVariant(static_cast<qlonglong>(value));
}

QVariant dateTimeVariant(int64_t ms) { return QVariant(QDateTime::fromMSecsSinceEpoch(ms, QTimeZone::UTC)); }

void readPayloads(const Nodes &nodes, size_t &pos, int64_t count, QVariantList &out)
{
    for (int64_t i = 0; i < count; ++i)
        out.append(read(nodes, pos));
}

// JS numbers are doubles; integral ones become Int nodes (Roc's parser also
// accepts integral Floats as integers and Ints as floats).
bool integral(double d, int64_t &out)
{
    if (!std::isfinite(d) || std::trunc(d) != d || d < -9.2e18 || d > 9.2e18)
        return false;
    out = static_cast<int64_t>(d);
    return true;
}

ObjectResolver g_resolver = nullptr;
ObjectNamer g_namer = nullptr;
thread_local bool g_sawObject = false;

QVariant objectVariant(const QString &name, int64_t id)
{
    g_sawObject = true;
    return QVariant::fromValue<QObject *>(resolveObject(name, id));
}

// A fresh Roc list of `count` plain elements of `size` bytes, from `data`.
RocList plainList(const char *data, size_t count, size_t size)
{
    RocList list = size == 1 ? roc::listAllocate<uint8_t>(count, false) : roc::listAllocate<uint32_t>(count, false);
    if (count)
        std::memcpy(list.elements, data, count * size);
    return list;
}

} // namespace

QtNode make(Kind kind, RocStr str, int64_t value)
{
    QtNode node{};
    node.tag = kind;
    switch (kind) {
    case Bool: node.payload.bool_field = value != 0; break;
    case Int: node.payload.int_field = value; break;
    case Float: node.payload.float_field = static_cast<uint64_t>(value); break;
    case Dec: node.payload.dec._0 = static_cast<uint64_t>(value); node.payload.dec._1 = str; break;
    case DateTime: node.payload.date_time = value; break;
    case Str: node.payload.str = str; break;
    case Field: node.payload.field = str; break;
    case Prop: node.payload.prop = str; break;
    case PropAt: node.payload.prop_at = static_cast<uint64_t>(value); break;
    case Tag: node.payload.tag._0 = str; node.payload.tag._1 = static_cast<uint64_t>(value); break;
    case Splice: node.payload.splice = static_cast<uint64_t>(value); break;
    case Move: node.payload.move = static_cast<uint64_t>(value); break;
    case Log: node.payload.log = static_cast<uint64_t>(value); break;
    case Object: node.payload.object._0 = str; node.payload.object._1 = value; break;
    case Member: node.payload.member._0 = static_cast<uint64_t>(value); node.payload.member._1 = str; break;
    default: break;
    }
    return node;
}

QtNode makeList(Kind kind, RocList list)
{
    QtNode node{};
    node.tag = kind;
    if (kind == Words)
        node.payload.words = list;
    else
        node.payload.bytes = list;
    return node;
}

QtNode makeToken(uint64_t id, RocList block)
{
    QtNode node{};
    node.tag = Token;
    node.payload.token._0 = id;
    node.payload.token._1 = block;
    return node;
}

void setObjectResolver(ObjectResolver resolver, ObjectNamer namer)
{
    g_resolver = resolver;
    g_namer = namer;
}

QObject *resolveObject(const QString &name, int64_t id) { return g_resolver ? g_resolver(name, id) : nullptr; }

bool sawObject() { return g_sawObject; }
void clearSawObject() { g_sawObject = false; }

QVariant read(const Nodes &nodes, size_t &pos)
{
    if (pos >= nodes.count)
        return {};
    const QtNode &node = nodes[pos++];
    switch (kind(node)) {
    case Bool:
        return QVariant(node.payload.bool_field);
    case Int:
    case Token:
    case Member:
        return intVariant(number(node));
    case Float:
    case Dec:
        return QVariant(floatOf(node));
    case Str:
        return QVariant(textOf(node));
    case Bytes:
    case Words:
        return QVariant(rawBytes(node).toByteArray());
    case DateTime:
        return dateTimeVariant(node.payload.date_time);
    case List:
    case WholeList: {
        QVariantList items;
        while (pos < nodes.count && kind(nodes[pos]) != End)
            items.append(read(nodes, pos));
        ++pos; // End
        return items;
    }
    case Record: {
        QVariantMap fields;
        while (pos < nodes.count && isField(nodes[pos])) {
            const QString name = textOf(nodes[pos++]);
            fields.insert(name, read(nodes, pos));
        }
        ++pos; // End
        return fields;
    }
    case Tag: {
        const QString name = textOf(node);
        const int64_t count = number(node);
        if (count == 0)
            return QVariant(name);
        QVariantList payloads;
        readPayloads(nodes, pos, count, payloads);
        QVariantMap tagged;
        tagged.insert(name, payloads.size() == 1 ? payloads.first() : QVariant(payloads));
        return tagged;
    }
    case Object:
        return objectVariant(textOf(node), number(node));
    default:
        return {};
    }
}

size_t skip(const Nodes &nodes, size_t pos)
{
    if (pos >= nodes.count)
        return pos;
    const QtNode &node = nodes[pos++];
    switch (kind(node)) {
    case List:
    case WholeList:
    case Record:
        while (pos < nodes.count && kind(nodes[pos]) != End)
            pos = isField(nodes[pos]) ? pos + 1 : skip(nodes, pos);
        return pos + 1;
    case Tag:
        for (int64_t i = 0; i < number(node); ++i)
            pos = skip(nodes, pos);
        return pos;
    default:
        return pos;
    }
}

QList<QPair<QString, QVariant>> readRecord(const Nodes &nodes, size_t &pos)
{
    QList<QPair<QString, QVariant>> fields;
    if (pos >= nodes.count || kind(nodes[pos]) != Record) {
        qWarning("roc-qt: props aren't a record");
        return fields;
    }
    ++pos;
    while (pos < nodes.count && isField(nodes[pos])) {
        const QString name = textOf(nodes[pos++]);
        fields.append({name, read(nodes, pos)});
    }
    ++pos; // End
    return fields;
}

bool readTag(const Nodes &nodes, size_t &pos, QByteArray &name, QVariantList &payloads)
{
    if (pos >= nodes.count)
        return false;
    const QtNode &node = nodes[pos];
    if (kind(node) != Tag) {
        qWarning("roc-qt: signal isn't a tag");
        pos = skip(nodes, pos);
        return false;
    }
    ++pos;
    name = roc::strToBytes(text(node));
    readPayloads(nodes, pos, number(node), payloads);
    return true;
}

void Builder::add(uint8_t kind, const QString &str, int64_t value)
{
    m_nodes.push_back(make(static_cast<Kind>(kind), str.isEmpty() ? RocStr{} : roc::strFromQString(str), value));
}

void Builder::bytes(QByteArrayView bytes)
{
    m_nodes.push_back(makeList(Bytes, plainList(bytes.data(), static_cast<size_t>(bytes.size()), 1)));
}

void Builder::value(const QJSValue &v)
{
    if (v.isUndefined() || v.isNull()) {
        add(Null);
    } else if (v.isBool()) {
        add(Bool, {}, v.toBool() ? 1 : 0);
    } else if (v.isNumber()) {
        const double d = v.toNumber();
        int64_t i = 0;
        if (integral(d, i))
            add(Int, {}, i);
        else
            add(Float, {}, std::bit_cast<int64_t>(d));
    } else if (v.isString()) {
        add(Str, v.toString());
    } else if (v.isArray()) {
        add(List);
        const int length = v.property(QStringLiteral("length")).toInt();
        for (int i = 0; i < length; ++i)
            value(v.property(static_cast<quint32>(i)));
        add(End);
    } else if (v.isVariant() || v.isQObject() || v.isDate() || v.isRegExp() || v.isCallable()) {
        value(v.toVariant());
    } else if (v.isObject()) {
        // An ArrayBuffer is an object to QJSValue; only its variant tells.
        // Other objects stay JS objects here, which costs nothing.
        const QVariant retained = v.toVariant(QJSValue::RetainJSObjects);
        if (retained.metaType() == QMetaType::fromType<QByteArray>()) {
            bytes(retained.toByteArray());
            return;
        }
        add(Record);
        QJSValueIterator it(v);
        while (it.hasNext()) {
            it.next();
            add(Field, it.name());
            value(it.value());
        }
        add(End);
    } else {
        add(Str, v.toString());
    }
}

void Builder::value(const QVariant &input)
{
    if (input.metaType() == QMetaType::fromType<QJSValue>()) {
        value(input.value<QJSValue>());
        return;
    }
    if (const auto row = RowType::toMap(input)) {
        value(QVariant(*row));
        return;
    }
    if (input.metaType().flags() & QMetaType::PointerToQObject) {
        QString name;
        int64_t id = -1;
        const QObject *object = input.value<QObject *>();
        if (!object) {
            add(Null);
            return;
        }
        if (g_namer && g_namer(object, name, id)) {
            add(Object, name, id);
            return;
        }
    }
    const QVariant &v = input;
    switch (v.metaType().id()) {
    case QMetaType::UnknownType:
    case QMetaType::Nullptr:
        add(Null);
        return;
    case QMetaType::Bool:
        add(Bool, {}, v.toBool() ? 1 : 0);
        return;
    case QMetaType::Int:
    case QMetaType::UInt:
    case QMetaType::Long:
    case QMetaType::ULong:
    case QMetaType::LongLong:
    case QMetaType::ULongLong:
    case QMetaType::Short:
    case QMetaType::UShort:
    case QMetaType::Char:
    case QMetaType::SChar:
    case QMetaType::UChar:
        add(Int, {}, v.toLongLong());
        return;
    case QMetaType::Double:
    case QMetaType::Float: {
        const double d = v.toDouble();
        int64_t i = 0;
        if (integral(d, i))
            add(Int, {}, i);
        else
            add(Float, {}, std::bit_cast<int64_t>(d));
        return;
    }
    case QMetaType::QString:
        add(Str, v.toString());
        return;
    case QMetaType::QByteArray:
        bytes(v.toByteArray());
        return;
    case QMetaType::QDateTime:
        add(DateTime, {}, v.toDateTime().toMSecsSinceEpoch());
        return;
    case QMetaType::QDate:
        add(DateTime, {}, v.toDate().startOfDay(QTimeZone::UTC).toMSecsSinceEpoch());
        return;
    case QMetaType::QVariantMap: {
        add(Record);
        const QVariantMap map = v.toMap();
        for (auto it = map.constBegin(); it != map.constEnd(); ++it) {
            add(Field, it.key());
            value(it.value());
        }
        add(End);
        return;
    }
    default:
        break;
    }
    if (v.canConvert<QVariantList>() && v.metaType() != QMetaType::fromType<QByteArray>()) {
        add(List);
        for (const QVariant &item : v.toList())
            value(item);
        add(End);
        return;
    }
    add(Str, v.toString());
}

RocList Builder::finish()
{
    RocList list = roc::listAllocate<QtNode>(m_nodes.size(), true);
    if (!m_nodes.empty())
        std::memcpy(list.elements, m_nodes.data(), m_nodes.size() * sizeof(QtNode));
    m_nodes.clear(); // the strings now belong to the list
    return list;
}

std::vector<OwnedNode> copy(const Nodes &nodes)
{
    std::vector<OwnedNode> out;
    out.reserve(nodes.count);
    for (size_t i = 0; i < nodes.count; ++i) {
        const QtNode &node = nodes[i];
        const Kind k = kind(node);
        if (k == Bytes || k == Words)
            out.push_back({k, 0, rawBytes(node).toByteArray()});
        else if (k == Token) {
            // EXPERIMENT (tokens-research): a block of the host's becomes a pin. A list
            // the app made itself is no token's block: its bytes are kept as they are.
            auto pin = roc::tokens::pinOf(list(node));
            out.push_back({k, number(node), pin ? QByteArray() : rawBytes(node).toByteArray(), std::move(pin)});
        } else
            out.push_back({k, number(node), roc::strToBytes(text(node))});
    }
    return out;
}

RocList toRoc(const std::vector<OwnedNode> &nodes)
{
    RocList list = roc::listAllocate<QtNode>(nodes.size(), true);
    auto *out = static_cast<QtNode *>(list.elements);
    for (size_t i = 0; i < nodes.size(); ++i) {
        const OwnedNode &owned = nodes[i];
        const Kind k = static_cast<Kind>(owned.kind);
        if (k == Bytes || k == Words) {
            const size_t size = k == Words ? 4 : 1;
            out[i] = makeList(k, plainList(owned.text.constData(), static_cast<size_t>(owned.text.size()) / size, size));
            continue;
        }
        // EXPERIMENT (tokens-research): what was a token's block becomes a block again.
        if (k == Token) {
            out[i] = makeToken(static_cast<uint64_t>(owned.value),
                               owned.pin ? roc::tokens::mint(owned.pin->kind, owned.pin->id)
                                         : plainList(owned.text.constData(), static_cast<size_t>(owned.text.size()), 1));
            continue;
        }
        RocStr str{};
        if (!owned.text.isEmpty())
            str = roc::strFromBytes(owned.text);
        out[i] = make(k, str, owned.value);
    }
    return list;
}

void release(const RocList &nodes)
{
    roc::listDecref<QtNode>(nodes, [](const QtNode &node) {
        switch (kind(node)) {
        case Bytes:
            roc::listDecrefPlain<uint8_t>(node.payload.bytes);
            return;
        case Words:
            roc::listDecrefPlain<uint32_t>(node.payload.words);
            return;
        case Token: // without this a block would never go, and nothing would say so
            roc::listDecrefPlain<uint8_t>(node.payload.token._1);
            return;
        default: {
            // Most nodes have no text or a short one, which is in the node itself.
            const RocStr &str = text(node);
            if (!roc::strIsSmall(str))
                roc::strDecref(str);
        }
        }
    });
}

// ---- packed values ----------------------------------------------------------
//
//   kind byte, then: Bool 1 byte | Int, Float, DateTime 8 bytes | Str length, UTF-8
//   Bytes  length, the bytes     (also Words: their bytes)
//   List   item... End
//   Record (Field, length, name, value)... End
//   Tag    payload count, length, name, payload...
//   Row    value... End          a record without its field names
//   Object id 8 bytes, length, name
//
// A Dec is kept as a Float, a Token and a Member as an Int: what QML gets of
// them. Lengths and counts are 4 bytes. Anything else is Null.

namespace {

constexpr uint8_t Row = 0x40;

template <typename T>
T take(const char *&p)
{
    T value;
    std::memcpy(&value, p, sizeof(T));
    p += sizeof(T);
    return value;
}

QString takeText(const char *&p)
{
    const quint32 len = take<quint32>(p);
    const QString str = QString::fromUtf8(p, len);
    p += len;
    return str;
}

// The same values as `read` makes of the nodes.
QVariant unpackValue(const char *&p)
{
    switch (*p++) {
    case Bool:
        return QVariant(*p++ != 0);
    case Int:
        return intVariant(take<int64_t>(p));
    case Float:
        return QVariant(std::bit_cast<double>(take<int64_t>(p)));
    case DateTime:
        return dateTimeVariant(take<int64_t>(p));
    case Str:
        return QVariant(takeText(p));
    case Bytes: {
        const quint32 len = take<quint32>(p);
        const QByteArray bytes(p, len);
        p += len;
        return QVariant(bytes);
    }
    case List:
    case Row: {
        QVariantList items;
        while (*p != End)
            items.append(unpackValue(p));
        ++p;
        return items;
    }
    case Record: {
        QVariantMap fields;
        while (*p == Field) {
            ++p;
            const QString name = takeText(p);
            fields.insert(name, unpackValue(p));
        }
        ++p;
        return fields;
    }
    case Tag: {
        const quint32 count = take<quint32>(p);
        const QString name = takeText(p);
        if (count == 0)
            return QVariant(name);
        QVariantList payloads;
        for (quint32 i = 0; i < count; ++i)
            payloads.append(unpackValue(p));
        QVariantMap tagged;
        tagged.insert(name, payloads.size() == 1 ? payloads.first() : QVariant(payloads));
        return tagged;
    }
    case Object: {
        const int64_t id = take<int64_t>(p);
        return objectVariant(takeText(p), id);
    }
    default:
        return {};
    }
}

void skipText(const char *&p)
{
    const quint32 len = take<quint32>(p);
    p += len;
}

void skipPacked(const char *&p)
{
    switch (*p++) {
    case Bool:
        ++p;
        return;
    case Int:
    case Float:
    case DateTime:
        p += sizeof(int64_t);
        return;
    case Str:
    case Bytes:
        skipText(p);
        return;
    case List:
    case Row:
        while (*p != End)
            skipPacked(p);
        ++p;
        return;
    case Record:
        while (*p == Field) {
            ++p;
            skipText(p);
            skipPacked(p);
        }
        ++p;
        return;
    case Tag: {
        const quint32 count = take<quint32>(p);
        skipText(p);
        for (quint32 i = 0; i < count; ++i)
            skipPacked(p);
        return;
    }
    case Object:
        p += sizeof(int64_t);
        skipText(p);
        return;
    default:
        return;
    }
}

} // namespace

Packer::Packer(QByteArray &out) : m_out(out)
{
    const qsizetype used = m_out.size();
    // All of the block is the packer's to write to until it is done.
    m_out.resize(qMax(m_out.capacity(), used + 256));
    m_begin = m_out.data();
    m_at = m_begin + used;
    m_end = m_begin + m_out.size();
}

Packer::~Packer() { m_out.resize(size()); }

void Packer::room(size_t bytes)
{
    if (static_cast<size_t>(m_end - m_at) >= bytes)
        return;
    const qsizetype used = size();
    m_out.resize(qMax(2 * m_out.size(), used + static_cast<qsizetype>(bytes)));
    m_begin = m_out.data();
    m_at = m_begin + used;
    m_end = m_begin + m_out.size();
}

// The callers have made room.
inline void Packer::byte(uint8_t value) { *m_at++ = static_cast<char>(value); }

inline void Packer::number(int64_t value)
{
    std::memcpy(m_at, &value, sizeof(value));
    m_at += sizeof(value);
}

inline void Packer::length(size_t value)
{
    const quint32 length = static_cast<quint32>(value);
    std::memcpy(m_at, &length, sizeof(length));
    m_at += sizeof(length);
}

inline void Packer::text(const RocStr &str)
{
    const size_t len = roc::strLen(str);
    room(len + sizeof(RocStr) + 16); // and the bytes of the node after it
    length(len);
    if (roc::strIsSmall(str))
        // Most texts of a row: all of the string's own bytes, which takes
        // less than finding out how many of them count.
        std::memcpy(m_at, &str, sizeof(RocStr));
    else
        std::memcpy(m_at, str.bytes, len);
    m_at += len;
}

void Packer::any(const Nodes &nodes, size_t &pos)
{
    room(32); // more than a node without text takes, and an End
    if (pos >= nodes.count) {
        byte(Null);
        return;
    }
    const QtNode &node = nodes[pos++];
    switch (kind(node)) {
    case Bool:
        byte(Bool);
        byte(node.payload.bool_field ? 1 : 0);
        return;
    case Int:
    case Token:
    case Member:
        byte(Int);
        number(qtvalue::number(node));
        return;
    case Float:
    case Dec:
        byte(Float);
        number(qtvalue::number(node));
        return;
    case DateTime:
        byte(DateTime);
        number(node.payload.date_time);
        return;
    case Str:
        byte(Str);
        text(node.payload.str);
        return;
    case Bytes:
    case Words: {
        const QByteArrayView raw = rawBytes(node);
        room(static_cast<size_t>(raw.size()) + 16);
        byte(Bytes);
        length(static_cast<size_t>(raw.size()));
        if (!raw.isEmpty())
            std::memcpy(m_at, raw.data(), static_cast<size_t>(raw.size()));
        m_at += raw.size();
        return;
    }
    case List:
    case WholeList:
        byte(List);
        while (pos < nodes.count && kind(nodes[pos]) != End)
            any(nodes, pos);
        ++pos; // End
        room(1);
        byte(End);
        return;
    case Record:
        byte(Record);
        while (pos < nodes.count && isField(nodes[pos])) {
            room(1);
            byte(Field);
            text(qtvalue::text(nodes[pos++]));
            any(nodes, pos);
        }
        ++pos; // End
        room(1);
        byte(End);
        return;
    case Tag: {
        const int64_t count = qtvalue::number(node);
        byte(Tag);
        length(static_cast<size_t>(count));
        text(node.payload.tag._0);
        for (int64_t i = 0; i < count; ++i)
            any(nodes, pos);
        return;
    }
    case Object:
        byte(Object);
        number(node.payload.object._1);
        text(node.payload.object._0);
        return;
    default:
        byte(Null);
        return;
    }
}

void Packer::value(const Nodes &nodes, size_t &pos, bool asRow)
{
    if (!asRow || pos >= nodes.count || kind(nodes[pos]) != Record) {
        any(nodes, pos);
        return;
    }
    room(1);
    byte(Row);
    ++pos;
    while (pos < nodes.count && isField(nodes[pos]))
        any(nodes, ++pos);
    ++pos; // End
    room(1);
    byte(End);
}

QVariant unpack(QByteArrayView packed)
{
    if (packed.isEmpty())
        return {};
    const char *p = packed.data();
    return unpackValue(p);
}

bool isPackedRow(QByteArrayView packed) { return !packed.isEmpty() && packed.at(0) == Row; }

QVariant packedField(QByteArrayView packed, int index)
{
    if (!isPackedRow(packed) || index < 0)
        return {};
    const char *p = packed.data() + 1;
    for (int i = 0; i < index && *p != End; ++i)
        skipPacked(p);
    return *p == End ? QVariant() : unpackValue(p);
}

QVariantList packedFields(QByteArrayView packed)
{
    return isPackedRow(packed) ? unpack(packed).toList() : QVariantList();
}

} // namespace qtvalue
