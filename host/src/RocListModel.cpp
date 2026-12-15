#include "RocListModel.h"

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

void RocListModel::update(const qtvalue::Nodes &nodes, size_t &pos)
{
    if (pos >= nodes.count || nodes[pos].kind != qtvalue::List) {
        qWarning("roc-qt: list prop isn't a list");
        pos = qtvalue::skip(nodes, pos);
        return;
    }

    const size_t listStart = pos;
    struct Span
    {
        size_t begin, end;
        quint64 hash;
    };
    std::vector<Span> spans;
    size_t p = pos + 1;
    while (p < nodes.count && nodes[p].kind != qtvalue::End) {
        const size_t end = qtvalue::skip(nodes, p);
        spans.push_back({p, end, qtvalue::hash(nodes, p, end)});
        p = end;
    }
    pos = p + 1;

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

    const int oldMiddle = oldCount - prefix - suffix;
    const int newMiddle = newCount - prefix - suffix;
    const int common = qMin(oldMiddle, newMiddle);

    for (int i = 0; i < common; ++i) {
        const Span &s = spans[prefix + i];
        m_rows[prefix + i] = makeRow(nodes, s.begin, s.end, s.hash);
    }
    if (common > 0)
        Q_EMIT dataChanged(index(prefix), index(prefix + common - 1));

    if (newMiddle > oldMiddle) {
        const int first = prefix + common;
        const int last = prefix + newMiddle - 1;
        beginInsertRows(QModelIndex(), first, last);
        for (int i = first; i <= last; ++i)
            m_rows.insert(i, makeRow(nodes, spans[i].begin, spans[i].end, spans[i].hash));
        endInsertRows();
    } else if (oldMiddle > newMiddle) {
        const int first = prefix + common;
        const int last = prefix + oldMiddle - 1;
        beginRemoveRows(QModelIndex(), first, last);
        m_rows.remove(first, last - first + 1);
        endRemoveRows();
    }

    if (oldCount != newCount)
        Q_EMIT countChanged();
    if (oldMiddle > 0 || newMiddle > 0)
        Q_EMIT valuesChanged();
}
