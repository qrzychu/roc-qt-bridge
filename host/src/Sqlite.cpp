#include "Sqlite.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QHash>
#include <QLibrary>
#include <QMutex>
#include <QSqlDatabase>
#include <QSqlDriver>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QThreadPool>
#include <QUuid>

#include <memory>

#include "Host.h"

namespace {

struct Result
{
    QString error;
    QStringList columns;
    QList<QVariantList> rows;
    bool more = false;
    qint64 ms = 0;
};

// A background query. `connection` is SQLite's handle while it runs.
struct Job
{
    QMutex mutex;
    void *connection = nullptr;
    bool cancelled = false;
    QString owner, to; // as `Host::ownerKey` gives them
};

// By the owner and the app's id (`owner|id`): each object has ids of its own.
QHash<QString, std::shared_ptr<Job>> &jobs()
{
    static QHash<QString, std::shared_ptr<Job>> running;
    return running;
}

// Qt has no way to stop a query. SQLite does, and its library is loaded
// already, by Qt's driver.
void interrupt(void *connection)
{
    using Interrupt = void (*)(void *);
    static const auto function = reinterpret_cast<Interrupt>(QLibrary::resolve("sqlite3", "sqlite3_interrupt"));
    if (function && connection)
        function(connection);
}

void stop(Job &job)
{
    const QMutexLocker lock(&job.mutex);
    job.cancelled = true;
    interrupt(job.connection);
}

Result execute(QSqlDatabase &db, const sqlite::Query &request)
{
    Result result;
    QElapsedTimer timer;
    timer.start();
    QSqlQuery query(db);
    query.setForwardOnly(true);
    bool ok = query.prepare(request.sql);
    for (qsizetype i = 0; ok && i < request.params.size(); ++i)
        query.bindValue(static_cast<int>(i), request.params[i]);
    if (!ok || !query.exec()) {
        result.error = query.lastError().databaseText();
        if (result.error.isEmpty())
            result.error = query.lastError().text();
        return result;
    }
    const QSqlRecord record = query.record();
    for (int c = 0; c < record.count(); ++c)
        result.columns.append(record.fieldName(c));
    quint64 skipped = 0;
    while (query.next()) {
        if (skipped < request.skip) {
            ++skipped;
            continue;
        }
        if (request.limit > 0 && quint64(result.rows.size()) == request.limit) {
            result.more = true;
            break;
        }
        QVariantList row;
        for (int c = 0; c < record.count(); ++c)
            row.append(query.value(c));
        result.rows.append(row);
    }
    if (query.lastError().isValid())
        result.error = query.lastError().databaseText();
    result.ms = timer.elapsed();
    return result;
}

// Opens `path` on a connection of its own, which only this thread uses.
Result executeOn(const QString &path, bool readOnly, const sqlite::Query &request, Job *job)
{
    const QString name = QUuid::createUuid().toString();
    Result result;
    {
        QSqlDatabase db = QSqlDatabase::addDatabase("QSQLITE", name);
        db.setDatabaseName(path);
        if (readOnly)
            db.setConnectOptions("QSQLITE_OPEN_READONLY");
        if (!db.open()) {
            result.error = db.lastError().databaseText();
        } else {
            bool cancelled = false;
            if (job) {
                const QVariant handle = db.driver()->handle();
                const QMutexLocker lock(&job->mutex);
                if (handle.isValid() && qstrcmp(handle.typeName(), "sqlite3*") == 0)
                    job->connection = *static_cast<void *const *>(handle.constData());
                cancelled = job->cancelled;
            }
            if (!cancelled)
                result = execute(db, request);
            if (job) {
                const QMutexLocker lock(&job->mutex);
                job->connection = nullptr;
            }
        }
        db.close();
    }
    QSqlDatabase::removeDatabase(name);
    return result;
}

void addValue(qtvalue::Builder &out, const QVariant &value)
{
    if (value.isNull()) {
        out.tag("Null", 0);
        return;
    }
    switch (value.metaType().id()) {
    case QMetaType::Int:
    case QMetaType::LongLong:
        out.tag("Int", 1);
        out.add(qtvalue::Int, {}, value.toLongLong());
        return;
    case QMetaType::Double:
        out.tag("Real", 1);
        out.add(qtvalue::Float, {}, std::bit_cast<int64_t>(value.toDouble()));
        return;
    case QMetaType::QByteArray:
        out.tag("Blob", 1);
        out.add(qtvalue::Str, QString::fromLatin1(value.toByteArray().toHex().toUpper()));
        return;
    default:
        out.tag("Text", 1);
        out.add(qtvalue::Str, value.toString());
    }
}

void addAnswer(qtvalue::Builder &out, const Result &result)
{
    using namespace qtvalue;
    if (!result.error.isEmpty()) {
        out.tag("Failed", 1);
        out.add(Str, result.error);
        return;
    }
    out.tag("Rows", 1);
    out.add(Record);
    out.add(Field, "columns");
    out.add(List);
    for (const QString &column : result.columns)
        out.add(Str, column);
    out.add(End);
    out.add(Field, "more");
    out.add(Bool, {}, result.more);
    out.add(Field, "ms");
    out.add(Int, {}, result.ms);
    out.add(Field, "rows");
    out.add(List);
    for (const QVariantList &row : result.rows) {
        out.add(List);
        for (const QVariant &value : row)
            addValue(out, value);
        out.add(End);
    }
    out.add(End);
    out.add(End);
}

} // namespace

QVariantList sqlite::paramsFrom(const qtvalue::Nodes &nodes)
{
    QVariantList params;
    for (size_t pos = 1; pos < nodes.count && qtvalue::kind(nodes[pos]) == qtvalue::Tag;) {
        const QByteArray tag = roc::strToBytes(qtvalue::text(nodes[pos]));
        if (tag == "Null") {
            params.append(QVariant());
            ++pos;
            continue;
        }
        ++pos;
        const QVariant value = qtvalue::read(nodes, pos);
        params.append(tag == "Blob" ? QVariant(QByteArray::fromHex(value.toString().toLatin1())) : value);
    }
    return params;
}

RocList sqlite::run(const Query &query)
{
    Host *host = Host::instance();
    qtvalue::Builder answer;
    addAnswer(answer, query.file.isEmpty() ? execute(host->db(), query)
                                           : executeOn(host->filePath(query.file), true, query, nullptr));
    return answer.finish();
}

void sqlite::start(quint64 id, const QString &object, std::vector<qtvalue::OwnedNode> path, const Query &query)
{
    Host *host = Host::instance();
    const QString to = Host::ownerKey(object, path);
    const QString owner = host && !host->caller().isEmpty() ? host->caller() : to;
    const QString key = owner + u'|' + QString::number(id);
    if (const auto before = jobs().take(key))
        stop(*before);
    auto job = std::make_shared<Job>();
    job->owner = owner;
    job->to = to;
    jobs().insert(key, job);
    const bool own = query.file.isEmpty();
    const QString file = own ? host->db().databaseName() : host->filePath(query.file);
    QThreadPool::globalInstance()->start([=] {
        const Result result = executeOn(file, !own, query, job.get());
        // Roc values are only made and used on the main thread.
        QMetaObject::invokeMethod(QCoreApplication::instance(), [=] {
            if (job->cancelled || jobs().value(key) != job || !Host::instance())
                return;
            jobs().remove(key);
            qtvalue::Builder message;
            for (const qtvalue::OwnedNode &node : path)
                message.add(node.kind, QString::fromUtf8(node.text), node.value);
            message.tag("QueryDone", 1);
            message.add(qtvalue::Record);
            message.add(qtvalue::Field, "answer");
            addAnswer(message, result);
            message.add(qtvalue::Field, "id");
            message.add(qtvalue::Int, {}, static_cast<int64_t>(id));
            message.add(qtvalue::End);
            Host::instance()->post(object, message.finish());
        });
    });
}

void sqlite::cancel(quint64 id)
{
    // The calling object's query; outside a handler, any with that id.
    const Host *host = Host::instance();
    if (host && !host->caller().isEmpty()) {
        if (const auto job = jobs().take(host->caller() + u'|' + QString::number(id)))
            stop(*job);
        return;
    }
    const QString suffix = u'|' + QString::number(id);
    for (auto it = jobs().begin(); it != jobs().end(); ++it)
        if (it.key().endsWith(suffix)) {
            stop(*it.value());
            jobs().erase(it);
            return;
        }
}

void sqlite::forget(const QString &object)
{
    for (auto it = jobs().begin(); it != jobs().end();)
        if (it.value()->owner == object || it.value()->to == object) {
            stop(*it.value());
            it = jobs().erase(it);
        } else {
            ++it;
        }
}

void sqlite::shutDown()
{
    for (const auto &job : std::as_const(jobs()))
        stop(*job);
    jobs().clear();
    QThreadPool::globalInstance()->waitForDone();
}
