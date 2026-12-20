#pragma once

#include <QObject>
#include <QPointer>
#include <QtQml/qqmlregistration.h>
#include "todo.h"
#include "todomodel.h"

class MainViewModel : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // One per engine, used by its name in QML, as the Roc version's objects are.
    QML_SINGLETON

    Q_PROPERTY(TodoModel *todos    READ todos    CONSTANT)
    Q_PROPERTY(Todo *selected      READ selected WRITE setSelected NOTIFY selectedChanged)
    Q_PROPERTY(int doneCount       READ doneCount    NOTIFY countsChanged)
    Q_PROPERTY(int pendingCount    READ pendingCount NOTIFY countsChanged)

public:
    explicit MainViewModel(QObject *parent = nullptr);

    TodoModel *todos() const { return m_todos; }

    Todo *selected() const { return m_selected; }
    void setSelected(Todo *todo);

    int doneCount() const { return m_doneCount; }
    int pendingCount() const { return m_todos->count() - m_doneCount; }

    Q_INVOKABLE void addTodo(const QString &title);
    Q_INVOKABLE void removeTodo(Todo *todo);

signals:
    void selectedChanged();
    void countsChanged();

private:
    void updateCounts();

    TodoModel *m_todos;
    QPointer<Todo> m_selected;   // becomes null automatically if the Todo is deleted
    int m_doneCount = 0;
};
