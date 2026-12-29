// Something the host does for Roc, by name (platform/Service.roc). To add one:
//
// 1. a class here in host/src, made from `Service`
// 2. a line for it in services.cpp, and its files in host/CMakeLists.txt
// 3. a module in platform/ that gives apps typed functions, listed in `exposes`
//    of main.roc and dev.roc
//
// Clipboard.cpp and Clipboard.roc are a small example. Everything here runs on
// the main thread: do slow work in another one, and answer with `invokeMethod` on
// the application object. Requests and answers are QtValue nodes (QtValue.h).
#pragma once

#include <QHash>
#include <QString>

#include <functional>
#include <memory>

#include "QtValue.h"

// Sends answers to whoever started something. Copy it and keep it as long as
// needed: after `stop` it does nothing.
class Reply
{
public:
    using Fill = std::function<void(qtvalue::Builder &answer)>;

    // `fill` adds exactly one value, the answer. Main thread only.
    void operator()(const Fill &fill) const;
    // False once stopped.
    bool active() const { return m_target && m_target->active; }

private:
    friend class Services;
    struct Target
    {
        bool active = true;
        QString object, tag;
        std::vector<qtvalue::OwnedNode> path;
        quint64 id = 0; // the app's, in the answers
        // Whose work it is (the object whose handler started it), and where the
        // answers go, as `Host::ownerKey` gives them.
        QString owner, to;
    };
    std::shared_ptr<Target> m_target;
};

class Service
{
public:
    virtual ~Service() = default;

    // `Service.call!`: add exactly one value to `answer`.
    virtual void call(const qtvalue::Nodes &request, qtvalue::Builder &answer);
    virtual void start(quint64 id, const qtvalue::Nodes &request, const Reply &reply);
    virtual void tell(quint64 id, const qtvalue::Nodes &input);
    virtual void stop(quint64 id);
    // Whether to stop it all when a hot reload loses the state. Right for a
    // request someone waits for, not for watching something from start to end.
    virtual bool needsState() const { return false; }
};

// The host's services, each made when it is first used.
class Services
{
public:
    static Services &instance();

    RocList call(const QString &service, const qtvalue::Nodes &request);
    void start(const QString &service, const QString &object, std::vector<qtvalue::OwnedNode> path,
               const QString &tag, quint64 id, const qtvalue::Nodes &request);
    void tell(const QString &service, quint64 id, const qtvalue::Nodes &input);
    void stop(const QString &service, quint64 id);

    // An object is gone (`Item#1000005`): stop the work it started, and the work
    // that answers it.
    void forget(const QString &object);

    // After a hot reload that couldn't keep the state: stops what only made
    // sense to the old objects.
    void stateLost();

    // Stops and deletes everything; call before the application ends.
    void shutDown();

private:

    struct Entry
    {
        std::unique_ptr<Service> service;
        // By the number the service knows the job by, not the app's id: each
        // object has ids of its own, so two can both start `1`.
        QHash<quint64, std::shared_ptr<Reply::Target>> running;
        QHash<QString, quint64> byKey; // `owner` and the app's id: see `key`
    };
    std::vector<std::pair<QString, Entry>> m_entries;
    Entry *entry(const QString &name);
    static void stopAll(Entry &entry);
    static QString key(const QString &owner, quint64 id) { return owner + u'|' + QString::number(id); }
    // The job the calling object started with `id`. Outside a handler (the
    // start of the app), any job with that id.
    static quint64 find(const Entry &entry, quint64 id);
    static void stopJob(Entry &entry, quint64 job);
    quint64 m_lastJob = 0;
};

// All services by name, in services.cpp.
std::unique_ptr<Service> makeService(const QString &name);
