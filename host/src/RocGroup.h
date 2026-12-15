// A group of Roc objects of one kind (`QtObject.create_many`): one RocObject
// per Roc object, made and deleted as Roc adds and removes them, in a list
// model for QML's views:
//
//   ListView { model: TodoItemModel; delegate: TodoRow {} }
//   // TodoRow.qml
//   required property TodoItem modelData    // modelData.done, modelData.toggle()
//
// Roc sends the props of all of the group's objects when any changed
// (`List (Int id, Record props)... End`); each object takes over what changed.
#pragma once

#include <QAbstractListModel>
#include <QList>
#include <QMetaObject>

#include <functional>
#include <memory>

#include "RocObject.h"

class RocGroup final : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    // Hands a message to one of the objects.
    using SendFn = std::function<void(quint64 id, RocList message)>;

    RocGroup(const QString &name, const qtvalue::Nodes &members, const qtvalue::Nodes &example,
             const QList<SignalSpec> &signalSpecs, const QList<WriteSpec> &writeSpecs, const ObjectTypes &types,
             SendFn send, QObject *parent = nullptr);

    const QString &name() const { return m_name; }
    // "TodoItemModel" for the group `TodoItem`.
    QString modelName() const { return m_name + "Model"; }
    // An object with the shape of all, or null while the group has been empty
    // and there is no example.
    const RocObject *shape() const { return m_shape.get(); }

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    int count() const { return static_cast<int>(m_members.size()); }
    Q_INVOKABLE QObject *get(int row) const;

    bool sameShape(const qtvalue::Nodes &members, const qtvalue::Nodes &example, const QList<SignalSpec> &signalSpecs,
                   const QList<WriteSpec> &writeSpecs, const ObjectTypes &types) const;

    void update(const qtvalue::Nodes &members);
    // `Int id`, then the signals that object sent.
    void emitSignals(const qtvalue::Nodes &nodes);

Q_SIGNALS:
    void countChanged();

private:
    struct Member
    {
        quint64 id;
        RocObject *object; // a child of this
    };
    void learnShape(const qtvalue::Nodes &props);
    RocObject *make(quint64 id, const qtvalue::Nodes &props);
    void registerType();

    QString m_name;
    QList<SignalSpec> m_signalSpecs;
    QList<WriteSpec> m_writeSpecs;
    ObjectTypes m_types;
    SendFn m_send;
    std::unique_ptr<RocObject> m_shape;
    QList<Member> m_members;
};
