#include "todomodel.h"

int TodoModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_items.size());
}

QVariant TodoModel::data(const QModelIndex &index, int role) const
{
    if (!checkIndex(index, CheckIndexOption::IndexIsValid | CheckIndexOption::ParentIsInvalid))
        return {};

    if (role == TodoRole)
        return QVariant::fromValue(m_items.at(index.row()));

    return {};
}

QHash<int, QByteArray> TodoModel::roleNames() const
{
    return { { TodoRole, "todo" } };
}

void TodoModel::append(Todo *todo)
{
    const int row = int(m_items.size());
    beginInsertRows({}, row, row);
    m_items.append(todo);
    endInsertRows();
    emit countChanged();
}

bool TodoModel::remove(Todo *todo)
{
    const int row = int(m_items.indexOf(todo));
    if (row < 0)
        return false;

    beginRemoveRows({}, row, row);
    m_items.removeAt(row);
    endRemoveRows();
    emit countChanged();
    return true;
}
