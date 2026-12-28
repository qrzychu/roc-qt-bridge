// What is known about an object's Roc types, beyond its current values: the
// tags of its slot and signal unions, and the records in its list props. With
// it, QML gets a method per slot (`Todos.toggle(id)`), the signals, and rows
// that are typed even while a list is empty. The signals, the row types and the
// shape of a group without objects come from here only, so an object without
// types is an error (Host::addTypes); `send` works whatever the types say.
//
// It arrives as JSON:
//   {"object":"Todos",
//    "slots":[{"name":"Toggle","payloads":[TYPE]}], "signals":[...],
//    "props":[{"name":"items","part":0,"type":TYPE}]}   ("writable":true for with_setters_for)
//   TYPE: {"k":"int"|"float"|"bool"|"str"|"other"} | {"k":"list","of":TYPE}
//       | {"k":"record","name":"Todo","fields":[{"name","type"}]}
//       | {"k":"tags","name":"","tags":[{"name","payloads"}]}
//       | {"k":"object","kind":"TodoItem"}   (a Slots.Address; "kind" may be "")
#pragma once

#include <QByteArray>
#include <QHash>
#include <QJsonObject>
#include <QList>
#include <QString>
#include <QStringList>

#include "RowType.h"

struct SignalSpec
{
    QByteArray tag;     // Roc tag, e.g. "CounterAtZero"
    QByteArray qmlName; // QML signal, e.g. "counterAtZero"
    int payloads = 0;

    bool operator==(const SignalSpec &) const = default;
};

// A slot QML can call as a method: `toggle(value)` sends `Toggle(value)`.
struct SlotSpec
{
    QByteArray tag;
    QByteArray qmlName;
    QList<RowField::Type> payloads; // for the QML tools; Roc checks the values

    bool operator==(const SlotSpec &) const = default;
};

// A prop QML may assign; the write is sent as the one-payload slot
// `slot(value)`.
struct WriteSpec
{
    QString prop; // e.g. "draft"
    QString slot; // e.g. "SetDraft"; "=baud" for a field of `with_setters_for`
};

// The record rows of a list prop.
struct RowSpec
{
    QByteArray typeName; // in QML: "todo" for the Roc type `Todo`
    RowFields fields;

    bool operator==(const RowSpec &) const = default;
};

struct ObjectTypes
{
    QList<SlotSpec> slotSpecs;
    QList<SignalSpec> signalSpecs;
    QHash<QString, RowSpec> rows; // by list prop
    // The props that name an object (`Slots.Address`, or `None`/`Some` of one),
    // and the QML type of the object if the types tell it (else empty).
    QHash<QString, QByteArray> objectProps;
    // A prop is writable if there is a slot to set it: `SetDraft(Str)` for
    // `draft : Str`, `SetMaxCount(U64)` for `max_count : U64`.
    QList<WriteSpec> writeSpecs;
    // The props with empty values, in the order Roc encodes them: what an
    // object of a group looks like before the group has one.
    std::vector<qtvalue::OwnedNode> shape;
    // Each prop's name and the part of the props it is in (`with_computed` adds
    // one), in order. A name may come twice: see `propProblems`.
    QList<std::pair<QString, int>> propParts;

    static ObjectTypes fromJson(const QJsonObject &json);
};

// A row type name must mean one thing in all of the app's QML. Those that
// don't, or that QML already uses (`color`), get the name made from the object
// and the prop instead (RowType::nameFor).
void resolveRowNames(QHash<QString, ObjectTypes> &byObject);

// The props of `object` that are defined more than once, as messages naming
// the builders they come from: `parts` are the labels of the parts
// (`with_public_props`, `with_computed`, ...).
QStringList propProblems(const QString &object, const ObjectTypes &types, const QStringList &parts);

// QtTypes can't know which object an address (`Slots.Address`) is for, only
// its slots: `{"k":"object","slots":"Poke,Rename"}`. This makes that the kind
// of the one object with those slots (`"kind":"Item"`), or "" where two have
// them, as the stock version's probe did.
void resolveObjectKinds(QList<QJsonObject> &objects);

QByteArray lowerFirst(QByteArray name);
