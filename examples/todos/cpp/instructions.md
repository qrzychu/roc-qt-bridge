# Qt 6 / QML Todo App: MVVM with QObjects

A small todo app built the MVVM way:

- **`Todo`** (C++ `QObject`): one todo item, with `title`, `description` and `done`.
- **`TodoModel`** (C++ `QAbstractListModel`): the list of `Todo*` that the `ListView` displays.
- **`MainViewModel`** (C++ `QObject`): the "main" object. It owns the todos, adds and removes them, tracks the selected todo and exposes the done/pending counts.
- **3 QML views:**
  - `Main.qml`: the window. It has the add bar, the list on the left, the details on the right and the counts in the footer.
  - `TodoItem.qml`: one row in the list, bound **directly** to its `Todo`.
  - `TodoDetails.qml`: the detail pane, which edits the `Todo` **directly** (title, done, description).

There is no copying of data back and forth. The list row and the details pane bind to the *same* `Todo` object, so editing in one shows up in the other immediately, through the `NOTIFY` signals.

Requires **Qt 6.5+** (for `qt_standard_project_setup(REQUIRES 6.5)` and `loadFromModule`).

```
todoapp/
├── CMakeLists.txt
├── main.cpp
├── todo.h
├── todomodel.h
├── todomodel.cpp
├── mainviewmodel.h
├── mainviewmodel.cpp
├── Main.qml
├── TodoItem.qml
└── TodoDetails.qml
```

---

## CMakeLists.txt

```cmake
cmake_minimum_required(VERSION 3.16)
project(TodoApp LANGUAGES CXX)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick)
qt_standard_project_setup(REQUIRES 6.5)

qt_add_executable(todoapp
    main.cpp
)

qt_add_qml_module(todoapp
    URI TodoApp
    VERSION 1.0
    QML_FILES
        Main.qml
        TodoItem.qml
        TodoDetails.qml
    SOURCES
        todo.h
        todomodel.h todomodel.cpp
        mainviewmodel.h mainviewmodel.cpp
)

target_link_libraries(todoapp PRIVATE Qt6::Quick)
```

---

## main.cpp

```cpp
#include <QGuiApplication>
#include <QQmlApplicationEngine>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);

    QQmlApplicationEngine engine;
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed,
                     &app, [] { QCoreApplication::exit(-1); },
                     Qt::QueuedConnection);

    engine.loadFromModule("TodoApp", "Main");
    return app.exec();
}
```

---

## todo.h

One todo = one `QObject`. Every property has a `NOTIFY` signal, which is what keeps the QML bindings live (the same role `INotifyPropertyChanged` plays in C#).

```cpp
#pragma once

#include <QObject>
#include <QString>
#include <QtQml/qqmlregistration.h>

class Todo : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Todos are created by MainViewModel")

    Q_PROPERTY(QString title       READ title       WRITE setTitle       NOTIFY titleChanged)
    Q_PROPERTY(QString description READ description WRITE setDescription NOTIFY descriptionChanged)
    Q_PROPERTY(bool    done        READ done        WRITE setDone        NOTIFY doneChanged)

public:
    explicit Todo(const QString &title, QObject *parent = nullptr)
        : QObject(parent), m_title(title) {}

    QString title() const { return m_title; }
    void setTitle(const QString &v)
    {
        if (v == m_title) return;
        m_title = v;
        emit titleChanged();
    }

    QString description() const { return m_description; }
    void setDescription(const QString &v)
    {
        if (v == m_description) return;
        m_description = v;
        emit descriptionChanged();
    }

    bool done() const { return m_done; }
    void setDone(bool v)
    {
        if (v == m_done) return;
        m_done = v;
        emit doneChanged();
    }

signals:
    void titleChanged();
    void descriptionChanged();
    void doneChanged();

private:
    QString m_title;
    QString m_description;
    bool m_done = false;
};
```

---

## todomodel.h

A list model whose only role is the `Todo*` itself (exposed to QML as `todo`). The delegates bind to the object's properties directly, so the model never needs to emit `dataChanged` when a todo is edited. It only signals inserts and removals, which is what makes the `ListView` update incrementally (like an `ObservableCollection`).

```cpp
#pragma once

#include <QAbstractListModel>
#include <QList>
#include <QtQml/qqmlregistration.h>
#include "todo.h"

class TodoModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Owned by MainViewModel")

    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles { TodoRole = Qt::UserRole + 1 };

    using QAbstractListModel::QAbstractListModel;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_items.size()); }
    const QList<Todo *> &items() const { return m_items; }

    void append(Todo *todo);
    bool remove(Todo *todo);

signals:
    void countChanged();

private:
    QList<Todo *> m_items;   // not owned; MainViewModel is the parent of each Todo
};
```

## todomodel.cpp

```cpp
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
```

---

## mainviewmodel.h

The "shell" viewmodel. It is the only thing that creates or destroys todos, and it owns them through Qt's parent/child ownership. The views only *call* `addTodo` / `removeTodo` and set `selected`.

```cpp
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
```

## mainviewmodel.cpp

```cpp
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
```

---

## Main.qml

The main view: an add bar at the top, the list on the left, the details on the right and the counts at the bottom.

```qml
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TodoApp

ApplicationWindow {
    id: window
    width: 900
    height: 560
    visible: true
    title: qsTr("Todos")

    MainViewModel { id: vm }

    function addFromInput() {
        vm.addTodo(newTitle.text)
        newTitle.clear()
    }

    header: ToolBar {
        RowLayout {
            anchors.fill: parent
            anchors.margins: 6

            TextField {
                id: newTitle
                Layout.fillWidth: true
                placeholderText: qsTr("What needs doing?")
                onAccepted: window.addFromInput()
            }
            Button {
                text: qsTr("Add")
                enabled: newTitle.text.trim().length > 0
                onClicked: window.addFromInput()
            }
        }
    }

    SplitView {
        anchors.fill: parent

        ListView {
            id: list
            SplitView.preferredWidth: 320
            SplitView.minimumWidth: 200
            clip: true
            model: vm.todos

            // `todo` here is TodoItem's required property, filled from the model's "todo" role
            delegate: TodoItem {
                width: ListView.view.width
                selected: todo === vm.selected
                onClicked: vm.selected = todo
                onRemoveRequested: vm.removeTodo(todo)
            }

            Label {
                anchors.centerIn: parent
                visible: list.count === 0
                text: qsTr("Nothing to do 🎉")
                opacity: 0.6
            }
        }

        TodoDetails {
            SplitView.fillWidth: true
            todo: vm.selected
        }
    }

    footer: ToolBar {
        RowLayout {
            anchors.fill: parent
            anchors.margins: 8

            Label {
                text: qsTr("Done: %1").arg(vm.doneCount)
            }
            Label {
                text: qsTr("Pending: %1").arg(vm.pendingCount)
            }
            Item { Layout.fillWidth: true }
            Label {
                text: qsTr("Total: %1").arg(vm.todos.count)
                opacity: 0.6
            }
        }
    }
}
```

---

## TodoItem.qml

One row in the list. It binds straight to its `Todo`, so ticking the checkbox writes `todo.done`, which updates the footer counts and the details pane at the same moment.

```qml
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TodoApp

ItemDelegate {
    id: root

    required property Todo todo
    property bool selected: false

    signal removeRequested()

    highlighted: selected

    contentItem: RowLayout {
        spacing: 8

        CheckBox {
            checked: root.todo.done
            onToggled: root.todo.done = checked
        }

        Label {
            Layout.fillWidth: true
            text: root.todo.title.length > 0 ? root.todo.title : qsTr("(untitled)")
            elide: Text.ElideRight
            font.strikeout: root.todo.done
            opacity: root.todo.done ? 0.5 : 1.0
        }

        ToolButton {
            text: "✕"
            onClicked: root.removeRequested()
            ToolTip.visible: hovered
            ToolTip.text: qsTr("Remove")
        }
    }
}
```

---

## TodoDetails.qml

The detail pane. It edits the selected `Todo` directly. There is no "save" step, because the `Todo` *is* the state.

```qml
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import TodoApp

Pane {
    id: root

    property Todo todo: null

    Label {
        anchors.centerIn: parent
        visible: !root.todo
        text: qsTr("Select a todo to see its details")
        opacity: 0.6
    }

    ColumnLayout {
        anchors.fill: parent
        visible: !!root.todo
        spacing: 12

        TextField {
            Layout.fillWidth: true
            font.pixelSize: 20
            placeholderText: qsTr("Title")
            text: root.todo ? root.todo.title : ""
            // textEdited only fires on user input, so this never loops with the binding
            onTextEdited: root.todo.title = text
        }

        CheckBox {
            text: qsTr("Done")
            checked: root.todo ? root.todo.done : false
            onToggled: root.todo.done = checked
        }

        Label {
            text: qsTr("Description")
            font.bold: true
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            TextArea {
                placeholderText: qsTr("Add some details…")
                wrapMode: TextEdit.Wrap
                text: root.todo ? root.todo.description : ""
                // TextArea has no textEdited signal; the equality check prevents
                // writing back the value that the binding itself just set
                onTextChanged: {
                    if (root.todo && text !== root.todo.description)
                        root.todo.description = text
                }
            }
        }
    }
}
```

---

## How the pieces map to MVVM

| MVVM / ReactiveUI idea           | Here                                                              |
|----------------------------------|-------------------------------------------------------------------|
| Item viewmodel                   | `Todo` (`QObject` + `Q_PROPERTY` + `NOTIFY`)                      |
| `ObservableCollection<T>`        | `TodoModel` (`QAbstractListModel` with begin/endInsert/RemoveRows) |
| Shell / main viewmodel           | `MainViewModel`: owns the todos, `addTodo`, `removeTodo`, `selected`, counts |
| Commands                         | `Q_INVOKABLE` methods called from QML                             |
| `WhenAnyValue` / derived props   | `doneChanged` → `updateCounts()` → `countsChanged`                |
| Views                            | `Main.qml`, `TodoItem.qml`, `TodoDetails.qml`                     |
| Two-way binding                  | binding for read + `onToggled` / `onTextEdited` for write-back    |

**Ownership rule:** every `Todo` has `MainViewModel` as its parent, so C++ owns it. Removal goes through `removeTodo`, which takes the todo out of the model, clears the selection if needed and calls `deleteLater()`. `QPointer` and QML's own tracking of destroyed objects mean nothing is left holding a dangling pointer.