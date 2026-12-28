#include "TypeInfo.h"

#include <QJsonArray>
#include <QSet>

#include <algorithm>
#include <optional>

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

// An object (`Slots.Address`), or two tags, one empty and one holding an object
// (`[None, Some(object)]`, any names): the object's kind.
std::optional<QByteArray> objectKindOf(const QJsonObject &type)
{
    if (type["k"].toString() == "object")
        return type["kind"].toString().toUtf8();
    const QJsonArray tags = type["tags"].toArray();
    if (type["k"].toString() != "tags" || tags.size() != 2)
        return std::nullopt;
    std::optional<QByteArray> kind;
    bool none = false;
    for (const QJsonValue &tag : tags) {
        const QJsonArray payloads = tag["payloads"].toArray();
        if (payloads.isEmpty())
            none = true;
        else if (payloads.size() == 1 && payloads[0]["k"].toString() == "object")
            kind = payloads[0]["kind"].toString().toUtf8();
    }
    return none ? kind : std::nullopt;
}

// The tag names of a slot union, sorted and joined with commas.
QString slotSignature(const QJsonArray &tags)
{
    QStringList names;
    for (const QJsonValue &tag : tags)
        names.append(tag["name"].toString());
    names.sort();
    return names.join(',');
}

// `{"k":"object","slots":"A,B"}` becomes `{"k":"object","kind":...}`, anywhere in `value`.
QJsonValue withKinds(const QJsonValue &value, const QHash<QString, QString> &kinds)
{
    if (value.isArray()) {
        QJsonArray out;
        for (const QJsonValue &each : value.toArray())
            out.append(withKinds(each, kinds));
        return out;
    }
    if (!value.isObject())
        return value;
    QJsonObject out;
    const QJsonObject in = value.toObject();
    for (auto it = in.begin(); it != in.end(); ++it)
        out.insert(it.key(), withKinds(it.value(), kinds));
    if (out["k"].toString() == "object" && out.contains("slots"))
        out.insert("kind", kinds.value(out.take("slots").toString()));
    return out;
}

} // namespace

void resolveObjectKinds(QList<QJsonObject> &objects)
{
    QHash<QString, QString> kinds;
    for (const QJsonObject &object : std::as_const(objects)) {
        const QString signature = slotSignature(object["slots"].toArray());
        if (!signature.isEmpty())
            kinds.insert(signature, kinds.contains(signature) ? QString() : object["object"].toString());
    }
    for (QJsonObject &object : objects)
        object = withKinds(object, kinds).toObject();
}

QByteArray lowerFirst(QByteArray name)
{
    if (!name.isEmpty() && name[0] >= 'A' && name[0] <= 'Z')
        name[0] = static_cast<char>(name[0] - 'A' + 'a');
    return name;
}

// An empty value of a type: 0, "", [], a record of those, the first tag.
void appendEmpty(std::vector<qtvalue::OwnedNode> &out, const QJsonObject &type)
{
    const QString kind = type["k"].toString();
    if (kind == "int")
        out.push_back({qtvalue::Int, 0, {}});
    else if (kind == "float")
        out.push_back({qtvalue::Float, 0, {}});
    else if (kind == "bool")
        out.push_back({qtvalue::Bool, 0, {}});
    else if (kind == "str")
        out.push_back({qtvalue::Str, 0, {}});
    else if (kind == "list") {
        out.push_back({qtvalue::List, 0, {}});
        out.push_back({qtvalue::End, 0, {}});
    } else if (kind == "record") {
        QList<QJsonObject> fields;
        for (const QJsonValue &field : type["fields"].toArray())
            fields.append(field.toObject());
        // The order Roc encodes records in.
        std::sort(fields.begin(), fields.end(),
                  [](const QJsonObject &a, const QJsonObject &b) { return a["name"].toString() < b["name"].toString(); });
        out.push_back({qtvalue::Record, 0, {}});
        for (const QJsonObject &field : fields) {
            out.push_back({qtvalue::Field, 0, field["name"].toString().toUtf8()});
            appendEmpty(out, field["type"].toObject());
        }
        out.push_back({qtvalue::End, 0, {}});
    } else if (kind == "object") {
        out.push_back({qtvalue::Object, -1, {}});
    } else if (kind == "tags" && !type["tags"].toArray().isEmpty()) {
        const QJsonObject first = type["tags"].toArray().first().toObject();
        const QJsonArray payloads = first["payloads"].toArray();
        out.push_back({qtvalue::Tag, payloads.size(), first["name"].toString().toUtf8()});
        for (const QJsonValue &payload : payloads)
            appendEmpty(out, payload.toObject());
    } else {
        out.push_back({qtvalue::Null, 0, {}});
    }
}

// The props as one record: each part (`with_computed` adds one) sorted by
// name, the parts one after the other, as `Part.merge` puts them together.
std::vector<qtvalue::OwnedNode> shapeOf(const QJsonArray &props)
{
    QList<QJsonObject> all;
    for (const QJsonValue &prop : props)
        all.append(prop.toObject());
    std::stable_sort(all.begin(), all.end(), [](const QJsonObject &a, const QJsonObject &b) {
        const int pa = a["part"].toInt(), pb = b["part"].toInt();
        return pa != pb ? pa < pb : a["name"].toString() < b["name"].toString();
    });
    std::vector<qtvalue::OwnedNode> out{{qtvalue::Record, 0, {}}};
    for (const QJsonObject &prop : all) {
        out.push_back({qtvalue::Field, 0, prop["name"].toString().toUtf8()});
        appendEmpty(out, prop["type"].toObject());
    }
    out.push_back({qtvalue::End, 0, {}});
    return out;
}

ObjectTypes ObjectTypes::fromJson(const QJsonObject &json)
{
    ObjectTypes types;
    // What QtTypes found and the app allowed (`allows_handles_in_lists`).
    for (const QJsonValue &warning : json["warnings"].toArray())
        qWarning("roc-qt: %s (allowed with allows_handles_in_lists)", qPrintable(warning.toString()));
    for (const QJsonValue &value : json["slots"].toArray()) {
        const QByteArray tag = value["name"].toString().toUtf8();
        SlotSpec slot{tag, lowerFirst(tag), {}};
        for (const QJsonValue &payload : value["payloads"].toArray())
            slot.payloads.append(fieldType(payload.toObject()));
        types.slotSpecs.append(slot);
    }
    for (const QJsonValue &value : json["signals"].toArray()) {
        const QByteArray tag = value["name"].toString().toUtf8();
        // How an object without signals spells its signal type, and the signal
        // every object has for its subscribers (QML has the NOTIFY signals).
        if (tag != "NoSignals" && tag != "Changed")
            types.signalSpecs.append({tag, lowerFirst(tag), static_cast<int>(value["payloads"].toArray().size())});
    }
    for (const QJsonValue &value : json["props"].toArray()) {
        const QJsonObject type = value["type"].toObject();
        const QString prop = value["name"].toString();
        types.propParts.append({prop, value["part"].toInt()});
        const QString setter = setterOf(prop);
        // A field of `with_setters_for`: a write is sent as `=prop` (a name no
        // slot has), which Roc puts into the field. Not a list: QML can only
        // read a list model.
        const bool stored = value["writable"].toBool();
        if (stored && type["k"].toString() != "list")
            types.writeSpecs.append({prop, "=" + prop});
        for (const QJsonValue &slot : stored ? QJsonArray{} : json["slots"].toArray()) {
            if (slot["name"].toString() != setter || type["k"].toString() == "list")
                continue;
            if (slot["payloads"].toArray() == QJsonArray{type})
                types.writeSpecs.append({prop, setter});
            else
                qWarning("roc-qt: %s isn't writable: the slot %s takes something else than the prop's type",
                         qPrintable(prop), qPrintable(setter));
        }
        if (const auto kind = objectKindOf(type))
            types.objectProps.insert(prop, *kind);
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
    if (!json["props"].toArray().isEmpty())
        types.shape = shapeOf(json["props"].toArray());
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

QStringList propProblems(const QString &object, const ObjectTypes &types, const QStringList &parts)
{
    const auto label = [&](int part) {
        return part >= 0 && part < parts.size() ? parts[part] : QString("part %1").arg(part + 1);
    };
    QStringList problems;
    QSet<QString> reported;
    for (qsizetype i = 0; i < types.propParts.size(); ++i) {
        const auto &[name, part] = types.propParts[i];
        if (reported.contains(name))
            continue;
        QStringList from{label(part)};
        for (qsizetype j = i + 1; j < types.propParts.size(); ++j)
            if (types.propParts[j].first == name)
                from.append(label(types.propParts[j].second));
        if (from.size() < 2)
            continue;
        reported.insert(name);
        problems.append(QString("%1: prop \"%2\" is defined %3 (%4)")
                            .arg(object, name, from.size() == 2 ? QString("twice") : QString("%1 times").arg(from.size()),
                                 from.join(", ")));
    }
    return problems;
}
