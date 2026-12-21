#include "RowType.h"

#include <QHash>
#include <QtCore/private/qmetaobject_p.h>
#include <QtCore/private/qmetaobjectbuilder_p.h>
#include <qqml.h>

#include <new>

namespace {

constexpr const char *Module = RowType::Module;

using Interface = QtPrivate::QMetaTypeInterface;

// What a value of every RowType holds; default-constructed rows are empty.
struct Row
{
    const RowType *type = nullptr;
    QVariantList values;
};

QHash<QByteArray, const RowType *> &registry()
{
    static QHash<QByteArray, const RowType *> types;
    return types;
}

QMetaType metaTypeOf(RowField::Type type)
{
    switch (type) {
    case RowField::Bool:
        return QMetaType::fromType<bool>();
    case RowField::Int:
        return QMetaType::fromType<qlonglong>();
    case RowField::Float:
        return QMetaType::fromType<double>();
    case RowField::String:
        return QMetaType::fromType<QString>();
    case RowField::Variant:
        break;
    }
    return QMetaType::fromType<QVariant>();
}

// Reads property `id` of a row (Qt passes the row as the "object").
void readField(QObject *object, QMetaObject::Call call, int id, void **argv)
{
    if (call != QMetaObject::ReadProperty)
        return;
    const Row &row = *reinterpret_cast<const Row *>(object);
    if (!row.type || id < 0 || id >= row.values.size())
        return;
    const QVariant &value = row.values[id];
    switch (row.type->fields()[id].type) {
    case RowField::Bool:
        *reinterpret_cast<bool *>(argv[0]) = value.toBool();
        break;
    case RowField::Int:
        *reinterpret_cast<qlonglong *>(argv[0]) = value.toLongLong();
        break;
    case RowField::Float:
        *reinterpret_cast<double *>(argv[0]) = value.toDouble();
        break;
    case RowField::String:
        *reinterpret_cast<QString *>(argv[0]) = value.toString();
        break;
    case RowField::Variant:
        *reinterpret_cast<QVariant *>(argv[0]) = value;
        break;
    }
}

void construct(const Interface *, void *where) { new (where) Row; }
void copyConstruct(const Interface *, void *where, const void *from) { new (where) Row(*static_cast<const Row *>(from)); }
void moveConstruct(const Interface *, void *where, void *from) { new (where) Row(std::move(*static_cast<Row *>(from))); }
void destroy(const Interface *, void *row) { static_cast<Row *>(row)->~Row(); }
bool equal(const Interface *, const void *a, const void *b)
{
    const Row &x = *static_cast<const Row *>(a);
    const Row &y = *static_cast<const Row *>(b);
    return x.type == y.type && x.values == y.values;
}

} // namespace

RowType::RowType(const QByteArray &name, const RowFields &fields, int version)
    : Interface{}, m_qmlName(name), m_typeName(name + '_' + QByteArray::number(version)), m_fields(fields)
{
    QMetaObjectBuilder builder;
    builder.setClassName(m_typeName);
    builder.setSuperClass(nullptr);
    builder.setFlags(PropertyAccessInStaticMetaCall);
    builder.setStaticMetacallFunction(readField);
    for (const RowField &field : fields) {
        const QMetaType type = metaTypeOf(field.type);
        QMetaPropertyBuilder property = builder.addProperty(field.name, type.name(), type);
        property.setReadable(true);
        property.setWritable(false);
        property.setStored(true);
    }
    m_meta = builder.toMetaObject();

    Interface &type = *this;
    type.revision = Interface::CurrentRevision;
    type.alignment = alignof(Row);
    type.size = sizeof(Row);
    type.flags = QMetaType::NeedsConstruction | QMetaType::NeedsDestruction | QMetaType::RelocatableType
        | QMetaType::IsGadget;
    type.metaObjectFn = [](const Interface *self) { return static_cast<const RowType *>(self)->m_meta; };
    type.name = m_typeName.constData();
    type.defaultCtr = construct;
    type.copyCtr = copyConstruct;
    type.moveCtr = moveConstruct;
    type.dtor = destroy;
    type.equals = equal;
}

void RowType::registerModule() { qmlRegisterModule(Module, 1, 0); }

const RowType *RowType::latest(const QByteArray &name) { return registry().value(name); }

const RowType *RowType::get(const QByteArray &name, const RowFields &fields)
{
    const RowType *current = latest(name);
    if (current && current->fields() == fields)
        return current;

    // QML takes the highest version of a type.
    static int version = 0;
    auto *type = new RowType(name, fields, ++version);
    QQmlPrivate::RegisterType registration{};
    registration.structVersion = QQmlPrivate::RegisterType::CurrentVersion;
    registration.typeId = QMetaType(type);
    registration.uri = Module;
    registration.version = QTypeRevision::fromVersion(1, version);
    registration.elementName = type->m_qmlName.constData();
    registration.metaObject = type->m_meta;
    registration.parserStatusCast = registration.valueSourceCast = -1;
    registration.valueInterceptorCast = registration.finalizerCast = -1;
    registration.revision = QTypeRevision::zero();
    registration.creationMethod = QQmlPrivate::ValueTypeCreationMethod::None;
    if (QQmlPrivate::qmlregister(QQmlPrivate::TypeRegistration, &registration) < 0)
        qWarning("roc-qt: couldn't register the QML type %s", name.constData());
    registry().insert(name, type);
    return type;
}

QByteArray RowType::nameFor(const QString &object, const QString &prop)
{
    QString name = object;
    if (!name.isEmpty())
        name[0] = name[0].toLower();
    for (QString part : prop.split('_', Qt::SkipEmptyParts)) {
        part[0] = part[0].toUpper();
        name += part;
    }
    return name.toUtf8() + "Row";
}

std::optional<RowFields> RowType::fieldsAt(const qtvalue::Nodes &nodes, size_t pos)
{
    if (pos + 1 >= nodes.count || !qtvalue::isListStart(nodes[pos]) || qtvalue::kind(nodes[pos + 1]) != qtvalue::Record)
        return std::nullopt;
    RowFields fields;
    for (size_t p = pos + 2; p < nodes.count && qtvalue::isField(nodes[p]);) {
        RowField::Type type = RowField::Variant;
        switch (qtvalue::kind(nodes[p + 1])) {
        case qtvalue::Bool:
            type = RowField::Bool;
            break;
        case qtvalue::Int:
        case qtvalue::Token:
            type = RowField::Int;
            break;
        case qtvalue::Float:
        case qtvalue::Dec:
            type = RowField::Float;
            break;
        case qtvalue::Str:
            type = RowField::String;
            break;
        default:
            break;
        }
        fields.append({roc::strToBytes(qtvalue::text(nodes[p])), type});
        p = qtvalue::skip(nodes, p + 1);
    }
    return fields;
}

QVariant RowType::make(const QVariantList &values) const
{
    const Row row{this, values};
    return QVariant(QMetaType(this), &row);
}

std::optional<QVariantMap> RowType::toMap(const QVariant &value)
{
    const QMetaType type = value.metaType();
    if (!type.isValid() || type.iface()->copyCtr != copyConstruct)
        return std::nullopt;
    const Row &row = *static_cast<const Row *>(value.constData());
    QVariantMap map;
    for (qsizetype i = 0; row.type && i < row.values.size(); ++i)
        map.insert(QString::fromUtf8(row.type->fields()[i].name), row.values[i]);
    return map;
}
