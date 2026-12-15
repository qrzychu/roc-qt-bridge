// A `List(...)` prop as a native QAbstractListModel, so ListView / Repeater
// bind to it directly and only changed rows are touched.
//
// - rows of records: one role per field (`title`, `done`), plus `modelData`
//   (the whole row as a JS object)
// - rows of anything else: `modelData`
// - `count` and `get(i)` for JS
//
// Roc sends the whole list when the prop changed (it diffs per prop). The
// model hashes each row's nodes in place, keeps the unchanged prefix and
// suffix, and converts only the rows in between, emitting dataChanged /
// rowsInserted / rowsRemoved for them.
#pragma once

#include <QAbstractListModel>
#include <QByteArray>
#include <QList>
#include <QVariant>

#include "QtValue.h"

class RocListModel final : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    explicit RocListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return static_cast<int>(m_rows.size()); }

    // The row as a JS value (a record row is an object).
    Q_INVOKABLE QVariant get(int row) const;

    // The list value at `pos` (a List node); `pos` moves past it.
    void update(const qtvalue::Nodes &nodes, size_t &pos);

    // Whether the list value at `pos` has rows with the roles already learned
    // (true while unknown, or for an empty list).
    bool rolesMatch(const qtvalue::Nodes &nodes, size_t pos) const;

    // The whole list as a QVariantList.
    QVariantList toList() const;

Q_SIGNALS:
    void countChanged();

private:
    struct Row
    {
        quint64 hash = 0;
        QVariant value;      // the whole row
        QVariantList fields; // role values, in m_roles order
    };

    Row makeRow(const qtvalue::Nodes &nodes, size_t begin, size_t end, quint64 hash) const;
    bool learnRoles(const qtvalue::Nodes &nodes, size_t rowStart);

    QList<QByteArray> m_roles; // record field names; empty until known
    bool m_rolesKnown = false;
    QList<Row> m_rows;
};
