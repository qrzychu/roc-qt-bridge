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

} // namespace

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

quint64 hash(const Nodes &nodes, size_t begin, size_t end)
{
    // FNV-1a over kind, int and text bytes.
    quint64 h = 1469598103934665603ull;
    auto mix = [&h](const void *bytes, size_t len) {
        const auto *p = static_cast<const uint8_t *>(bytes);
        for (size_t i = 0; i < len; ++i) {
            h ^= p[i];
            h *= 1099511628211ull;
        }
    };
    for (size_t i = begin; i < end && i < nodes.count; ++i) {
        const QtNode &node = nodes[i];
        mix(&node.kind, 1);
        mix(&node.int_field, sizeof(node.int_field));
        const size_t len = roc::strLen(node.text);
        mix(&len, sizeof(len));
        mix(roc::strData(node.text), len);
    }
    return h;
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
        out.push_back({nodes[i].kind, nodes[i].int_field, roc::strToBytes(nodes[i].text)});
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
        node.text = nodes[i].text.isEmpty() ? RocStr{} : roc::strFromBytes(nodes[i].text);
        out[i] = node;
    }
    return list;
}

void release(const RocList &nodes)
{
    roc::listDecref<QtNode>(nodes, [](const QtNode &node) { roc::strDecref(node.text); });
}

} // namespace qtvalue
