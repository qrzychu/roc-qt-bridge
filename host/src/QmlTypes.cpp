#include "QmlTypes.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMetaMethod>
#include <QMetaProperty>
#include <QSet>

#include "Drawing.h"
#include "RocGroup.h"
#include "RocListModel.h"
#include "RocObject.h"
#include "RowType.h"

namespace {

QByteArray quoted(const QByteArray &text) { return '"' + text + '"'; }

// `type: "..."`, plus `isPointer` for pointers.
QByteArray typeOf(QByteArray type)
{
    const bool pointer = type.endsWith('*');
    if (pointer)
        type.chop(1);
    return "type: " + quoted(type) + (pointer ? "; isPointer: true" : "");
}

QByteArray typeName(RowField::Type type)
{
    switch (type) {
    case RowField::Bool:
        return "bool";
    case RowField::Int:
        return "qlonglong";
    case RowField::Float:
        return "double";
    case RowField::String:
        return "QString";
    case RowField::Variant:
        break;
    }
    return "QVariant";
}

// The row type of a list prop, if it is known.
const RowType *rowTypeOf(const RocListModel &model)
{
    return model.rowType() ? model.rowType() : RowType::latest(model.rowTypeName());
}

// The type of a list prop: its own one if `get` can return a typed row.
QByteArray modelType(const RocObject &object, const QString &prop)
{
    const RocListModel *model = object.model(prop);
    return model && rowTypeOf(*model) ? "RocListModel_" + model->rowTypeName() : QByteArray("RocListModel");
}

const SlotSpec *slotOf(const RocObject &object, const QByteArray &method)
{
    for (const SlotSpec &slot : object.slotMethods())
        if (slot.qmlName == method)
            return &slot;
    return nullptr;
}

// The members `meta` adds to its base class (`object` is its object, if any).
QByteArray members(const QMetaObject &meta, const RocObject *object = nullptr)
{
    QByteArray out;
    for (int i = meta.propertyOffset(); i < meta.propertyCount(); ++i) {
        const QMetaProperty property = meta.property(i);
        // List props are declared as QObject* but always hold a RocListModel.
        // Object props are declared as QObject* and hold a Roc object of one kind,
        // whose class is `Roc` and its name.
        const QByteArray kind = object ? object->objectKind(property.name()) : QByteArray();
        const QByteArray type = object && object->model(property.name()) ? modelType(*object, property.name()) + '*'
            : !kind.isEmpty()                                            ? "Roc" + kind + '*'
                                                                         : QByteArray(property.typeName());
        out += "        Property { name: " + quoted(property.name()) + "; " + typeOf(type);
        if (!property.isWritable())
            out += "; isReadonly: true";
        if (property.hasNotifySignal())
            out += "; notify: " + quoted(property.notifySignal().name());
        // QML must set it: qmllint and qmlls say so where it doesn't.
        if (object && object->keyed() && QByteArray(property.name()) == "key")
            out += "; isRequired: true";
        out += "; index: " + QByteArray::number(i - meta.propertyOffset()) + " }\n";
    }
    for (int i = meta.methodOffset(); i < meta.methodCount(); ++i) {
        const QMetaMethod method = meta.method(i);
        out += method.methodType() == QMetaMethod::Signal ? "        Signal { name: " : "        Method { name: ";
        out += quoted(method.name());
        if (method.returnMetaType().id() != QMetaType::Void)
            out += "; " + typeOf(method.typeName());
        const QList<QByteArray> names = method.parameterNames();
        const SlotSpec *slot = object && method.methodType() != QMetaMethod::Signal ? slotOf(*object, method.name()) : nullptr;
        for (int p = 0; p < method.parameterCount(); ++p)
            out += (p == 0 ? "; Parameter { name: " : " Parameter { name: ") + quoted(names.value(p)) + "; " + typeOf(slot ? typeName(slot->payloads[p]) : method.parameterTypeName(p)) + " }";
        out += " }\n";
    }
    return out;
}

// A row type, and the list model whose `get` returns it.
QByteArray describeRows(const RowType &row, const QByteArray &model)
{
    QByteArray out = "    Component {\n"
                     "        name: " + quoted(row.name()) + "\n"
                     "        accessSemantics: \"value\"\n"
                     "        exports: [" + quoted("Roc/" + row.name() + " 1.0") + "]\n"
                     "        exportMetaObjectRevisions: [256]\n"
                     "        isCreatable: false\n";
    for (const RowField &field : row.fields())
        out += "        Property { name: " + quoted(field.name) + "; type: " + quoted(typeName(field.type))
            + "; isReadonly: true }\n";
    return out + "    }\n"
                 "    Component {\n"
                 "        name: " + quoted(model) + "\n"
                 "        accessSemantics: \"reference\"\n"
                 "        prototype: \"RocListModel\"\n"
                 "        Method { name: \"get\"; type: " + quoted(row.name())
        + "; Parameter { name: \"row\"; type: \"int\" } }\n"
          "    }\n";
}

QByteArray describe(const QList<const RocObject *> &objects, const QList<const RocGroup *> &groups)
{
    QByteArray out = "import QtQuick.tooling 1.2\n"
                     "\n"
                     "// Generated by roc-qt from the app's QtObjects (`roc-qt types`); don't edit.\n"
                     "Module {\n"
                     "    Component {\n"
                     "        name: \"RocListModel\"\n"
                     "        accessSemantics: \"reference\"\n"
                     "        prototype: \"QAbstractListModel\"\n"
                     + members(RocListModel::staticMetaObject) + "    }\n"
                     "    Component {\n"
                     "        name: \"Drawing\"\n"
                     "        accessSemantics: \"reference\"\n"
                     "        prototype: \"QQuickPaintedItem\"\n"
                     "        exports: [\"Roc/Drawing 1.0\"]\n"
                     "        exportMetaObjectRevisions: [256]\n"
                     + members(Drawing::staticMetaObject) + "    }\n";
    QSet<QByteArray> described;
    const auto describeObject = [&](const RocObject &object, bool single, bool creatable) {
        for (const QString &prop : object.propNames())
            if (const RocListModel *model = object.model(prop))
                if (const RowType *row = rowTypeOf(*model); row && !described.contains(row->name())) {
                    described.insert(row->name());
                    out += describeRows(*row, modelType(object, prop));
                }
        out += "    Component {\n"
               "        name: " + quoted(object.metaObject()->className()) + "\n"
               "        accessSemantics: \"reference\"\n"
               "        prototype: \"QObject\"\n"
               "        exports: [" + quoted("Roc/" + object.name().toUtf8() + " 1.0") + "]\n"
               "        exportMetaObjectRevisions: [256]\n"
             + QByteArray(creatable ? "" : "        isCreatable: false\n")
             + (single ? "        isSingleton: true\n" : "") + members(*object.metaObject(), &object) + "    }\n";
    };
    for (const RocObject *object : objects)
        describeObject(*object, true, false);
    for (const RocGroup *group : groups) {
        if (!group->shape())
            continue;
        describeObject(*group->shape(), false, group->creatable());
        out += "    Component {\n"
               "        name: " + quoted("Roc" + group->modelName().toUtf8()) + "\n"
               "        accessSemantics: \"reference\"\n"
               "        prototype: \"QAbstractListModel\"\n"
               "        exports: [" + quoted("Roc/" + group->modelName().toUtf8() + " 1.0") + "]\n"
               "        exportMetaObjectRevisions: [256]\n"
               "        isCreatable: false\n"
               "        isSingleton: true\n"
               "        Property { name: \"count\"; type: \"int\"; isReadonly: true; notify: \"countChanged\"; index: 0 }\n"
               "        Signal { name: \"countChanged\" }\n"
               "        Method { name: \"get\"; type: " + quoted(group->shape()->metaObject()->className())
             + "; isPointer: true; Parameter { name: \"row\"; type: \"int\" } }\n"
               "    }\n";
    }
    return out + "}\n";
}

bool write(const QString &path, const QByteArray &content)
{
    QFile file(path);
    if (QDir().mkpath(QFileInfo(path).absolutePath()) && file.open(QIODevice::WriteOnly)
        && file.write(content) == content.size() && file.flush())
        return true;
    qWarning("roc-qt: can't write %s: %s", qPrintable(QDir::toNativeSeparators(path)), qPrintable(file.errorString()));
    return false;
}

QByteArray read(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

} // namespace

bool writeQmlTypes(const QString &typesFile, const QString &qmlDir, const QList<const RocObject *> &objects,
                   const QList<const RocGroup *> &groups)
{
    const QByteArray types = describe(objects, groups);
    if (read(typesFile) != types && !write(typesFile, types))
        return false;

    const QList<QByteArray> lines{"typeinfo " + QDir(qmlDir).relativeFilePath(typesFile).toUtf8(), "import Roc"};
    const QString qmldir = QDir(qmlDir).filePath("qmldir");
    if (!QFile::exists(qmldir))
        return write(qmldir, "# The app's Roc objects for the QML tools, and the row types of its lists\n"
                             "# (see roc-qt types).\n" + lines.join('\n') + "\n"
                             "# `Drawing` is an Item.\n"
                             "depends QtQuick\n");
    const QByteArray content = read(qmldir);
    for (const QByteArray &line : lines)
        if (!content.contains(line))
            qWarning("roc-qt: add the line '%s' to %s so QML sees the Roc types", line.constData(),
                     qPrintable(QDir::toNativeSeparators(qmldir)));
    return true;
}
