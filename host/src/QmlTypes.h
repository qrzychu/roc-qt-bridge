// Describes the app's Roc objects to the QML tools (qmlls, qmllint), so editors
// complete and check `Todos.draft`. The objects only exist at runtime, as
// context properties, so the tools can't find them on their own.
//
// Two files:
// - the type file (`<app>/build/roc.qmltypes`): one singleton per object,
//   written from the same metaobjects QML uses at runtime, and the row type of
//   each list prop (RowType.h); for a group, the type of its objects and their model
// - `qmldir` next to the app's main QML file, which points the tools at the
//   type file. QML files in that folder see it without an import. Qt ignores
//   the type file at runtime, but needs the `import Roc` line: that is where
//   the row types are.
#pragma once

#include <QList>
#include <QString>

class RocGroup;
class RocObject;

// Writes `typesFile` if its content changed, and creates the `qmldir` in
// `qmlDir` if there is none. False (with a warning) if a file can't be written.
bool writeQmlTypes(const QString &typesFile, const QString &qmlDir, const QList<const RocObject *> &objects,
                   const QList<const RocGroup *> &groups);
