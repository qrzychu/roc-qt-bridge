// A `List(...)` prop as a native QAbstractListModel, so ListView / Repeater
// bind to it directly and only changed rows are touched.
//
// - rows of records: one role per field (`title`, `done`), plus `modelData`
//   (the whole row, as a typed value; see RowType.h)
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
#include "RowType.h"

class RocListModel final : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    // All rows as a JS array, for components that take one (`BarSet.values`).
    Q_PROPERTY(QVariantList values READ toList NOTIFY valuesChanged)

public:
    // `rowTypeName`: what QML calls the type of a record row.
    explicit RocListModel(const QByteArray &rowTypeName, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return static_cast<int>(m_rows.size()); }

    // The whole row (what `modelData` is in a delegate).
    Q_INVOKABLE QVariant get(int row) const;

    // The list value at `pos` (a List node); `pos` moves past it.
    void update(const qtvalue::Nodes &nodes, size_t &pos);

    // Fix the roles and the row type before the first row arrives.
    void learn(const RowFields &fields);

    const QByteArray &rowTypeName() const { return m_rowTypeName; }
    // Null while no row was seen, or if the rows aren't records.
    const RowType *rowType() const { return m_rowType; }

    // The whole list as a QVariantList.
    QVariantList toList() const;

Q_SIGNALS:
    void countChanged();
    void valuesChanged();

private:
    struct Row
    {
        quint64 hash = 0;
        QVariant value;      // the whole row
        QVariantList fields; // role values, in the row type's order
    };

    Row makeRow(const qtvalue::Nodes &nodes, size_t begin, size_t end, quint64 hash) const;

    const QByteArray m_rowTypeName;
    const RowType *m_rowType = nullptr; // its fields are the roles
    QList<Row> m_rows;
};
