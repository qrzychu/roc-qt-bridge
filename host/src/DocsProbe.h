// Reads an app's Roc types with `roc docs`, the one command of the stock
// compiler that prints inferred types (TypeInfo.h says what they are for).
//
// An object's builder has the type `QtObject(state, props, slots, ...)`, but
// its annotation may leave parts out (`_`). So this adds an unannotated alias
// for each builder to a copy of main.roc, next to it because its imports are
// relative, and takes the aliases' types from the HTML that `roc docs` writes.
//
// The limits of that: it depends on the HTML of this version of Roc, and only
// finds objects written as `name = QtObject.create(Tag, ...)` at the top level
// of main.roc.
#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>

struct ProbedTypes
{
    QByteArray json; // {"objects":[...]}, see TypeInfo.h; empty on failure
    QString error;
};

// Runs the compiler and waits for it. Can be called from any thread.
ProbedTypes probeTypes(const QString &mainRoc);

// The messages objects send each other (`slots.trigger_other!`) that can't
// arrive: the object doesn't exist, or has no such slot. Roc infers the targets
// from their use, so it accepts these. `registered`: all of the app's objects,
// also those `probeTypes` doesn't find.
QStringList checkTargets(const QByteArray &json, const QStringList &registered);

// The names of the copies `probeTypes` makes, for file watchers to ignore.
constexpr const char *ProbeFilePrefix = "roc_qt_probe_";
