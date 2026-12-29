#include "Service.h"

#include "Host.h"

void Reply::operator()(const Fill &fill) const
{
    Host *host = Host::instance();
    if (!active() || !host)
        return;
    qtvalue::Builder message;
    for (const qtvalue::OwnedNode &node : m_target->path)
        message.add(node.kind, QString::fromUtf8(node.text), node.value);
    message.tag(m_target->tag, 1);
    message.add(qtvalue::Record);
    message.add(qtvalue::Field, "answer");
    fill(message);
    message.add(qtvalue::Field, "id");
    message.add(qtvalue::Int, {}, static_cast<int64_t>(m_target->id));
    message.add(qtvalue::End);
    // It may be stopped between now and when the object gets the message.
    host->post(m_target->object, message.finish(), [target = m_target] { return target->active; });
}

void Service::call(const qtvalue::Nodes &, qtvalue::Builder &answer) { answer.add(qtvalue::Null); }
void Service::start(quint64, const qtvalue::Nodes &, const Reply &) {}
void Service::tell(quint64, const qtvalue::Nodes &) {}
void Service::stop(quint64) {}

Services &Services::instance()
{
    static Services services;
    return services;
}

Services::Entry *Services::entry(const QString &name)
{
    for (auto &[known, entry] : m_entries)
        if (known == name)
            return &entry;
    std::unique_ptr<Service> service = makeService(name);
    if (!service) {
        qWarning("roc-qt: there is no service %s", qPrintable(name));
        return nullptr;
    }
    m_entries.emplace_back(name, Entry{std::move(service), {}});
    return &m_entries.back().second;
}

RocList Services::call(const QString &service, const qtvalue::Nodes &request)
{
    qtvalue::Builder answer;
    if (Entry *found = entry(service))
        found->service->call(request, answer);
    else
        answer.add(qtvalue::Null);
    return answer.finish();
}

void Services::start(const QString &service, const QString &object, std::vector<qtvalue::OwnedNode> path,
                     const QString &tag, quint64 id, const qtvalue::Nodes &request)
{
    Entry *found = entry(service);
    if (!found)
        return;
    // The work is the calling object's; at the start of the app, where no
    // handler runs, it is the object the answers go to.
    const QString to = Host::ownerKey(object, path);
    const Host *host = Host::instance();
    const QString owner = host && !host->caller().isEmpty() ? host->caller() : to;
    if (const quint64 before = found->byKey.value(key(owner, id)))
        stopJob(*found, before);
    const quint64 job = ++m_lastJob;
    Reply reply;
    reply.m_target = std::make_shared<Reply::Target>(Reply::Target{true, object, tag, std::move(path), id, owner, to});
    found->running.insert(job, reply.m_target);
    found->byKey.insert(key(owner, id), job);
    found->service->start(job, request, reply);
}

quint64 Services::find(const Entry &entry, quint64 id)
{
    const Host *host = Host::instance();
    if (host && !host->caller().isEmpty())
        return entry.byKey.value(key(host->caller(), id));
    for (auto it = entry.running.cbegin(); it != entry.running.cend(); ++it)
        if (it.value()->id == id)
            return it.key();
    return 0;
}

void Services::tell(const QString &service, quint64 id, const qtvalue::Nodes &input)
{
    if (Entry *found = entry(service))
        if (const quint64 job = find(*found, id))
            found->service->tell(job, input);
}

void Services::stop(const QString &service, quint64 id)
{
    if (Entry *found = entry(service))
        if (const quint64 job = find(*found, id))
            stopJob(*found, job);
}

void Services::stopJob(Entry &entry, quint64 job)
{
    if (const auto target = entry.running.take(job)) {
        target->active = false;
        entry.byKey.remove(key(target->owner, target->id));
        entry.service->stop(job);
    }
}

void Services::forget(const QString &object)
{
    for (auto &[name, entry] : m_entries) {
        QList<quint64> jobs;
        for (auto it = entry.running.cbegin(); it != entry.running.cend(); ++it)
            if (it.value()->owner == object || it.value()->to == object)
                jobs.append(it.key());
        for (const quint64 job : jobs)
            stopJob(entry, job);
    }
}

void Services::stopAll(Entry &entry)
{
    for (auto it = entry.running.cbegin(); it != entry.running.cend(); ++it) {
        it.value()->active = false;
        entry.service->stop(it.key());
    }
    entry.running.clear();
    entry.byKey.clear();
}

void Services::stateLost()
{
    for (auto &[name, entry] : m_entries)
        if (entry.service->needsState())
            stopAll(entry);
}

void Services::shutDown()
{
    for (auto &[name, entry] : m_entries)
        stopAll(entry);
    m_entries.clear();
}
