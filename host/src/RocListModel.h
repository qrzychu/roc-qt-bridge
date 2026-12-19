// A `List(...)` prop as a native QAbstractListModel, so ListView / Repeater
// bind to it directly and only changed rows are touched.
//
// - rows of records: one role per field (`title`, `done`), plus `modelData`
//   (the whole row, as a typed value; see RowType.h)
// - rows of anything else: `modelData`
// - `count` and `get(i)` for JS
//
// Roc sends the rows that changed, as splices (platform/QtValue.roc,
// `splices`): the model converts those rows and emits dataChanged /
// rowsInserted / rowsRemoved for them, so the delegates of the other rows and
// the view's position stay. A `QtList` (platform/QtList.roc) also sends a row
// that moved as a move: rowsMoved, and the row keeps its delegate. A whole list comes at the start and after a hot
// reload: the model then hashes each row's nodes in place, keeps the unchanged
// rows in front and at the end, and replaces the rows in between.
#pragma once

#include <QAbstractListModel>
#include <QByteArray>
#include <QList>
#include <QVariant>

#include <vector>

#include "QtValue.h"
#include "RowType.h"

struct RocListRow
{
    quint64 hash = 0;
    QVariant value;      // the whole row
    QVariantList fields; // role values, in the row type's order
};
// Its bytes can be moved as they are, as those of its members can. So a row
// that comes, goes or moves shifts the others with one memmove, and a row
// array that grows doesn't move them one by one. Without this Qt moves each
// row on its own, which took most of the time of such a change.
Q_DECLARE_TYPEINFO(RocListRow, Q_RELOCATABLE_TYPE);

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

    // The whole list at `pos` (a List node), or a change to its rows (a Splice
    // or a Move node); `pos` moves past it.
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
    using Row = RocListRow;

    struct Span
    {
        size_t begin, end;
        quint64 hash;
    };
    Row makeRow(const qtvalue::Nodes &nodes, size_t begin, size_t end, quint64 hash) const;
    // The rows of the list at `pos`; `pos` moves past it.
    static std::vector<Span> rowsAt(const qtvalue::Nodes &nodes, size_t &pos);
    void splice(const qtvalue::Nodes &nodes, size_t &pos);
    void move(const qtvalue::Nodes &nodes, size_t &pos);
    // Row `from` becomes row `to`; the rows between them make room.
    void moveRow(qsizetype from, qsizetype to);
    // `removed` rows from `first` on make way for `added` rows.
    void replaceRows(int first, int removed, const qtvalue::Nodes &nodes, const Span *rows, int added);

    const QByteArray m_rowTypeName;
    const RowType *m_rowType = nullptr; // its fields are the roles
    QList<Row> m_rows;
};
