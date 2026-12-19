// One Roc object as a QObject with a metaobject built at runtime:
//
// - one Q_PROPERTY per top-level field of the object's public props, with a
//   `<field>Changed()` NOTIFY signal, typed from the field's initial value:
//     Bool -> bool, integers -> qlonglong, floats -> double, Str -> QString,
//     List -> RocListModel* (a native list model), anything else -> QVariant
//     (records as JS objects, tags as strings / `{ Tag: payload }`)
// - one signal per tag of the object's signal type, from the app's types
//   (`CounterAtZero` -> `counterAtZero()`, `Saved({...})` -> `saved(payload)`),
//   plus `rocSignal(name, payload)` for any other tag
// - `send(message)`, `send(tag, payload)`, `send(tag, p1, p2)`: JS values
//   walked straight into Roc nodes
// - a method per slot, if the slot union is known (TypeInfo.h): `toggle(id)`
//   is `send("Toggle", id)`
// - a prop `draft` with a slot `SetDraft` of the same type is writable (or one
//   declared with `QtObject.with_writable`): `obj.draft = x` runs the slot
//   `SetDraft(x)` synchronously, and the prop becomes whatever
//   Roc made of it
//
// Roc diffs the props itself and sends only changed fields, by index, so
// updating needs no name lookup or comparison here.
#pragma once

#include <QByteArray>
#include <QHash>
#include <QJSValue>
#include <QList>
#include <QObject>
#include <QPair>
#include <QString>
#include <QVariant>

#include <functional>
#include <memory>

#include "QtValue.h"
#include "TypeInfo.h"

class RocListModel;

class RocObject final : public QObject
{
public:
    // Hands a message (Roc nodes, owned by the callee) to the object's slots.
    using SendFn = std::function<void(RocList message)>;

    using Props = QList<QPair<QString, QVariant>>;

    // `example`: props to take the row types of empty lists from; may be empty.
    // `types`: more about the Roc types; may be empty.
    // `like`: an object made from the same arguments, to share the class with:
    // all objects of a group have one metaobject, and so one QML type.
    RocObject(const QString &name, const qtvalue::Nodes &props, const qtvalue::Nodes &example,
              const QList<SignalSpec> &signalSpecs,
              const QList<WriteSpec> &writeSpecs, const ObjectTypes &types, SendFn send, QObject *parent = nullptr,
              const RocObject *like = nullptr);
    ~RocObject() override;

    const QMetaObject *metaObject() const override { return m_meta.get(); }
    std::shared_ptr<const QMetaObject> sharedMetaObject() const { return m_meta; }
    void *qt_metacast(const char *className) override;
    int qt_metacall(QMetaObject::Call call, int id, void **argv) override;

    const QString &name() const { return m_name; }
    QStringList propNames() const { return m_propNames; }
    // The model of a list prop, else null.
    const RocListModel *model(const QString &prop) const { return m_propModels.value(m_propNames.indexOf(prop)); }

    // Same props (names and types), signals and writable props: the object can
    // stay as is across a hot reload.
    bool sameShape(const qtvalue::Nodes &props, const qtvalue::Nodes &example, const QList<SignalSpec> &signalSpecs,
                   const QList<WriteSpec> &writeSpecs, const ObjectTypes &types) const;

    // The slots QML can call as methods.
    const QList<SlotSpec> &slotMethods() const { return m_slotMethods; }

    // Apply Roc's changes: `Field(index)` nodes, each followed by the new
    // value, or for a list by a change to its rows (RocListModel::update).
    // Emits `<field>Changed()` for each, after storing all.
    void applyChanges(const qtvalue::Nodes &changes);

    // Take over the props that differ from these (an object of a group).
    void takeProps(const qtvalue::Nodes &props);

    // Replace every prop (hot reload with the same shape).
    void resetProps(const qtvalue::Nodes &props);

    // Emit a Roc signal by tag (`CounterAtZero`, `Saved` + payload).
    void emitRocSignal(const QByteArray &tag, const QVariantList &payloads);
    // All the signals in `nodes` from `pos` on.
    void emitRocSignals(const qtvalue::Nodes &nodes, size_t pos);

private:
    enum class PropType { Bool, Int, Float, String, Model, Variant };
    static PropType typeOf(uint8_t kind);
    void store(int index, const qtvalue::Nodes &nodes, size_t &pos);
    void notify(int localSignal, void **args);
    void notifyProps(QList<int> changed);
    void write(int index, void *value);

    QString m_name;
    SendFn m_send;
    std::shared_ptr<const QMetaObject> m_meta;

    QStringList m_propNames;
    QList<PropType> m_propTypes;
    QList<QVariant> m_propValues;     // non-model props
    QList<RocListModel *> m_propModels; // model props (children), else null
    QStringList m_writeSlots;           // slot per prop, empty if read-only

    // The prop QML is assigning while Roc handles it, and the value written.
    int m_writing = -1;
    QVariant m_written;

    QList<SignalSpec> m_signalSpecs;
    QList<WriteSpec> m_writeSpecs;
    ObjectTypes m_types;
    QList<SlotSpec> m_slotMethods;
    int m_sendCount = 0; // the `send` overloads come before the slot methods
    QHash<QByteArray, int> m_signalByTag; // local signal index
    int m_rocSignal = -1;
    int m_signalCount = 0;
    int m_methodCount = 0;
};
