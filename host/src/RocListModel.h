// A `List(...)` prop as a native QAbstractListModel, so ListView / Repeater
// bind to it directly and only changed rows are touched.
//
// - rows of records: one role per field (`title`, `done`), plus `modelData`
//   (the whole row, as a typed value; see RowType.h)
// - rows of anything else: `modelData`
// - `count` and `get(i)` for JS
//
// Roc sends the rows that changed, as splices (platform/QtValue.roc,
// `splices`): the model takes those rows and emits dataChanged /
// rowsInserted / rowsRemoved for them, so the delegates of the other rows and
// the view's position stay. A `QtList` (platform/QtList.roc) also sends a row
// that moved as a move: rowsMoved, and the row keeps its delegate. A whole list
// comes at the start, after a hot reload, and when a `QtList` sends all its
// rows: the model then keeps the unchanged rows in front and at the end, and
// replaces the rows in between.
//
// A row is not made a Qt value when it arrives. The model copies it out of
// Roc's nodes into bytes of its own (qtvalue::pack) and converts what QML
// asks for, when it asks: a view reads the rows it shows, so of a long list
// that changed only those are converted. A role is read straight from the
// bytes; the whole row (`modelData`, `get`, `values`) is made once and kept
// until the row changes. The bytes hold no pointer into Roc's memory, so
// nothing here needs care when the app's DLL is unloaded for a hot reload.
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
    QByteArray packed;      // the row as Roc sent it (qtvalue::pack)
    mutable QVariant value; // the whole row for QML, once it was asked for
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

    // Rows as they come out of Roc's nodes: packed one after another in one
    // block, so that taking 10,000 rows is not 10,000 blocks to ask for.
    struct Packed
    {
        QByteArray bytes;
        std::vector<qsizetype> ends; // where each row ends in `bytes`

        int count() const { return static_cast<int>(ends.size()); }
        QByteArrayView row(int i) const
        {
            const qsizetype begin = i == 0 ? 0 : ends[i - 1];
            return QByteArrayView(bytes.constData() + begin, ends[i] - begin);
        }
    };

    const QVariant &valueOf(const Row &row) const;
    // The rows of the list at `pos`; `pos` moves past it.
    Packed rowsAt(const qtvalue::Nodes &nodes, size_t &pos) const;
    void splice(const qtvalue::Nodes &nodes, size_t &pos);
    void move(const qtvalue::Nodes &nodes, size_t &pos);
    // Row `from` becomes row `to`; the rows between them make room.
    void moveRow(qsizetype from, qsizetype to);
    // `removed` rows from `first` on make way for the `added` rows from
    // row `from` of `rows` on.
    void replaceRows(int first, int removed, const Packed &rows, int from, int added);

    const QByteArray m_rowTypeName;
    const RowType *m_rowType = nullptr; // its fields are the roles
    QList<Row> m_rows;
};
