#include "RocObject.h"

#include <QtCore/private/qmetaobjectbuilder_p.h>

#include <QMultiHash>
#include <QPointer>
#include <QQmlInfo>
#include <QSet>

#include <cstdlib>
#include <cstring>

#include "RocListModel.h"

namespace {

QByteArray qmlSignature(const SignalSpec &spec)
{
    QByteArray sig = spec.qmlName + "(";
    for (int i = 0; i < spec.payloads; ++i)
        sig += i == 0 ? "QVariant" : ",QVariant";
    return sig + ")";
}

QList<QByteArray> payloadNames(int count, const QByteArray &name = "payload")
{
    if (count == 1)
        return {name};
    QList<QByteArray> names;
    for (int i = 0; i < count; ++i)
        names.append(name + QByteArray::number(i));
    return names;
}

// The top-level fields of the props record at the start of `nodes`.
struct FieldSpan
{
    QString name;
    size_t value;
};
QList<FieldSpan> fieldsOf(const qtvalue::Nodes &nodes)
{
    QList<FieldSpan> fields;
    if (nodes.count == 0 || qtvalue::kind(nodes[0]) != qtvalue::Record)
        return fields;
    size_t pos = 1;
    while (pos < nodes.count && qtvalue::isField(nodes[pos])) {
        fields.append({roc::strToQString(qtvalue::text(nodes[pos])), pos + 1});
        pos = qtvalue::skip(nodes, pos + 1);
    }
    return fields;
}

// The rows of a list prop: the fields from its own rows, else from the Roc
// types, else from the example. `fields` is empty if none of them knows.
RowSpec rowSpecOf(const QString &object, const qtvalue::Nodes &props, const FieldSpan &field,
                  const qtvalue::Nodes &example, const ObjectTypes &types)
{
    const auto known = types.rows.constFind(field.name);
    RowSpec row = known != types.rows.constEnd() ? *known : RowSpec{RowType::nameFor(object, field.name), {}};
    if (const auto fields = RowType::fieldsAt(props, field.value)) {
        if (!row.fields.isEmpty() && row.fields != *fields)
            qWarning("roc-qt: the type information for %s.%s is out of date; build the app with roc-qt",
                     qPrintable(object), qPrintable(field.name));
        row.fields = *fields;
    } else if (row.fields.isEmpty()) {
        for (const FieldSpan &other : fieldsOf(example))
            if (other.name == field.name)
                row.fields = RowType::fieldsAt(example, other.value).value_or(RowFields{});
    }
    return row;
}

// The objects whose props name an object, by `RocObject::keyOf`.
QMultiHash<QString, RocObject *> &referrers()
{
    static QMultiHash<QString, RocObject *> all;
    return all;
}

// `Some(object)` (any one-payload tag holding an object), the value at `pos`:
// where the object is, else `pos`.
size_t someObject(const qtvalue::Nodes &props, size_t pos)
{
    const QtNode &node = props[pos];
    if (qtvalue::kind(node) == qtvalue::Tag && qtvalue::number(node) == 1 && pos + 1 < props.count && qtvalue::kind(props[pos + 1]) == qtvalue::Object)
        return pos + 1;
    return pos;
}

} // namespace

RocObject::PropType RocObject::propTypeOf(const qtvalue::Nodes &props, size_t pos, const QString &prop,
                                          const ObjectTypes &types)
{
    const PropType type = typeOf(qtvalue::kind(props[pos]));
    if (type == PropType::Variant && qtvalue::kind(props[pos]) == qtvalue::Tag
        && (types.objectProps.contains(prop) || qtvalue::kind(props[someObject(props, pos)]) == qtvalue::Object))
        return PropType::Object;
    return type;
}

void RocObject::refer(int index, const Ref &ref)
{
    const Ref old = m_propRefs[index];
    if (old.name == ref.name && old.id == ref.id)
        return;
    m_propRefs[index] = ref;
    const auto refersTo = [this](const QString &key) {
        for (const Ref &each : std::as_const(m_propRefs))
            if (!each.name.isEmpty() && keyOf(each) == key)
                return true;
        return false;
    };
    if (!old.name.isEmpty() && !refersTo(keyOf(old)))
        referrers().remove(keyOf(old), this);
    if (!ref.name.isEmpty() && !referrers().contains(keyOf(ref), this))
        referrers().insert(keyOf(ref), this);
}

void RocObject::objectChanged(const QString &name, qint64 id)
{
    const QString key = keyOf({name, id});
    QList<QPointer<RocObject>> objects;
    for (RocObject *object : referrers().values(key))
        objects.append(object);
    for (const QPointer<RocObject> &object : objects)
        for (qsizetype i = 0; object && i < object->m_propRefs.size(); ++i)
            if (object->m_propTypes[i] == PropType::Object && !object->m_propRefs[i].name.isEmpty()
                && keyOf(object->m_propRefs[i]) == key) {
                void *args[] = {nullptr};
                object->notify(static_cast<int>(i), args);
            }
}

RocObject::PropType RocObject::typeOf(uint8_t kind)
{
    switch (kind) {
    case qtvalue::Bool:
        return PropType::Bool;
    case qtvalue::Int:
    case qtvalue::Token:
        return PropType::Int;
    case qtvalue::Float:
    case qtvalue::Dec:
        return PropType::Float;
    case qtvalue::Str:
        return PropType::String;
    case qtvalue::List:
    case qtvalue::WholeList:
        return PropType::Model;
    case qtvalue::Object:
        return PropType::Object;
    default:
        return PropType::Variant;
    }
}

RocObject::RocObject(const QString &name, const qtvalue::Nodes &props, const qtvalue::Nodes &example,
                     const QList<SignalSpec> &signalSpecs,
                     const QList<WriteSpec> &writeSpecs, const ObjectTypes &types, SendFn send, QObject *parent,
                     const RocObject *like, bool keyed)
    : QObject(parent), m_name(name), m_send(std::move(send)), m_keyed(like ? like->m_keyed : keyed),
      m_signalSpecs(signalSpecs), m_writeSpecs(writeSpecs), m_types(types)
{
    setObjectName(name);

    QMetaObjectBuilder builder;
    builder.setClassName(QByteArray("Roc") + name.toUtf8());
    builder.setSuperClass(&QObject::staticMetaObject);

    const QList<FieldSpan> fields = fieldsOf(props);
    if (props.count > 0 && qtvalue::kind(props[0]) != qtvalue::Record)
        qWarning("roc-qt: %s: props aren't a record", qPrintable(name));

    // Signals first: QMetaObject::activate takes the local signal index, which
    // equals the local method index only while every signal precedes the
    // other methods.
    QList<int> notifiers;
    for (const FieldSpan &field : fields) {
        notifiers.append(builder.addSignal(field.name.toUtf8() + "Changed()").index());
        m_propNames.append(field.name);
        // A `QtList` marks the list it is sent as when it is not a prop itself
        // (platform/QtList.roc): then all its rows come at every change.
        for (size_t at = field.value, end = qtvalue::skip(props, field.value); at < end; ++at)
            if (qtvalue::kind(props[at]) == qtvalue::WholeList) {
                qWarning("roc-qt: %s.%s: a QtList inside another value, or made in with_computed, sends all its "
                         "rows on every change; make it a prop of its own in with_public_props",
                         qPrintable(name), qPrintable(field.name));
                break;
            }
        m_propTypes.append(propTypeOf(props, field.value, field.name, types));
        m_propValues.append(QVariant());
        m_propModels.append(nullptr);
        m_propRefs.append(Ref());
        m_propPacked.append(QByteArray());
        {
            // The kind from the types, else from the object it names now.
            QByteArray kind = types.objectProps.value(field.name);
            const QtNode &named = props[someObject(props, field.value)];
            if (kind.isEmpty() && m_propTypes.last() == PropType::Object && qtvalue::kind(named) == qtvalue::Object)
                kind = roc::strToBytes(qtvalue::text(named));
            m_propKinds.append(m_propTypes.last() == PropType::Object ? kind : QByteArray());
        }
        m_writeSlots.append(QString());
    }
    for (const WriteSpec &spec : writeSpecs) {
        const qsizetype index = m_propNames.indexOf(spec.prop);
        if (index < 0)
            qWarning("roc-qt: %s: writable prop %s isn't a public prop", qPrintable(name), qPrintable(spec.prop));
        else if (m_propTypes[index] == PropType::Model)
            qWarning("roc-qt: %s: list prop %s can't be writable; send its changes instead", qPrintable(name),
                     qPrintable(spec.prop));
        else
            m_writeSlots[index] = spec.slot;
    }
    for (const SignalSpec &spec : signalSpecs) {
        QMetaMethodBuilder signal = builder.addSignal(qmlSignature(spec));
        signal.setParameterNames(payloadNames(spec.payloads));
        m_signalByTag.insert(spec.tag, signal.index());
    }
    {
        QMetaMethodBuilder signal = builder.addSignal("rocSignal(QString,QVariant)");
        signal.setParameterNames({"name", "payload"});
        m_rocSignal = signal.index();
    }
    if (m_keyed)
        m_keySignal = builder.addSignal("keyChanged()").index();
    m_signalCount = builder.methodCount();

    // send(message) / send(tag, payload) / send(tag, p1, p2); QML picks the
    // overload by argument count.
    QMetaMethodBuilder send1 = builder.addMethod("send(QJSValue)");
    send1.setParameterNames({"message"});
    QMetaMethodBuilder send2 = builder.addMethod("send(QString,QJSValue)");
    send2.setParameterNames({"tag", "payload"});
    QMetaMethodBuilder send3 = builder.addMethod("send(QString,QJSValue,QJSValue)");
    send3.setParameterNames({"tag", "payload0", "payload1"});
    m_sendCount = builder.methodCount() - m_signalCount;

    // A method per slot. The values go to Roc as they are, so it can refuse
    // the wrong ones; with typed parameters QML would turn "abc" into 0.
    QSet<QByteArray> taken{"send", "destroy", "toString", "deleteLater", "objectName", "objectNameChanged"};
    for (const QString &prop : m_propNames)
        taken << prop.toUtf8() << prop.toUtf8() + "Changed";
    for (const SignalSpec &spec : signalSpecs)
        taken << spec.qmlName;
    if (m_keyed)
        taken << "key" << "keyChanged";
    for (const SlotSpec &slot : types.slotSpecs) {
        if (taken.contains(slot.qmlName)) {
            if (!like)
                qWarning("roc-qt: %s already has a member %s: call that slot with send(\"%s\", ...)", qPrintable(name),
                     slot.qmlName.constData(), slot.tag.constData());
            continue;
        }
        const int count = static_cast<int>(slot.payloads.size());
        const QByteArray params = QList<QByteArray>(count, "QJSValue").join(',');
        builder.addMethod(slot.qmlName + '(' + params + ')').setParameterNames(payloadNames(count, "value"));
        m_slotMethods.append(slot);
    }
    m_methodCount = builder.methodCount();

    for (qsizetype i = 0; i < m_propNames.size(); ++i) {
        QByteArray type;
        QMetaType metaType;
        switch (m_propTypes[i]) {
        case PropType::Bool:
            type = "bool";
            metaType = QMetaType::fromType<bool>();
            break;
        case PropType::Int:
            type = "qlonglong";
            metaType = QMetaType::fromType<qlonglong>();
            break;
        case PropType::Float:
            type = "double";
            metaType = QMetaType::fromType<double>();
            break;
        case PropType::String:
            type = "QString";
            metaType = QMetaType::fromType<QString>();
            break;
        case PropType::Model:
            type = "QObject*";
            metaType = QMetaType::fromType<QObject *>();
            {
                const RowSpec row = rowSpecOf(name, props, fields[i], example, types);
                m_propModels[i] = new RocListModel(row.typeName, this);
                if (!row.fields.isEmpty())
                    m_propModels[i]->learn(row.fields);
            }
            break;
        case PropType::Variant:
            type = "QVariant";
            metaType = QMetaType::fromType<QVariant>();
            break;
        case PropType::Object:
            type = "QObject*";
            metaType = QMetaType::fromType<QObject *>();
            break;
        }
        QMetaPropertyBuilder property = builder.addProperty(m_propNames[i].toUtf8(), type, metaType, notifiers[i]);
        property.setReadable(true);
        property.setWritable(!m_writeSlots[i].isEmpty());
        property.setScriptable(true);
        property.setStored(false);
        property.setDesignable(false);
    }
    if (m_keyed) {
        if (m_propNames.contains("key") && !like)
            qCritical("roc-qt: %s has a prop key, and QML may make its objects (creatable_in_qml), which have a key "
                      "of their own: give the prop another name", qPrintable(name));
        QMetaPropertyBuilder property = builder.addProperty("key", "QString", QMetaType::fromType<QString>(), m_keySignal);
        property.setReadable(true);
        property.setWritable(true);
        property.setScriptable(true);
        property.setStored(false);
        property.setDesignable(false);
    }

    m_meta = like ? like->m_meta
                  : std::shared_ptr<const QMetaObject>(builder.toMetaObject(), [](const QMetaObject *meta) {
                        std::free(const_cast<QMetaObject *>(meta));
                    });

    for (qsizetype i = 0; i < fields.size(); ++i) {
        size_t pos = fields[i].value;
        store(static_cast<int>(i), props, pos);
    }
}

RocObject::RocObject(const RocObject &like, const qtvalue::Nodes &props, SendFn send, QObject *parent)
    : RocObject(like.m_name, props, qtvalue::Nodes(), like.m_signalSpecs, like.m_writeSpecs, like.m_types, std::move(send),
                parent, &like)
{
}

RocObject::~RocObject()
{
    for (const Ref &ref : std::as_const(m_propRefs))
        if (!ref.name.isEmpty())
            referrers().remove(keyOf(ref), this);
}

void *RocObject::qt_metacast(const char *className)
{
    if (className && std::strcmp(className, m_meta->className()) == 0)
        return this;
    return QObject::qt_metacast(className);
}

bool RocObject::sameShape(const qtvalue::Nodes &props, const qtvalue::Nodes &example,
                          const QList<SignalSpec> &signalSpecs,
                          const QList<WriteSpec> &writeSpecs, const ObjectTypes &types) const
{
    const QList<FieldSpan> fields = fieldsOf(props);
    if (fields.size() != m_propNames.size() || signalSpecs.size() != m_signalSpecs.size() ||
        writeSpecs.size() != m_writeSpecs.size() || types.slotSpecs != m_types.slotSpecs)
        return false;
    for (qsizetype i = 0; i < writeSpecs.size(); ++i) {
        if (writeSpecs[i].prop != m_writeSpecs[i].prop || writeSpecs[i].slot != m_writeSpecs[i].slot)
            return false;
    }
    for (qsizetype i = 0; i < fields.size(); ++i) {
        if (fields[i].name != m_propNames[i] || propTypeOf(props, fields[i].value, fields[i].name, types) != m_propTypes[i])
            return false;
        // A list's row type is fixed once learned: changed row fields need a
        // new model, and the QML using the type must load again.
        if (const RocListModel *model = m_propModels[i]) {
            const RowSpec row = rowSpecOf(m_name, props, fields[i], example, types);
            if (row.typeName != model->rowTypeName()
                || (!row.fields.isEmpty() && (!model->rowType() || model->rowType()->fields() != row.fields)))
                return false;
        }
    }
    for (qsizetype i = 0; i < signalSpecs.size(); ++i) {
        if (signalSpecs[i].tag != m_signalSpecs[i].tag || signalSpecs[i].payloads != m_signalSpecs[i].payloads)
            return false;
    }
    return true;
}

void RocObject::store(int index, const qtvalue::Nodes &nodes, size_t &pos)
{
    if (RocListModel *model = m_propModels[index]) {
        model->update(nodes, pos);
    } else if (m_propTypes[index] == PropType::Object) {
        const QtNode &named = nodes[someObject(nodes, pos)];
        pos = qtvalue::skip(nodes, pos);
        const Ref ref = qtvalue::kind(named) == qtvalue::Object ? Ref{roc::strToQString(qtvalue::text(named)), qtvalue::number(named)} : Ref();
        refer(index, ref);
        m_propValues[index] = ref.name.isEmpty() ? QVariant() : QVariant(keyOf(ref));
    } else {
        const size_t at = pos;
        qtvalue::clearSawObject();
        m_propValues[index] = qtvalue::read(nodes, pos);
        m_propPacked[index].clear();
        if (qtvalue::sawObject()) {
            qtvalue::Packer packer(m_propPacked[index]);
            size_t from = at;
            packer.value(nodes, from, false);
        }
    }
}

void RocObject::notify(int localSignal, void **args)
{
    QMetaObject::activate(this, m_meta.get(), localSignal, args);
}

void RocObject::applyChanges(const qtvalue::Nodes &changes)
{
    QList<int> changed;
    size_t pos = 0;
    while (pos < changes.count) {
        const QtNode &field = changes[pos++];
        const int index = static_cast<int>(qtvalue::number(field));
        if (qtvalue::kind(field) != qtvalue::PropAt || index < 0 || index >= m_propNames.size()) {
            qWarning("roc-qt: %s: malformed prop change", qPrintable(m_name));
            return;
        }
        store(index, changes, pos);
        if (!m_propModels[index])
            changed.append(index);
    }
    notifyProps(changed);
}

void RocObject::takeProps(const qtvalue::Nodes &props)
{
    QList<int> changed;
    const QList<FieldSpan> fields = fieldsOf(props);
    for (qsizetype i = 0; i < fields.size() && i < m_propNames.size(); ++i) {
        const QVariant before = m_propValues[i];
        size_t pos = fields[i].value;
        store(static_cast<int>(i), props, pos);
        if (!m_propModels[i] && m_propValues[i] != before)
            changed.append(static_cast<int>(i));
    }
    notifyProps(changed);
}

void RocObject::notifyProps(QList<int> changed)
{
    // A write Roc rejected or changed: QML still shows what it wrote, so tell
    // its bindings to read the prop again.
    if (m_writing >= 0 && !changed.contains(m_writing) && m_propValues[m_writing] != m_written)
        changed.append(m_writing);
    m_writing = -1;
    // Notify after all fields are stored, so a handler sees a consistent object.
    for (int i : changed) {
        void *args[] = {nullptr};
        notify(i, args); // notifier i is local signal i
    }
}

void RocObject::resetProps(const qtvalue::Nodes &props)
{
    const QList<FieldSpan> fields = fieldsOf(props);
    for (qsizetype i = 0; i < fields.size() && i < m_propNames.size(); ++i) {
        size_t pos = fields[i].value;
        store(static_cast<int>(i), props, pos);
    }
    for (qsizetype i = 0; i < m_propNames.size(); ++i) {
        if (!m_propModels[i]) {
            void *args[] = {nullptr};
            notify(static_cast<int>(i), args);
        }
    }
}

void RocObject::emitRocSignals(const qtvalue::Nodes &nodes, size_t pos)
{
    while (pos < nodes.count) {
        QByteArray tag;
        QVariantList payloads;
        if (qtvalue::readTag(nodes, pos, tag, payloads))
            emitRocSignal(tag, payloads);
    }
}

void RocObject::emitRocSignal(const QByteArray &tag, const QVariantList &payloads)
{
    const auto found = m_signalByTag.constFind(tag);
    if (found == m_signalByTag.constEnd()) {
        QString name = QString::fromUtf8(tag);
        QVariant payload = payloads.isEmpty() ? QVariant() : payloads.size() == 1 ? payloads.first() : QVariant(payloads);
        void *args[] = {nullptr, &name, &payload};
        notify(m_rocSignal, args);
        return;
    }
    QVariantList values = payloads;
    std::vector<void *> args{nullptr};
    for (QVariant &value : values)
        args.push_back(&value);
    notify(found.value(), args.data());
}

// QML assigned writable prop `index`: send `slot(value)` to Roc. The call is
// synchronous, so `applyChanges` has run by the time this returns, unless Roc
// was busy and the message got queued.
void RocObject::write(int index, void *value)
{
    QVariant written;
    switch (m_propTypes.at(index)) {
    case PropType::Bool:
        written = *reinterpret_cast<bool *>(value);
        break;
    case PropType::Int:
        written = *reinterpret_cast<qlonglong *>(value);
        break;
    case PropType::Float:
        written = *reinterpret_cast<double *>(value);
        break;
    case PropType::String:
        written = *reinterpret_cast<QString *>(value);
        break;
    case PropType::Variant:
        written = *reinterpret_cast<QVariant *>(value);
        break;
    case PropType::Object:
        written = QVariant::fromValue(*reinterpret_cast<QObject **>(value));
        break;
    case PropType::Model:
        return;
    }
    qtvalue::Builder message;
    message.tag(m_writeSlots.at(index), 1);
    message.value(written);
    m_writing = index;
    m_written = written;
    m_send(message.finish());
    if (m_held && m_propTypes.at(index) != PropType::Object)
        m_propValues[index] = written;
    m_writing = -1;
}

// QML sets the key once, before the object is complete; Roc's objects have none.
void RocObject::writeKey(const QString &key)
{
    if (!m_keyLocked) {
        m_key = key;
        return;
    }
    if (key != m_key)
        qmlWarning(this) << "the key of a " << m_name << " is set once, in its declaration: it stays "
                         << (m_key.isEmpty() ? QStringLiteral("empty") : '"' + m_key + '"') << ", not \"" << key << '"';
}

int RocObject::qt_metacall(QMetaObject::Call call, int id, void **argv)
{
    id = QObject::qt_metacall(call, id, argv);
    if (id < 0)
        return id;

    const int propCount = static_cast<int>(m_propNames.size());
    // `key` comes after the props.
    const int allProps = propCount + (m_keyed ? 1 : 0);
    switch (call) {
    case QMetaObject::InvokeMetaMethod:
        if (id < m_signalCount) {
            notify(id, argv);
        } else if (id < m_methodCount) {
            qtvalue::Builder message;
            const int overload = id - m_signalCount;
            if (overload >= m_sendCount) {
                const SlotSpec &slot = m_slotMethods[overload - m_sendCount];
                const int count = static_cast<int>(slot.payloads.size());
                message.tag(QString::fromUtf8(slot.tag), count);
                for (int i = 0; i < count; ++i)
                    message.value(*reinterpret_cast<QJSValue *>(argv[1 + i]));
            } else if (overload == 0) {
                message.value(*reinterpret_cast<QJSValue *>(argv[1]));
            } else {
                message.tag(*reinterpret_cast<QString *>(argv[1]), overload);
                for (int i = 0; i < overload; ++i)
                    message.value(*reinterpret_cast<QJSValue *>(argv[2 + i]));
            }
            m_send(message.finish());
        }
        id -= m_methodCount;
        break;
    case QMetaObject::RegisterMethodArgumentMetaType: {
        auto *type = reinterpret_cast<QMetaType *>(argv[0]);
        const int arg = *reinterpret_cast<int *>(argv[1]);
        if (id < m_signalCount)
            *type = id == m_rocSignal && arg == 0 ? QMetaType::fromType<QString>() : QMetaType::fromType<QVariant>();
        else if (id < m_methodCount)
            *type = id > m_signalCount && id < m_signalCount + m_sendCount && arg == 0 ? QMetaType::fromType<QString>() : QMetaType::fromType<QJSValue>();
        id -= m_methodCount;
        break;
    }
    case QMetaObject::ReadProperty:
        if (id < propCount) {
            const QVariant &value = m_propValues.at(id);
            switch (m_propTypes.at(id)) {
            case PropType::Bool:
                *reinterpret_cast<bool *>(argv[0]) = value.toBool();
                break;
            case PropType::Int:
                *reinterpret_cast<qlonglong *>(argv[0]) = value.toLongLong();
                break;
            case PropType::Float:
                *reinterpret_cast<double *>(argv[0]) = value.toDouble();
                break;
            case PropType::String:
                *reinterpret_cast<QString *>(argv[0]) = value.toString();
                break;
            case PropType::Model:
                *reinterpret_cast<QObject **>(argv[0]) = m_propModels.at(id);
                break;
            case PropType::Variant:
                *reinterpret_cast<QVariant *>(argv[0]) =
                    m_propPacked.at(id).isEmpty() ? value : qtvalue::unpack(m_propPacked.at(id));
                break;
            case PropType::Object: {
                const Ref &ref = m_propRefs.at(id);
                *reinterpret_cast<QObject **>(argv[0]) = ref.name.isEmpty() ? nullptr : qtvalue::resolveObject(ref.name, ref.id);
                break;
            }
            }
        } else if (id < allProps) {
            *reinterpret_cast<QString *>(argv[0]) = m_key;
        }
        id -= allProps;
        break;
    case QMetaObject::WriteProperty:
        if (id < propCount && !m_writeSlots.at(id).isEmpty())
            write(id, argv[0]);
        else if (id == propCount && id < allProps)
            writeKey(*reinterpret_cast<QString *>(argv[0]));
        id -= allProps;
        break;
    case QMetaObject::ResetProperty:
    case QMetaObject::BindableProperty:
    case QMetaObject::RegisterPropertyMetaType:
        id -= allProps;
        break;
    default:
        break;
    }
    return id;
}
