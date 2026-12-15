#include "RocListModel.h"

#include <QVariantMap>

#include <vector>

namespace {
constexpr int ModelDataRole = Qt::UserRole;
constexpr int FirstFieldRole = Qt::UserRole + 1;
} // namespace

RocListModel::RocListModel(QObject *parent) : QAbstractListModel(parent) {}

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
    for (qsizetype i = 0; i < m_roles.size(); ++i)
        names.insert(FirstFieldRole + static_cast<int>(i), m_roles[i]);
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

// Roles are the fields of the first record row seen. Roc records always
// encode every field in the same order, so one row describes them all.
bool RocListModel::learnRoles(const qtvalue::Nodes &nodes, size_t rowStart)
{
    if (m_rolesKnown)
        return false;
    m_rolesKnown = true;
    if (nodes[rowStart].kind != qtvalue::Record)
        return false;
    size_t pos = rowStart + 1;
    while (pos < nodes.count && nodes[pos].kind == qtvalue::Field) {
        m_roles.append(roc::strToBytes(nodes[pos].text));
        pos = qtvalue::skip(nodes, pos + 1);
    }
    return !m_roles.isEmpty();
}

bool RocListModel::rolesMatch(const qtvalue::Nodes &nodes, size_t pos) const
{
    if (!m_rolesKnown || pos + 1 >= nodes.count || nodes[pos].kind != qtvalue::List ||
        nodes[pos + 1].kind == qtvalue::End)
        return true;
    size_t p = pos + 1;
    if (nodes[p].kind != qtvalue::Record)
        return m_roles.isEmpty();
    ++p;
    qsizetype i = 0;
    for (; p < nodes.count && nodes[p].kind == qtvalue::Field; ++i) {
        if (i >= m_roles.size() || roc::strToBytes(nodes[p].text) != m_roles[i])
            return false;
        p = qtvalue::skip(nodes, p + 1);
    }
    return i == m_roles.size();
}

RocListModel::Row RocListModel::makeRow(const qtvalue::Nodes &nodes, size_t begin, size_t, quint64 hash) const
{
    Row row;
    row.hash = hash;
    size_t pos = begin;
    if (!m_roles.isEmpty() && nodes[begin].kind == qtvalue::Record) {
        // One pass: each field value is read once, into both the role list
        // and the JS object.
        QVariantMap object;
        row.fields.reserve(m_roles.size());
        ++pos;
        while (pos < nodes.count && nodes[pos].kind == qtvalue::Field) {
            const QString name = roc::strToQString(nodes[pos].text);
            QVariant value = qtvalue::read(nodes, ++pos);
            row.fields.append(value);
            object.insert(name, std::move(value));
        }
        row.value = object;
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

    if (!m_rolesKnown && newCount > 0 && learnRoles(nodes, spans[0].begin)) {
        // The roles change: views must re-read roleNames, which a reset makes
        // them do.
        beginResetModel();
        m_rows.clear();
        for (const Span &s : spans)
            m_rows.append(makeRow(nodes, s.begin, s.end, s.hash));
        endResetModel();
        if (oldCount != newCount)
            Q_EMIT countChanged();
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
}
