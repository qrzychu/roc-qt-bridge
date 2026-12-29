#include "RocGroup.h"

#include <QPointer>
#include <QQmlEngine>
#include <QQmlInfo>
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
    bool qml; // QML made it: its id is a `Member` node with its key, `~key`
};

std::vector<MemberNodes> membersOf(const qtvalue::Nodes &nodes)
{
    std::vector<MemberNodes> members;
    size_t pos = 1; // after List
    // Each id is an `Int`, or in a snapshot a `Member`.
    while (pos + 1 < nodes.count && (qtvalue::kind(nodes[pos]) == qtvalue::Int || qtvalue::kind(nodes[pos]) == qtvalue::Member)) {
        const size_t end = qtvalue::skip(nodes, pos + 1);
        const bool qml = qtvalue::kind(nodes[pos]) == qtvalue::Member && roc::strToBytes(qtvalue::text(nodes[pos])).startsWith('~');
        members.push_back({static_cast<quint64>(qtvalue::number(nodes[pos])), nodes.slice(pos + 1, end), qml});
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

// What the factory of a QML type needs. Never freed, as the type isn't: an old
// window may still make objects of it after its group went (a hot reload).
struct QmlTypeData
{
    QPointer<RocGroup> group;
    std::shared_ptr<RocObject> shape;
    std::vector<qtvalue::OwnedNode> props;
};

std::vector<std::shared_ptr<const roc::tokens::Pin>> *g_keptPins = nullptr;

} // namespace

// An object QML made (`Counter { key: "apples" }`), in the memory QML gives:
// QQmlType::create, so QML deletes it as it would one of its own types.
class QmlMadeObject final : public RocObject
{
public:
    enum class State { Making, Asked, Live, Dead };

    QmlMadeObject(const RocObject &like, const qtvalue::Nodes &props, QPointer<RocGroup> group)
        : RocObject(like, props, nullptr), m_group(std::move(group))
    {
        setHeld(true);
        setSend([this](RocList message) {
            if (m_group)
                m_group->fromQml(this, message);
            else
                qtvalue::release(message);
        });
        setOnComplete([this] {
            if (m_group)
                m_group->completed(this);
            else
                m_state = State::Dead;
        });
    }

    ~QmlMadeObject() override
    {
        QQmlPrivate::qdeclarativeelement_destructor(this);
        for (const RocList &message : m_held)
            qtvalue::release(message);
        if (m_group)
            m_group->gone(this);
        if (m_pin && g_keptPins)
            g_keptPins->push_back(std::move(m_pin));
    }

    // QQmlType::create allocates more than the object: see QQmlPrivate::QQmlElement.
    static void operator delete(void *ptr) { ::operator delete(ptr); }
#ifdef Q_CC_MSVC
    static void operator delete(void *, void *) {}
#endif

    QPointer<RocGroup> m_group;
    State m_state = State::Making;
    std::vector<RocList> m_held;          // messages until Roc has it
    std::shared_ptr<const roc::tokens::Pin> m_pin; // holds its id while it is there
    bool m_warned = false;
};

RocGroup::RocGroup(const QString &name, const qtvalue::Nodes &members, const qtvalue::Nodes &example,
                   const QList<SignalSpec> &signalSpecs, const QList<WriteSpec> &writeSpecs, const ObjectTypes &types,
                   bool creatable, SendFn send, PostFn post, QObject *parent)
    : QAbstractListModel(parent), m_name(name), m_signalSpecs(signalSpecs), m_writeSpecs(writeSpecs), m_types(types),
      m_creatable(creatable), m_send(std::move(send)), m_post(std::move(post))
{
    if (const auto props = shapeOf(members, example))
        learnShape(*props);
    update(members);
}

void RocGroup::keepPins(std::vector<std::shared_ptr<const roc::tokens::Pin>> *pins) { g_keptPins = pins; }

void RocGroup::learnShape(const qtvalue::Nodes &props)
{
    m_shape = std::make_shared<RocObject>(m_name, props, qtvalue::Nodes(), m_signalSpecs, m_writeSpecs, m_types,
                                          [](RocList message) { qtvalue::release(message); }, nullptr, nullptr,
                                          m_creatable);
    m_shapeProps = qtvalue::copy(props);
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
    if (m_creatable) {
        registration.objectSize = sizeof(QmlMadeObject);
        registration.create = &RocGroup::createInto;
        registration.userdata = new QmlTypeData{this, m_shape, m_shapeProps};
    } else {
        registration.noCreationReason = QStringLiteral("Roc creates these (slots.create!)");
    }
    registration.uri = "Roc";
    // Apart from the versions of the row types, which are 1.x too: names differ.
    registration.version = QTypeRevision::fromVersion(1, version);
    registration.elementName = elementName->constData();
    registration.metaObject = type->meta.get();
    registration.parserStatusCast = m_creatable ? QQmlPrivate::StaticCastSelector<QmlMadeObject, QQmlParserStatus>::cast() : -1;
    registration.valueSourceCast = -1;
    registration.valueInterceptorCast = registration.finalizerCast = -1;
    registration.revision = QTypeRevision::zero();
    if (QQmlPrivate::qmlregister(QQmlPrivate::TypeRegistration, &registration) < 0)
        qWarning("roc-qt: couldn't register the QML type %s", elementName->constData());
}

RocObject *RocGroup::make(quint64 id, const qtvalue::Nodes &props)
{
    if (!m_shape)
        learnShape(props);
    auto *object = new RocObject(m_name, props, qtvalue::Nodes(), m_signalSpecs, m_writeSpecs, m_types,
                                 [this, id](RocList message) { m_send(id, message); }, this, m_shape.get());
    object->setId(static_cast<qint64>(id));
    object->lockKey(); // Roc made it: it has none
    return object;
}

void RocGroup::createInto(void *memory, void *userdata)
{
    const auto *data = static_cast<const QmlTypeData *>(userdata);
    const RocList props = qtvalue::toRoc(data->props);
    new (memory) QmlMadeObject(*data->shape, qtvalue::Nodes(props), data->group);
    qtvalue::release(props);
}

// QML has made the object and set what it declares, the key too.
void RocGroup::completed(QmlMadeObject *object)
{
    object->lockKey();
    const QString &key = object->key();
    QString problem;
    if (key.isEmpty()) {
        problem = QString("a %1 needs a key, set in its declaration (key: \"...\"); without one it isn't a Roc object").arg(m_name);
    } else {
        // Another object of the same QML (a QML reload makes a new engine) with the key.
        const QQmlEngine *engine = qmlEngine(object);
        const auto same = [&](const RocObject *other) {
            const auto *made = dynamic_cast<const QmlMadeObject *>(other);
            return made && made != object && made->key() == key && qmlEngine(made) == engine;
        };
        if (std::any_of(m_members.cbegin(), m_members.cend(), [&](const Member &member) { return same(member.object); })
            || std::any_of(m_asked.cbegin(), m_asked.cend(), same))
            problem = QString("another %1 has the key \"%2\": a key is for one object, so this one isn't a Roc object")
                          .arg(m_name, key);
    }
    if (!problem.isEmpty()) {
        qmlWarning(object) << problem;
        object->m_state = QmlMadeObject::State::Dead;
        for (const RocList &message : object->m_held)
            qtvalue::release(message);
        object->m_held.clear();
        return;
    }
    ask(object);
}

// Roc makes the object, or gives it the id and the state of the one with its key.
void RocGroup::ask(QmlMadeObject *object)
{
    // An object QML destroyed goes first, so that one made again with its key
    // (a Loader switched off and on) starts afresh.
    roc::tokens::flush();
    const quint64 id = roc::tokens::freshId();
    object->m_state = QmlMadeObject::State::Asked;
    m_asked.insert(id, object);
    m_post(qtvalue::toRoc({{qtvalue::Tag, 1, "Made"}, {qtvalue::Member, static_cast<int64_t>(id), object->key().toUtf8()}}));
}

void RocGroup::attach(QmlMadeObject *object, quint64 id, const qtvalue::Nodes &props)
{
    object->setId(static_cast<qint64>(id));
    object->m_pin = roc::tokens::hold(roc::tokens::kindOfGroup(m_name.toUtf8()), id);
    object->m_state = QmlMadeObject::State::Live;
    beginInsertRows(QModelIndex(), count(), count());
    m_members.append({id, object, true});
    m_byId.insert(id, object);
    endInsertRows();
    m_destroyed.removeAll(id);
    object->setHeld(false);
    object->takeProps(props);
    RocObject::objectChanged(m_name, static_cast<qint64>(id));
    Q_EMIT countChanged();
    // What QML wrote and called until now: the declared props, through their setters.
    const std::vector<RocList> held = std::exchange(object->m_held, {});
    for (const RocList &message : held)
        m_send(id, message);
}

void RocGroup::fromQml(QmlMadeObject *object, RocList message)
{
    switch (object->m_state) {
    case QmlMadeObject::State::Making:
    case QmlMadeObject::State::Asked:
        object->m_held.push_back(message);
        break;
    case QmlMadeObject::State::Live:
        // Also after Roc removed it: the message is then `Undelivered`.
        m_send(static_cast<quint64>(object->id()), message);
        break;
    case QmlMadeObject::State::Dead:
        if (!std::exchange(object->m_warned, true))
            qmlWarning(object) << "this " << m_name << " isn't a Roc object (see above), so what it is sent goes nowhere";
        qtvalue::release(message);
        break;
    }
}

// QML destroyed the object. Its pin goes after this (or is kept, see keepPins),
// and the host then removes it in Roc.
void RocGroup::gone(QmlMadeObject *object)
{
    for (auto it = m_asked.begin(); it != m_asked.end();)
        it = it.value() == object ? m_asked.erase(it) : std::next(it);
    bool removed = false;
    for (int row = count() - 1; row >= 0; --row) {
        if (m_members[row].object != object)
            continue;
        const quint64 id = m_members[row].id;
        beginRemoveRows(QModelIndex(), row, row);
        m_members.removeAt(row);
        if (m_byId.value(id) == object)
            m_byId.remove(id);
        endRemoveRows();
        if (rowOf(id) < 0)
            m_destroyed.append(id);
        RocObject::objectChanged(m_name, static_cast<qint64>(id));
        removed = true;
    }
    if (removed)
        Q_EMIT countChanged();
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

int RocGroup::rowOf(quint64 id) const
{
    for (int row = 0; row < count(); ++row)
        if (m_members[row].id == id)
            return row;
    return -1;
}

void RocGroup::add(quint64 id, const qtvalue::Nodes &props)
{
    RocObject *object = make(id, props);
    beginInsertRows(QModelIndex(), count(), count());
    m_members.append({id, object});
    m_byId.insert(id, object);
    endInsertRows();
    RocObject::objectChanged(m_name, static_cast<qint64>(id));
}

void RocGroup::removeRow(int row)
{
    beginRemoveRows(QModelIndex(), row, row);
    const Member member = m_members[row];
    if (m_byId.value(member.id) == member.object)
        m_byId.remove(member.id);
    m_members.removeAt(row);
    endRemoveRows();
    RocObject::objectChanged(m_name, static_cast<qint64>(member.id));
    if (member.qml) {
        // QML owns it, and keeps it: it is no Roc object any more, and what it
        // sends is `Undelivered`. It holds its id no longer.
        static_cast<QmlMadeObject *>(member.object)->m_pin.reset();
        return;
    }
    // The view drops the row's delegate a little later (after a remove
    // transition, if it has one), and until then its bindings still read the
    // object. Roc ignores messages from it.
    QTimer::singleShot(RetireMs, member.object, &QObject::deleteLater);
}

void RocGroup::update(const qtvalue::Nodes &nodes)
{
    const std::vector<MemberNodes> next = membersOf(nodes);
    const int before = count();
    QList<QPointer<RocObject>> lost; // objects QML made that Roc has no more (a fresh state)
    for (int row = count() - 1; row >= 0; --row) {
        const quint64 id = m_members[row].id;
        if (std::any_of(next.begin(), next.end(), [id](const MemberNodes &m) { return m.id == id; }))
            continue;
        if (m_members[row].qml)
            lost.append(m_members[row].object);
        removeRow(row);
    }
    for (const MemberNodes &member : next) {
        if (RocObject *object = m_byId.value(member.id))
            object->takeProps(member.props);
        else if (!member.qml)
            add(member.id, member.props);
        // One QML made and this group has no object for (a hot reload rebuilt
        // the group): the new QML's object with its key takes it.
    }
    if (before != count())
        Q_EMIT countChanged();
    // They start afresh, as Roc's own objects do.
    for (const QPointer<RocObject> &object : lost)
        QTimer::singleShot(0, this, [this, object] {
            if (auto *made = dynamic_cast<QmlMadeObject *>(object.data()))
                ask(made);
        });
}

void RocGroup::apply(const qtvalue::Nodes &change)
{
    if (change.count < 2 || qtvalue::kind(change[0]) != qtvalue::Tag || qtvalue::kind(change[1]) != qtvalue::Int) {
        qWarning("roc-qt: %s: malformed change to a group", qPrintable(m_name));
        return;
    }
    const QByteArray what = roc::strToBytes(qtvalue::text(change[0]));
    const quint64 id = static_cast<quint64>(qtvalue::number(change[1]));
    const qtvalue::Nodes rest = change.slice(2, change.count);
    RocObject *object = m_byId.value(id);
    if (what == "Changed" && object) {
        object->applyChanges(rest);
    } else if (what == "Created" && m_asked.contains(id)) {
        attach(m_asked.take(id), id, rest);
    } else if (what == "Created" && rowOf(id) < 0) {
        add(id, rest);
        Q_EMIT countChanged();
    } else if (what == "Kept" && m_asked.contains(id) && rest.count > 0 && qtvalue::kind(rest[0]) == qtvalue::Int) {
        attach(m_asked.take(id), static_cast<quint64>(qtvalue::number(rest[0])), rest.slice(1, rest.count));
    } else if (what == "Removed" && rowOf(id) >= 0) {
        for (int row; (row = rowOf(id)) >= 0;)
            removeRow(row);
        Q_EMIT countChanged();
    } else if (what == "Removed" && m_destroyed.removeAll(id) > 0) {
        // QML destroyed it, and Roc has let it go too.
    } else {
        qWarning("roc-qt: %s: %s for object %llu doesn't fit the group", qPrintable(m_name), what.constData(),
                 static_cast<unsigned long long>(id));
    }
}

void RocGroup::emitSignals(const qtvalue::Nodes &nodes)
{
    if (nodes.count < 2 || qtvalue::kind(nodes[0]) != qtvalue::Int)
        return;
    if (RocObject *object = m_byId.value(static_cast<quint64>(qtvalue::number(nodes[0]))))
        object->emitRocSignals(nodes, 1);
}
