#include "RocListModel.h"

#include <cstring>
#include <vector>

namespace {
constexpr int ModelDataRole = Qt::UserRole;
constexpr int FirstFieldRole = Qt::UserRole + 1;
} // namespace

RocListModel::RocListModel(const QByteArray &rowTypeName, QObject *parent)
    : QAbstractListModel(parent), m_rowTypeName(rowTypeName)
{
}

int RocListModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : count();
}

QVariant RocListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const Row &row = m_rows[index.row()];
    if (role == ModelDataRole || role == Qt::DisplayRole)
        return valueOf(row);
    // One field, read from the row's bytes: a view asks for the roles its
    // delegate uses, once for each row it shows.
    return m_rowType ? qtvalue::packedField(row.packed, role - FirstFieldRole) : QVariant();
}

const QVariant &RocListModel::valueOf(const Row &row) const
{
    if (!row.value.isValid()) {
        if (m_rowType && qtvalue::isPackedRow(row.packed))
            // Roc records always encode every field in the same order, so the
            // row type's fields name these values.
            row.value = m_rowType->make(qtvalue::packedFields(row.packed));
        else
            row.value = qtvalue::unpack(row.packed);
    }
    return row.value;
}

QHash<int, QByteArray> RocListModel::roleNames() const
{
    QHash<int, QByteArray> names{{ModelDataRole, "modelData"}};
    for (qsizetype i = 0; m_rowType && i < m_rowType->fields().size(); ++i)
        names.insert(FirstFieldRole + static_cast<int>(i), m_rowType->fields()[i].name);
    return names;
}

QVariant RocListModel::get(int row) const
{
    return row >= 0 && row < m_rows.size() ? valueOf(m_rows[row]) : QVariant();
}

QVariantList RocListModel::toList() const
{
    QVariantList out;
    out.reserve(m_rows.size());
    for (const Row &row : m_rows)
        out.append(valueOf(row));
    return out;
}

void RocListModel::learn(const RowFields &fields)
{
    m_rowType = RowType::get(m_rowTypeName, fields);
}

RocListModel::Packed RocListModel::rowsAt(const qtvalue::Nodes &nodes, size_t &pos) const
{
    Packed rows;
    size_t p = pos + 1;
    {
        // A guess that is right for rows of a few short fields; the block
        // grows if it was not.
        rows.bytes.reserve(static_cast<qsizetype>(nodes.count - pos) * 8);
        qtvalue::Packer packer(rows.bytes);
        while (p < nodes.count && qtvalue::kind(nodes[p]) != qtvalue::End) {
            packer.value(nodes, p, m_rowType != nullptr);
            rows.ends.push_back(packer.size());
        }
    }
    pos = p + 1;
    return rows;
}

void RocListModel::update(const qtvalue::Nodes &nodes, size_t &pos)
{
    if (pos < nodes.count && qtvalue::kind(nodes[pos]) == qtvalue::Splice) {
        splice(nodes, pos);
        return;
    }
    if (pos < nodes.count && qtvalue::kind(nodes[pos]) == qtvalue::Move) {
        move(nodes, pos);
        return;
    }
    if (pos >= nodes.count || !qtvalue::isListStart(nodes[pos])) {
        qWarning("roc-qt: list prop isn't a list");
        pos = qtvalue::skip(nodes, pos);
        return;
    }

    const int oldCount = count();

    // The first rows settle what the row type is; type information made for
    // another version of the app may have had it wrong.
    const auto fields = oldCount == 0 ? RowType::fieldsAt(nodes, pos) : std::nullopt;
    const bool newRoles = fields && (!m_rowType || m_rowType->fields() != *fields);
    if (newRoles)
        learn(*fields);

    const Packed rows = rowsAt(nodes, pos);
    const int newCount = rows.count();

    if (newRoles) {
        // The roles change: views must re-read roleNames, which a reset makes
        // them do.
        beginResetModel();
        m_rows.clear();
        m_rows.reserve(newCount);
        for (int i = 0; i < newCount; ++i)
            m_rows.append(Row{rows.row(i).toByteArray(), {}});
        endResetModel();
        if (oldCount != newCount)
            Q_EMIT countChanged();
        Q_EMIT valuesChanged();
        return;
    }

    int prefix = 0;
    while (prefix < oldCount && prefix < newCount && m_rows[prefix].packed == rows.row(prefix))
        ++prefix;
    int suffix = 0;
    while (suffix < oldCount - prefix && suffix < newCount - prefix
           && m_rows[oldCount - 1 - suffix].packed == rows.row(newCount - 1 - suffix))
        ++suffix;

    replaceRows(prefix, oldCount - prefix - suffix, rows, prefix, newCount - prefix - suffix);
}

// `Move row`, `Int` the row it becomes.
void RocListModel::move(const qtvalue::Nodes &nodes, size_t &pos)
{
    const qint64 from = qtvalue::number(nodes[pos]);
    const qint64 to = pos + 1 < nodes.count && qtvalue::kind(nodes[pos + 1]) == qtvalue::Int ? qtvalue::number(nodes[pos + 1]) : -1;
    pos += 2;
    if (from < 0 || to < 0 || from >= count() || to >= count()) {
        qWarning("roc-qt: a move of a row doesn't fit the list");
        pos = nodes.count;
        return;
    }
    if (from == to)
        return;
    // Qt names the row the moved one ends up in front of, counted before the move.
    if (!beginMoveRows(QModelIndex(), static_cast<int>(from), static_cast<int>(from), QModelIndex(),
                       static_cast<int>(to > from ? to + 1 : to)))
        return;
    moveRow(from, to);
    endMoveRows();
    Q_EMIT valuesChanged();
}

// QList::move turns the rows between the two places around one by one
// (std::rotate), which is several times the work: the bytes of the rows in
// between are shifted by one row instead, and the row's own put in the gap.
void RocListModel::moveRow(qsizetype from, qsizetype to)
{
    static_assert(QTypeInfo<Row>::isRelocatable);
    Row *rows = m_rows.data();
    alignas(Row) char moved[sizeof(Row)];
    memcpy(moved, static_cast<const void *>(rows + from), sizeof(Row));
    if (from < to)
        memmove(static_cast<void *>(rows + from), static_cast<const void *>(rows + from + 1), (to - from) * sizeof(Row));
    else
        memmove(static_cast<void *>(rows + to + 1), static_cast<const void *>(rows + to), (from - to) * sizeof(Row));
    memcpy(static_cast<void *>(rows + to), moved, sizeof(Row));
}

// `Splice first`, `Int removed`, `List row... End`.
void RocListModel::splice(const qtvalue::Nodes &nodes, size_t &pos)
{
    const qint64 first = qtvalue::number(nodes[pos]);
    const qint64 removed = pos + 1 < nodes.count && qtvalue::kind(nodes[pos + 1]) == qtvalue::Int ? qtvalue::number(nodes[pos + 1]) : -1;
    pos += 2;
    if (first < 0 || removed < 0 || first + removed > count() || pos >= nodes.count || !qtvalue::isListStart(nodes[pos])) {
        // What follows can't be trusted either.
        qWarning("roc-qt: a change to the rows of a list doesn't fit the list");
        pos = nodes.count;
        return;
    }
    if (count() == 0) {
        update(nodes, pos); // the first rows, which settle the row type
        return;
    }
    const Packed rows = rowsAt(nodes, pos);
    replaceRows(static_cast<int>(first), static_cast<int>(removed), rows, 0, rows.count());
}

void RocListModel::replaceRows(int first, int removed, const Packed &rows, int from, int added)
{
    const int common = qMin(removed, added);
    for (int i = 0; i < common; ++i) {
        // Into the block the row has, if the new bytes fit.
        Row &row = m_rows[first + i];
        row.packed.assign(rows.row(from + i));
        row.value.clear();
    }
    if (common > 0)
        Q_EMIT dataChanged(index(first), index(first + common - 1));

    if (added > removed) {
        const int at = first + common;
        const int last = first + added - 1;
        beginInsertRows(QModelIndex(), at, last);
        m_rows.insert(at, added - common, Row());
        for (int i = common; i < added; ++i)
            m_rows[first + i].packed = rows.row(from + i).toByteArray();
        endInsertRows();
    } else if (removed > added) {
        const int at = first + common;
        beginRemoveRows(QModelIndex(), at, first + removed - 1);
        m_rows.remove(at, removed - common);
        endRemoveRows();
    }

    if (removed != added)
        Q_EMIT countChanged();
    if (removed > 0 || added > 0)
        Q_EMIT valuesChanged();
}
