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
    stop(service, id);
    Entry *found = entry(service);
    if (!found)
        return;
    Reply reply;
    reply.m_target = std::make_shared<Reply::Target>(Reply::Target{true, object, tag, std::move(path), id});
    found->running.insert(id, reply.m_target);
    found->service->start(id, request, reply);
}

void Services::tell(const QString &service, quint64 id, const qtvalue::Nodes &input)
{
    if (Entry *found = entry(service))
        found->service->tell(id, input);
}

void Services::stop(const QString &service, quint64 id)
{
    Entry *found = entry(service);
    if (!found)
        return;
    if (const auto target = found->running.take(id)) {
        target->active = false;
        found->service->stop(id);
    }
}

void Services::stopAll(Entry &entry)
{
    for (auto it = entry.running.cbegin(); it != entry.running.cend(); ++it) {
        it.value()->active = false;
        entry.service->stop(it.key());
    }
    entry.running.clear();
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
