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
        return row.value;
    const int field = role - FirstFieldRole;
    if (field >= 0 && field < row.fields.size())
        return row.fields[field];
    return {};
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
    return row >= 0 && row < m_rows.size() ? m_rows[row].value : QVariant();
}

QVariantList RocListModel::toList() const
{
    QVariantList out;
    out.reserve(m_rows.size());
    for (const Row &row : m_rows)
        out.append(row.value);
    return out;
}

void RocListModel::learn(const RowFields &fields)
{
    m_rowType = RowType::get(m_rowTypeName, fields);
}

RocListModel::Row RocListModel::makeRow(const qtvalue::Nodes &nodes, size_t begin, size_t, quint64 hash) const
{
    Row row;
    row.hash = hash;
    size_t pos = begin;
    if (m_rowType && nodes[begin].kind == qtvalue::Record) {
        // Roc records always encode every field in the same order, so the row
        // type's fields name these values.
        row.fields.reserve(m_rowType->fields().size());
        ++pos;
        while (pos < nodes.count && nodes[pos].kind == qtvalue::Field) {
            row.fields.append(qtvalue::read(nodes, ++pos));
        }
        row.value = m_rowType->make(row.fields);
    } else {
        row.value = qtvalue::read(nodes, pos);
    }
    return row;
}

std::vector<RocListModel::Span> RocListModel::rowsAt(const qtvalue::Nodes &nodes, size_t &pos)
{
    std::vector<Span> rows;
    size_t p = pos + 1;
    while (p < nodes.count && nodes[p].kind != qtvalue::End) {
        const size_t end = qtvalue::skip(nodes, p);
        rows.push_back({p, end, qtvalue::hash(nodes, p, end)});
        p = end;
    }
    pos = p + 1;
    return rows;
}

void RocListModel::update(const qtvalue::Nodes &nodes, size_t &pos)
{
    if (pos < nodes.count && nodes[pos].kind == qtvalue::Splice) {
        splice(nodes, pos);
        return;
    }
    if (pos < nodes.count && nodes[pos].kind == qtvalue::Move) {
        move(nodes, pos);
        return;
    }
    if (pos >= nodes.count || nodes[pos].kind != qtvalue::List) {
        qWarning("roc-qt: list prop isn't a list");
        pos = qtvalue::skip(nodes, pos);
        return;
    }

    const size_t listStart = pos;
    const std::vector<Span> spans = rowsAt(nodes, pos);

    const int oldCount = count();
    const int newCount = static_cast<int>(spans.size());

    // The first rows settle what the row type is; type information made for
    // another version of the app may have had it wrong.
    const auto fields = oldCount == 0 ? RowType::fieldsAt(nodes, listStart) : std::nullopt;
    if (fields && (!m_rowType || m_rowType->fields() != *fields)) {
        learn(*fields);
        // The roles change: views must re-read roleNames, which a reset makes
        // them do.
        beginResetModel();
        m_rows.clear();
        for (const Span &s : spans)
            m_rows.append(makeRow(nodes, s.begin, s.end, s.hash));
        endResetModel();
        if (oldCount != newCount)
            Q_EMIT countChanged();
        Q_EMIT valuesChanged();
        return;
    }

    int prefix = 0;
    while (prefix < oldCount && prefix < newCount && m_rows[prefix].hash == spans[prefix].hash)
        ++prefix;
    int suffix = 0;
    while (suffix < oldCount - prefix && suffix < newCount - prefix
           && m_rows[oldCount - 1 - suffix].hash == spans[newCount - 1 - suffix].hash)
        ++suffix;

    replaceRows(prefix, oldCount - prefix - suffix, nodes, spans.data() + prefix, newCount - prefix - suffix);
}

// `Move row`, `Int` the row it becomes.
void RocListModel::move(const qtvalue::Nodes &nodes, size_t &pos)
{
    const qint64 from = nodes[pos].int_field;
    const qint64 to = pos + 1 < nodes.count && nodes[pos + 1].kind == qtvalue::Int ? nodes[pos + 1].int_field : -1;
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
    const qint64 first = nodes[pos].int_field;
    const qint64 removed = pos + 1 < nodes.count && nodes[pos + 1].kind == qtvalue::Int ? nodes[pos + 1].int_field : -1;
    pos += 2;
    if (first < 0 || removed < 0 || first + removed > count() || pos >= nodes.count || nodes[pos].kind != qtvalue::List) {
        // What follows can't be trusted either.
        qWarning("roc-qt: a change to the rows of a list doesn't fit the list");
        pos = nodes.count;
        return;
    }
    if (count() == 0) {
        update(nodes, pos); // the first rows, which settle the row type
        return;
    }
    const std::vector<Span> rows = rowsAt(nodes, pos);
    replaceRows(static_cast<int>(first), static_cast<int>(removed), nodes, rows.data(), static_cast<int>(rows.size()));
}

void RocListModel::replaceRows(int first, int removed, const qtvalue::Nodes &nodes, const Span *rows, int added)
{
    const int common = qMin(removed, added);
    for (int i = 0; i < common; ++i)
        m_rows[first + i] = makeRow(nodes, rows[i].begin, rows[i].end, rows[i].hash);
    if (common > 0)
        Q_EMIT dataChanged(index(first), index(first + common - 1));

    if (added > removed) {
        const int from = first + common;
        const int last = first + added - 1;
        beginInsertRows(QModelIndex(), from, last);
        m_rows.insert(from, added - common, Row());
        for (int i = common; i < added; ++i)
            m_rows[first + i] = makeRow(nodes, rows[i].begin, rows[i].end, rows[i].hash);
        endInsertRows();
    } else if (removed > added) {
        const int from = first + common;
        beginRemoveRows(QModelIndex(), from, first + removed - 1);
        m_rows.remove(from, removed - common);
        endRemoveRows();
    }

    if (removed != added)
        Q_EMIT countChanged();
    if (removed > 0 || added > 0)
        Q_EMIT valuesChanged();
}
