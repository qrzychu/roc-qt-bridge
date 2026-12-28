// The rows of a `List` prop of records as a QML value type, so a delegate
// declares one property and gets every Roc field, typed:
//
//   required property todosItemsRow modelData   // modelData.title, .done, ...
//
// The type is named after the Roc type of the rows (`Todo` -> `todo`); records
// without a name, and names that QML already uses, get the name of the object
// and the prop instead (`Todos.items` -> `todosItemsRow`). It is made at runtime
// from the fields of a row: Roc records aren't known to C++. It lives in the
// QML module `Roc`, which the app's `qmldir` imports (see QmlTypes.h).
#pragma once

#include <QByteArray>
#include <QList>
#include <QMetaType>
#include <QVariant>

#include <optional>

#include "QtValue.h"

struct RowField
{
    enum Type { Bool, Int, Float, String, Variant };
    QByteArray name;
    Type type;

    bool operator==(const RowField &) const = default;
};
using RowFields = QList<RowField>;

class RowType : private QtPrivate::QMetaTypeInterface
{
public:
    // Makes the module importable even if the app has no list props.
    static constexpr const char *Module = "Roc";
    static void registerModule();

    // `name` with these fields. A hot reload may change the fields: that
    // registers a new version, which QML loaded afterwards gets, while the
    // window being replaced keeps the old one. Types are never freed.
    static const RowType *get(const QByteArray &name, const RowFields &fields);
    // The newest version of `name`, or null.
    static const RowType *latest(const QByteArray &name);

    // "Todos", "items" -> "todosItemsRow"; "recent_items" -> "todosRecentItemsRow".
    static QByteArray nameFor(const QString &object, const QString &prop);

    // The fields of the first row of the list value at `pos`; nothing if the
    // list is empty or its rows aren't records.
    static std::optional<RowFields> fieldsAt(const qtvalue::Nodes &nodes, size_t pos);

    const QByteArray &name() const { return m_qmlName; }
    const RowFields &fields() const { return m_fields; }

    // A row from its field values, in order.
    QVariant make(const QVariantList &values) const;
    // The row in `value`, as an ordinary map; nothing if it isn't one.
    static std::optional<QVariantMap> toMap(const QVariant &value);

private:
    RowType(const QByteArray &name, const RowFields &fields, int version);

    QByteArray m_qmlName;
    QByteArray m_typeName; // unique per version: Qt finds metatypes by name
    RowFields m_fields;
    const QMetaObject *m_meta = nullptr;
};
