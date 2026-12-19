#include "mainviewmodel.h"

MainViewModel::MainViewModel(QObject *parent)
    : QObject(parent)
    , m_todos(new TodoModel(this))
{
    // A few todos to start with
    addTodo(QStringLiteral("Buy groceries"));
    addTodo(QStringLiteral("Write the report"));
    addTodo(QStringLiteral("Call the dentist"));
    setSelected(nullptr);
}

void MainViewModel::setSelected(Todo *todo)
{
    if (m_selected == todo)
        return;
    m_selected = todo;
    emit selectedChanged();
}

void MainViewModel::addTodo(const QString &title)
{
    const QString trimmed = title.trimmed();
    if (trimmed.isEmpty())
        return;

    // Parent = this → C++ owns the Todo; QML's garbage collector will never delete it.
    auto *todo = new Todo(trimmed, this);

    // Keep the done/pending counts live whenever any todo is ticked or unticked.
    connect(todo, &Todo::doneChanged, this, &MainViewModel::updateCounts);

    m_todos->append(todo);
    updateCounts();
    setSelected(todo);
}

void MainViewModel::removeTodo(Todo *todo)
{
    if (!todo || !m_todos->remove(todo))
        return;

    if (m_selected == todo)
        setSelected(nullptr);

    // deleteLater: QML may still be finishing a handler that touches this object.
    todo->deleteLater();
    updateCounts();
}

void MainViewModel::updateCounts()
{
    int done = 0;
    for (const Todo *t : m_todos->items())
        if (t->done())
            ++done;

    m_doneCount = done;
    emit countsChanged();   // pendingCount derives from count - done
}
