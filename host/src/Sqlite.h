// The queries of platform/SQLite.roc, at once or in the background. Values and
// answers are QtValue nodes: `List([Null, Int(..), Real(..), Text(..), Blob(hex)])`
// and `Rows({ columns, more, ms, rows })` or `Failed(message)`.
#pragma once

#include <QString>

#include "QtValue.h"

namespace sqlite {

struct Query
{
    QString file; // empty: the app's own database
    QString sql;
    QVariantList params;
    quint64 skip = 0, limit = 0;
};

QVariantList paramsFrom(const qtvalue::Nodes &nodes);

// Runs the query now, in this thread.
RocList run(const Query &query);

// Runs it in another thread, then posts `path` + `QueryDone({ answer, id })`
// to `object`. Replaces a running query with the same id of the same object
// (the one whose handler runs now, see `Host::caller`).
void start(quint64 id, const QString &object, std::vector<qtvalue::OwnedNode> path, const Query &query);

// No answer comes after this.
void cancel(quint64 id);

// An object is gone (`Item#1000005`): stop its queries and those that answer it.
void forget(const QString &object);

// Stops every query; call before the app ends.
void shutDown();

} // namespace sqlite
