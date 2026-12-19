#pragma once

#include <QAbstractListModel>
#include <QList>
#include <QtQml/qqmlregistration.h>
#include "todo.h"

class TodoModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Owned by MainViewModel")

    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles { TodoRole = Qt::UserRole + 1 };

    using QAbstractListModel::QAbstractListModel;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_items.size()); }
    const QList<Todo *> &items() const { return m_items; }

    void append(Todo *todo);
    bool remove(Todo *todo);

signals:
    void countChanged();

private:
    QList<Todo *> m_items;   // not owned; MainViewModel is the parent of each Todo
};
