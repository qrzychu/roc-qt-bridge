#include "RocGroup.h"

#include <QTimer>
#include <qqml.h>

#include <algorithm>
#include <optional>
#include <vector>

namespace {

constexpr int ObjectRole = Qt::UserRole;
constexpr int RetireMs = 2000;

struct MemberNodes
{
    quint64 id;
    qtvalue::Nodes props;
};

std::vector<MemberNodes> membersOf(const qtvalue::Nodes &nodes)
{
    std::vector<MemberNodes> members;
    size_t pos = 1; // after List
    while (pos + 1 < nodes.count && nodes[pos].kind == qtvalue::Int) {
        const size_t end = qtvalue::skip(nodes, pos + 1);
        members.push_back({static_cast<quint64>(nodes[pos].int_field), nodes.slice(pos + 1, end)});
        pos = end;
    }
    return members;
}

// The props all of a group's objects look like: the first one's, or the example.
std::optional<qtvalue::Nodes> shapeOf(const qtvalue::Nodes &members, const qtvalue::Nodes &example)
{
    if (const auto list = membersOf(members); !list.empty())
        return list.front().props;
    if (example.count > 0)
        return example;
    return std::nullopt;
}

// `TodoItem *` as a metatype, for a class that only exists at runtime.
struct PointerType : QtPrivate::QMetaTypeInterface
{
    std::shared_ptr<const QMetaObject> meta;
    QByteArray typeName;
};

} // namespace

RocGroup::RocGroup(const QString &name, const qtvalue::Nodes &members, const qtvalue::Nodes &example,
                   const QList<SignalSpec> &signalSpecs, const QList<WriteSpec> &writeSpecs, const ObjectTypes &types,
                   SendFn send, QObject *parent)
    : QAbstractListModel(parent), m_name(name), m_signalSpecs(signalSpecs), m_writeSpecs(writeSpecs), m_types(types),
      m_send(std::move(send))
{
    if (const auto props = shapeOf(members, example))
        learnShape(*props);
    update(members);
}

void RocGroup::learnShape(const qtvalue::Nodes &props)
{
    m_shape = std::make_unique<RocObject>(m_name, props, qtvalue::Nodes(), m_signalSpecs, m_writeSpecs, m_types,
                                          [](RocList message) { qtvalue::release(message); });
    registerType();
}

// Makes `TodoItem` a type in the QML module `Roc`, as RowType does for rows.
// Types are never freed: the window a hot reload replaces still uses them.
void RocGroup::registerType()
{
    static int version = 0;
    ++version;
    auto *type = new PointerType{};
    type->meta = m_shape->sharedMetaObject();
    type->typeName = QByteArray(type->meta->className()) + '_' + QByteArray::number(version) + '*';
    type->revision = QtPrivate::QMetaTypeInterface::CurrentRevision;
    type->alignment = alignof(QObject *);
    type->size = sizeof(QObject *);
    type->flags = QMetaType::PointerToQObject | QMetaType::RelocatableType;
    type->metaObjectFn = [](const QtPrivate::QMetaTypeInterface *self) {
        return static_cast<const PointerType *>(self)->meta.get();
    };
    type->name = type->typeName.constData();
    type->equals = [](const QtPrivate::QMetaTypeInterface *, const void *a, const void *b) {
        return *static_cast<QObject *const *>(a) == *static_cast<QObject *const *>(b);
    };

    auto *elementName = new QByteArray(m_name.toUtf8());
    QQmlPrivate::RegisterType registration{};
    registration.structVersion = QQmlPrivate::RegisterType::CurrentVersion;
    registration.typeId = QMetaType(type);
    registration.noCreationReason = QStringLiteral("Roc creates these (slots.create!)");
    registration.uri = "Roc";
    // Apart from the versions of the row types, which are 1.x too: names differ.
    registration.version = QTypeRevision::fromVersion(1, version);
    registration.elementName = elementName->constData();
    registration.metaObject = type->meta.get();
    registration.parserStatusCast = registration.valueSourceCast = -1;
    registration.valueInterceptorCast = registration.finalizerCast = -1;
    registration.revision = QTypeRevision::zero();
    if (QQmlPrivate::qmlregister(QQmlPrivate::TypeRegistration, &registration) < 0)
        qWarning("roc-qt: couldn't register the QML type %s", elementName->constData());
}

RocObject *RocGroup::make(quint64 id, const qtvalue::Nodes &props)
{
    if (!m_shape)
        learnShape(props);
    return new RocObject(m_name, props, qtvalue::Nodes(), m_signalSpecs, m_writeSpecs, m_types,
                         [this, id](RocList message) { m_send(id, message); }, this, m_shape.get());
}

int RocGroup::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : count(); }

QVariant RocGroup::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_members.size() || role != ObjectRole)
        return {};
    return QVariant::fromValue<QObject *>(m_members[index.row()].object);
}

QHash<int, QByteArray> RocGroup::roleNames() const { return {{ObjectRole, "modelData"}}; }

QObject *RocGroup::get(int row) const { return row >= 0 && row < m_members.size() ? m_members[row].object : nullptr; }

bool RocGroup::sameShape(const qtvalue::Nodes &members, const qtvalue::Nodes &example,
                         const QList<SignalSpec> &signalSpecs, const QList<WriteSpec> &writeSpecs,
                         const ObjectTypes &types) const
{
    const auto props = shapeOf(members, example);
    if (!props)
        return true;
    return m_shape && m_shape->sameShape(*props, qtvalue::Nodes(), signalSpecs, writeSpecs, types);
}

void RocGroup::update(const qtvalue::Nodes &nodes)
{
    const std::vector<MemberNodes> next = membersOf(nodes);
    const int before = count();
    for (int row = count() - 1; row >= 0; --row) {
        const quint64 id = m_members[row].id;
        if (std::any_of(next.begin(), next.end(), [id](const MemberNodes &m) { return m.id == id; }))
            continue;
        beginRemoveRows(QModelIndex(), row, row);
        RocObject *gone = m_members[row].object;
        m_members.removeAt(row);
        endRemoveRows();
        // The view drops the row's delegate a little later (after a remove
        // transition, if it has one), and until then its bindings still read the
        // object. Roc ignores messages from it.
        QTimer::singleShot(RetireMs, gone, &QObject::deleteLater);
    }
    // Roc only appends, so the objects that stay are in the same order.
    for (size_t i = 0; i < next.size(); ++i) {
        const int row = static_cast<int>(i);
        if (row < count()) {
            m_members[row].object->takeProps(next[i].props);
            continue;
        }
        RocObject *object = make(next[i].id, next[i].props);
        beginInsertRows(QModelIndex(), row, row);
        m_members.append({next[i].id, object});
        endInsertRows();
    }
    if (before != count())
        Q_EMIT countChanged();
}

void RocGroup::emitSignals(const qtvalue::Nodes &nodes)
{
    if (nodes.count < 2 || nodes[0].kind != qtvalue::Int)
        return;
    const quint64 id = static_cast<quint64>(nodes[0].int_field);
    for (const Member &member : std::as_const(m_members)) {
        if (member.id == id) {
            member.object->emitRocSignals(nodes, 1);
            return;
        }
    }
}
