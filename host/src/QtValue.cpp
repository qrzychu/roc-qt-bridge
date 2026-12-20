#include "QtValue.h"

#include <QJSValueIterator>
#include <QMetaType>
#include <QVariantList>
#include <QVariantMap>

#include <cmath>
#include <cstring>
#include <limits>

#include "RowType.h"

namespace qtvalue {

namespace {

QString text(const QtNode &node) { return roc::strToQString(node.text); }

QVariant intVariant(int64_t value)
{
    // QML numbers: plain int where it fits keeps arithmetic integral in JS.
    if (value >= std::numeric_limits<int>::min() && value <= std::numeric_limits<int>::max())
        return QVariant(static_cast<int>(value));
    return QVariant(static_cast<qlonglong>(value));
}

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

} // namespace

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
    switch (node.kind) {
    case Bool:
        return QVariant(node.int_field != 0);
    case Int:
        return intVariant(node.int_field);
    case Float:
        return QVariant(floatOf(node));
    case Str:
        return QVariant(text(node));
    case List: {
        QVariantList items;
        while (pos < nodes.count && nodes[pos].kind != End)
            items.append(read(nodes, pos));
        ++pos; // End
        return items;
    }
    case Record: {
        QVariantMap fields;
        while (pos < nodes.count && nodes[pos].kind == Field) {
            const QString name = text(nodes[pos++]);
            fields.insert(name, read(nodes, pos));
        }
        ++pos; // End
        return fields;
    }
    case Tag: {
        const QString name = text(node);
        if (node.int_field == 0)
            return QVariant(name);
        QVariantList payloads;
        readPayloads(nodes, pos, node.int_field, payloads);
        QVariantMap tagged;
        tagged.insert(name, payloads.size() == 1 ? payloads.first() : QVariant(payloads));
        return tagged;
    }
    case Object:
        return objectVariant(text(node), node.int_field);
    default:
        return {};
    }
}

size_t skip(const Nodes &nodes, size_t pos)
{
    if (pos >= nodes.count)
        return pos;
    const QtNode &node = nodes[pos++];
    switch (node.kind) {
    case List:
    case Record:
        while (pos < nodes.count && nodes[pos].kind != End)
            pos = nodes[pos].kind == Field ? pos + 1 : skip(nodes, pos);
        return pos + 1;
    case Tag:
        for (int64_t i = 0; i < node.int_field; ++i)
            pos = skip(nodes, pos);
        return pos;
    default:
        return pos;
    }
}

QList<QPair<QString, QVariant>> readRecord(const Nodes &nodes, size_t &pos)
{
    QList<QPair<QString, QVariant>> fields;
    if (pos >= nodes.count || nodes[pos].kind != Record) {
        qWarning("roc-qt: props aren't a record");
        return fields;
    }
    ++pos;
    while (pos < nodes.count && nodes[pos].kind == Field) {
        const QString name = text(nodes[pos++]);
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
    if (node.kind != Tag) {
        qWarning("roc-qt: signal isn't a tag");
        pos = skip(nodes, pos);
        return false;
    }
    ++pos;
    name = roc::strToBytes(node.text);
    readPayloads(nodes, pos, node.int_field, payloads);
    return true;
}

void Builder::add(uint8_t kind, const QString &str, int64_t value)
{
    QtNode node{};
    node.kind = kind;
    node.int_field = value;
    node.text = str.isEmpty() ? RocStr{} : roc::strFromQString(str);
    m_nodes.push_back(node);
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
    for (size_t i = 0; i < nodes.count; ++i)
        out.push_back({nodes[i].kind, nodes[i].int_field, roc::strToBytes(nodes[i].text), roc::tokens::pinOf(nodes[i].text)});
    return out;
}

RocList toRoc(const std::vector<OwnedNode> &nodes)
{
    RocList list = roc::listAllocate<QtNode>(nodes.size(), true);
    auto *out = static_cast<QtNode *>(list.elements);
    for (size_t i = 0; i < nodes.size(); ++i) {
        QtNode node{};
        node.kind = nodes[i].kind;
        node.int_field = nodes[i].value;
        // EXPERIMENT (tokens-research): what was a token's block becomes a block again.
        if (nodes[i].pin)
            node.text = roc::tokens::mint(nodes[i].pin->kind, nodes[i].pin->id);
        else
            node.text = nodes[i].text.isEmpty() ? RocStr{} : roc::strFromBytes(nodes[i].text);
        out[i] = node;
    }
    return list;
}

void release(const RocList &nodes)
{
    roc::listDecref<QtNode>(nodes, [](const QtNode &node) {
        // Most nodes have no text or a short one, which is in the node itself.
        if (!roc::strIsSmall(node.text))
            roc::strDecref(node.text);
    });
}

// ---- packed values ----------------------------------------------------------
//
//   kind byte, then: Bool 1 byte | Int, Float 8 bytes | Str length, UTF-8
//   List   item... End
//   Record (Field, length, name, value)... End
//   Tag    payload count, length, name, payload...
//   Row    value... End          a record without its field names
//   Object id 8 bytes, length, name
//
// Lengths and counts are 4 bytes. Anything else is Null.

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
    case Str:
        return QVariant(takeText(p));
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
        p += sizeof(int64_t);
        return;
    case Str:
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
    switch (node.kind) {
    case Bool:
        byte(Bool);
        byte(node.int_field != 0 ? 1 : 0);
        return;
    case Int:
    case Float:
        byte(node.kind);
        number(node.int_field);
        return;
    case Str:
        byte(Str);
        text(node.text);
        return;
    case List:
        byte(List);
        while (pos < nodes.count && nodes[pos].kind != End)
            any(nodes, pos);
        ++pos; // End
        room(1);
        byte(End);
        return;
    case Record:
        byte(Record);
        while (pos < nodes.count && nodes[pos].kind == Field) {
            room(1);
            byte(Field);
            text(nodes[pos++].text);
            any(nodes, pos);
        }
        ++pos; // End
        room(1);
        byte(End);
        return;
    case Tag:
        byte(Tag);
        length(static_cast<size_t>(node.int_field));
        text(node.text);
        for (int64_t i = 0; i < node.int_field; ++i)
            any(nodes, pos);
        return;
    case Object:
        byte(Object);
        number(node.int_field);
        text(node.text);
        return;
    default:
        byte(Null);
        return;
    }
}

void Packer::value(const Nodes &nodes, size_t &pos, bool asRow)
{
    if (!asRow || pos >= nodes.count || nodes[pos].kind != Record) {
        any(nodes, pos);
        return;
    }
    room(1);
    byte(Row);
    ++pos;
    while (pos < nodes.count && nodes[pos].kind == Field)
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
