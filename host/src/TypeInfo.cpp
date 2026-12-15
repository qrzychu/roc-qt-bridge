#include "TypeInfo.h"

#include <QJsonArray>
#include <QSet>

#include <algorithm>

namespace {

RowField::Type fieldType(const QJsonObject &type)
{
    const QString kind = type["k"].toString();
    if (kind == "int")
        return RowField::Int;
    if (kind == "float")
        return RowField::Float;
    if (kind == "bool")
        return RowField::Bool;
    if (kind == "str")
        return RowField::String;
    return RowField::Variant;
}

// Types every QML file can already see (QML's own and QtQuick's value types).
bool isQmlType(const QByteArray &name)
{
    static const QSet<QByteArray> names{
        "bool", "color", "date", "double", "enumeration", "font", "int", "list", "matrix4x4", "point", "quaternion",
        "real", "rect", "regExp", "size", "string", "url", "var", "variant", "vector2d", "vector3d", "vector4d", "void"};
    return names.contains(name);
}

// "max_count" -> "SetMaxCount"
QString setterOf(const QString &prop)
{
    QString name = "Set";
    for (QString part : prop.split('_', Qt::SkipEmptyParts)) {
        part[0] = part[0].toUpper();
        name += part;
    }
    return name;
}

} // namespace

QByteArray lowerFirst(QByteArray name)
{
    if (!name.isEmpty() && name[0] >= 'A' && name[0] <= 'Z')
        name[0] = static_cast<char>(name[0] - 'A' + 'a');
    return name;
}

ObjectTypes ObjectTypes::fromJson(const QJsonObject &json)
{
    ObjectTypes types;
    for (const QJsonValue &value : json["slots"].toArray()) {
        const QByteArray tag = value["name"].toString().toUtf8();
        SlotSpec slot{tag, lowerFirst(tag), {}};
        for (const QJsonValue &payload : value["payloads"].toArray())
            slot.payloads.append(fieldType(payload.toObject()));
        types.slotSpecs.append(slot);
    }
    for (const QJsonValue &value : json["signals"].toArray()) {
        const QByteArray tag = value["name"].toString().toUtf8();
        // How an object without signals spells its signal type.
        if (tag != "NoSignals")
            types.signalSpecs.append({tag, lowerFirst(tag), static_cast<int>(value["payloads"].toArray().size())});
    }
    for (const QJsonValue &value : json["props"].toArray()) {
        const QJsonObject type = value["type"].toObject();
        const QString prop = value["name"].toString();
        const QString setter = setterOf(prop);
        for (const QJsonValue &slot : json["slots"].toArray()) {
            if (slot["name"].toString() != setter || type["k"].toString() == "list")
                continue;
            if (slot["payloads"].toArray() == QJsonArray{type})
                types.writeSpecs.append({prop, setter});
            else
                qWarning("roc-qt: %s isn't writable: the slot %s takes something else than the prop's type",
                         qPrintable(prop), qPrintable(setter));
        }
        const QJsonObject row = type["of"].toObject();
        if (type["k"].toString() != "list" || row["k"].toString() != "record")
            continue;
        RowSpec spec{lowerFirst(row["name"].toString().toUtf8()), {}};
        for (const QJsonValue &field : row["fields"].toArray())
            spec.fields.append({field["name"].toString().toUtf8(), fieldType(field["type"].toObject())});
        // The order Roc encodes records in.
        std::sort(spec.fields.begin(), spec.fields.end(),
                  [](const RowField &a, const RowField &b) { return a.name < b.name; });
        types.rows.insert(value["name"].toString(), spec);
    }
    return types;
}

void resolveRowNames(QHash<QString, ObjectTypes> &byObject)
{
    QHash<QByteArray, RowFields> seen;
    QSet<QByteArray> ambiguous;
    for (const ObjectTypes &types : std::as_const(byObject)) {
        for (const RowSpec &row : types.rows) {
            if (seen.contains(row.typeName) && seen[row.typeName] != row.fields)
                ambiguous.insert(row.typeName);
            seen.insert(row.typeName, row.fields);
        }
    }
    for (auto object = byObject.begin(); object != byObject.end(); ++object)
        for (auto row = object->rows.begin(); row != object->rows.end(); ++row)
            if (row->typeName.isEmpty() || isQmlType(row->typeName) || ambiguous.contains(row->typeName))
                row->typeName = RowType::nameFor(object.key(), row.key());
}
