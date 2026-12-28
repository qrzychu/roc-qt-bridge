// A group of Roc objects of one kind (`QtObject.create_many`): one RocObject
// per Roc object, made and deleted as Roc adds and removes them, in a list
// model for QML's views:
//
//   ListView { model: TodoItemModel; delegate: TodoRow {} }
//   // TodoRow.qml
//   required property TodoItem modelData    // modelData.done, modelData.toggle()
//
// Roc says what happened to which object (`apply`). All the objects with all
// their props (`List (Int id, Record props)... End`) come at the start and
// after a hot reload; each object then takes over what changed.
//
// A kind QML may make objects of too (`creatable_in_qml`) is a QML type with a
// factory, and a prop `key`:
//
//   Counter { key: "apples"; step: 2 }
//
// The QML object owns such an object. When QML has made it and set its props
// (`componentComplete`), the group checks the key (none, or one another object
// of the same QML has: an error, and no Roc object), picks an id and sends
// `Made(Member(id, key))`. Roc answers `Created`, or `Kept` with the id of the
// object that has the key (a hot reload made the QML again), and the QObject
// takes that id. What QML wrote or called until then waits, and goes after it.
// The object holds its id with a pin (roc::tokens::hold), as Roc holds one it
// made with a token: when QML destroys it, the pin goes, and the host removes it
// (Host::objectGone). The group never deletes such an object.
#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QList>
#include <QMetaObject>

#include <functional>
#include <memory>
#include <vector>

#include "RocObject.h"
#include "roc_rt.h"

class QmlMadeObject;

class RocGroup final : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    // Hands a message to one of the objects.
    using SendFn = std::function<void(quint64 id, RocList message)>;
    // Hands a message to the group itself (`Made`).
    using PostFn = std::function<void(RocList message)>;

    RocGroup(const QString &name, const qtvalue::Nodes &members, const qtvalue::Nodes &example,
             const QList<SignalSpec> &signalSpecs, const QList<WriteSpec> &writeSpecs, const ObjectTypes &types,
             bool creatable, SendFn send, PostFn post, QObject *parent = nullptr);

    const QString &name() const { return m_name; }
    // "TodoItemModel" for the group `TodoItem`.
    QString modelName() const { return m_name + "Model"; }
    // QML may make objects of the kind too.
    bool creatable() const { return m_creatable; }
    // An object with the shape of all, or null while the group has been empty
    // and there is no example.
    const RocObject *shape() const { return m_shape.get(); }

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int count() const { return static_cast<int>(m_members.size()); }
    Q_INVOKABLE QObject *get(int row) const;
    // The object with this id, or null.
    RocObject *object(quint64 id) const { return m_byId.value(id); }

    bool sameShape(const qtvalue::Nodes &members, const qtvalue::Nodes &example, const QList<SignalSpec> &signalSpecs,
                   const QList<WriteSpec> &writeSpecs, const ObjectTypes &types) const;

    void update(const qtvalue::Nodes &members);
    // One change: `Changed`, `Int id` and the object's changed props as for
    // RocObject::applyChanges; `Created`, `Int id` and its props; `Removed`
    // and `Int id`; or `Kept`, the id the group picked for an object QML made,
    // the id it gets and its props.
    void apply(const qtvalue::Nodes &change);
    // `Int id`, then the signals that object sent.
    void emitSignals(const qtvalue::Nodes &nodes);

    // While set, the pins of objects QML destroys are kept in `pins` instead of
    // going: during a reload that destroys the old QML before it makes the new
    // one, so that the new objects find the old ones' keys in Roc.
    static void keepPins(std::vector<std::shared_ptr<const roc::tokens::Pin>> *pins);

Q_SIGNALS:
    void countChanged();

private:
    friend class QmlMadeObject;
    struct Member
    {
        quint64 id;
        RocObject *object; // a child of this, unless QML made it
        bool qml = false;
    };
    void learnShape(const qtvalue::Nodes &props);
    RocObject *make(quint64 id, const qtvalue::Nodes &props);
    void registerType();
    int rowOf(quint64 id) const;
    void add(quint64 id, const qtvalue::Nodes &props);
    void removeRow(int row);

    // Objects QML makes.
    static void createInto(void *memory, void *userdata);
    void completed(QmlMadeObject *object);
    void ask(QmlMadeObject *object);
    void attach(QmlMadeObject *object, quint64 id, const qtvalue::Nodes &props);
    void fromQml(QmlMadeObject *object, RocList message);
    void gone(QmlMadeObject *object);

    QString m_name;
    QList<SignalSpec> m_signalSpecs;
    QList<WriteSpec> m_writeSpecs;
    ObjectTypes m_types;
    bool m_creatable = false;
    SendFn m_send;
    PostFn m_post;
    // Shared with the QML type, which outlives the group (a hot reload).
    std::shared_ptr<RocObject> m_shape;
    std::vector<qtvalue::OwnedNode> m_shapeProps;
    QList<Member> m_members;
    QHash<quint64, RocObject *> m_byId;
    // Objects QML made that Roc hasn't answered for, by the id the group picked.
    QHash<quint64, QmlMadeObject *> m_asked;
    // Ids of objects QML made and destroyed, until Roc removes them.
    QList<quint64> m_destroyed;
};
