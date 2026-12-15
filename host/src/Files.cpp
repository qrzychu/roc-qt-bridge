#include "Files.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QStringDecoder>
#include <QThread>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>

#include <algorithm>
#include <atomic>

#include "Host.h"

namespace {

using Cancelled = std::shared_ptr<std::atomic<bool>>;

void addText(qtvalue::Builder &out, const char *field, const QString &text)
{
    out.add(qtvalue::Field, field);
    out.add(qtvalue::Str, text);
}

void addFailed(qtvalue::Builder &out, const QString &why)
{
    out.tag("Failed", 1);
    out.add(qtvalue::Str, why);
}

// `Files.File`
struct Entry
{
    QString name, path;
    qint64 size = 0;
};

Entry entryOf(const QFileInfo &info) { return {info.fileName(), info.absoluteFilePath(), info.size()}; }

void addEntries(qtvalue::Builder &out, const QList<Entry> &entries)
{
    out.add(qtvalue::List);
    for (const Entry &entry : entries) {
        out.add(qtvalue::Record);
        addText(out, "name", entry.name);
        addText(out, "path", entry.path);
        out.add(qtvalue::Field, "size");
        out.add(qtvalue::Int, {}, entry.size);
        addText(out, "url", QUrl::fromLocalFile(entry.path).toString(QUrl::FullyEncoded));
        out.add(qtvalue::End);
    }
    out.add(qtvalue::End);
}

Reply::Fill describe(const QStringList &paths, const Cancelled &cancelled)
{
    QList<Entry> files;
    QStringList refused;
    for (const QString &path : paths) {
        if (*cancelled)
            break;
        const QFileInfo info(path);
        if (info.isFile() && info.isReadable())
            files.append(entryOf(info));
        else
            refused.append(path);
    }
    return [=](qtvalue::Builder &out) {
        out.add(qtvalue::Record);
        out.add(qtvalue::Field, "files");
        addEntries(out, files);
        out.add(qtvalue::Field, "refused");
        out.add(qtvalue::List);
        for (const QString &path : refused)
            out.add(qtvalue::Str, path);
        out.add(qtvalue::End);
        out.add(qtvalue::End);
    };
}

Reply::Fill list(const QString &path, qsizetype limit, const Cancelled &cancelled)
{
    const QFileInfo folder(path);
    if (!folder.isDir() || !folder.isReadable())
        return [](qtvalue::Builder &out) { addFailed(out, "The folder doesn't exist or can't be read."); };
    QList<Entry> files, folders;
    QDirIterator it(path, QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot);
    while (it.hasNext() && !*cancelled) {
        const QFileInfo info = it.nextFileInfo();
        (info.isDir() ? folders : files).append(entryOf(info));
    }
    for (QList<Entry> *entries : {&files, &folders})
        std::sort(entries->begin(), entries->end(),
                  [](const Entry &a, const Entry &b) { return a.name.compare(b.name, Qt::CaseInsensitive) < 0; });
    const bool more = limit > 0 && (files.size() > limit || folders.size() > limit);
    if (more) {
        files = files.first(std::min(limit, files.size()));
        folders = folders.first(std::min(limit, folders.size()));
    }
    const QString name = folder.fileName().isEmpty() ? folder.absoluteFilePath() : folder.fileName();
    return [=](qtvalue::Builder &out) {
        out.tag("Listing", 1);
        out.add(qtvalue::Record);
        out.add(qtvalue::Field, "files");
        addEntries(out, files);
        out.add(qtvalue::Field, "folders");
        addEntries(out, folders);
        out.add(qtvalue::Field, "more");
        out.add(qtvalue::Bool, {}, more);
        addText(out, "name", name);
        out.add(qtvalue::End);
    };
}

Reply::Fill read(const QString &path, qint64 limit, bool asText)
{
    QFile file(path);
    QByteArray bytes;
    if (file.open(QIODevice::ReadOnly))
        bytes = file.read(limit + 1);
    if (file.error() != QFileDevice::NoError)
        return [why = file.errorString()](qtvalue::Builder &out) { addFailed(out, why); };
    const bool more = bytes.size() > limit;
    bytes.truncate(limit);
    if (!asText)
        return [bytes](qtvalue::Builder &out) {
            out.tag("Bytes", 1);
            out.add(qtvalue::List);
            for (const char byte : bytes)
                out.add(qtvalue::Int, {}, static_cast<uchar>(byte));
            out.add(qtvalue::End);
        };
    // A character cut in half by the limit is left out.
    QStringDecoder decode(QStringConverter::encodingForData(bytes).value_or(QStringConverter::Utf8));
    const QString text = decode(bytes);
    return [=](qtvalue::Builder &out) {
        out.tag("Text", 1);
        out.add(qtvalue::Record);
        out.add(qtvalue::Field, "more");
        out.add(qtvalue::Bool, {}, more);
        addText(out, "text", text);
        out.add(qtvalue::End);
    };
}

Reply::Fill sha256(const QString &path, const Cancelled &cancelled)
{
    QFile file(path);
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (file.open(QIODevice::ReadOnly)) {
        while (!*cancelled) {
            const QByteArray bytes = file.read(1024 * 1024);
            if (bytes.isEmpty())
                break;
            hash.addData(bytes);
        }
    }
    if (file.error() != QFileDevice::NoError)
        return [why = file.errorString()](qtvalue::Builder &out) { addFailed(out, why); };
    return [digest = QString::fromLatin1(hash.result().toHex())](qtvalue::Builder &out) {
        out.tag("Sha256", 1);
        out.add(qtvalue::Str, digest);
    };
}

// Runs on the main thread, where Roc values are made.
void answer(const Reply &reply, const Reply::Fill &fill)
{
    QMetaObject::invokeMethod(QCoreApplication::instance(), [reply, fill] { reply(fill); });
}

// Calls `changed` a moment after a file or folder changed, so that saving a
// file in several steps counts as one change. Also watches the folder a file is
// in: programs often save by replacing the file. Lives in a thread of its own.
class Watch : public QObject
{
public:
    // What a file looks like now, to see later whether it changed.
    static QString stamp(const QString &path)
    {
        const QFileInfo info(path);
        return info.exists() ? QString("%1 %2").arg(info.size()).arg(info.lastModified().toMSecsSinceEpoch()) : QString();
    }

    // `before`: the stamp from when watching was asked for. This starts a little
    // later, in another thread, and a change in between counts too.
    Watch(const QString &path, const QString &before, std::function<void()> changed) : m_path(path), m_changed(std::move(changed)), m_files(this), m_delay(this)
    {
        m_folder = QFileInfo(path).isDir();
        m_last = before;
        m_delay.setSingleShot(true);
        m_delay.setInterval(100);
        connect(&m_files, &QFileSystemWatcher::fileChanged, this, [this] { m_delay.start(); });
        connect(&m_files, &QFileSystemWatcher::directoryChanged, this, [this] { m_delay.start(); });
        connect(&m_delay, &QTimer::timeout, this, &Watch::check);
        if (!m_folder)
            m_files.addPath(QFileInfo(path).absolutePath());
        watchPath();
        if (!m_folder)
            m_delay.start();
    }

private:
    void watchPath()
    {
        if (QFileInfo::exists(m_path) && !m_files.files().contains(m_path) && !m_files.directories().contains(m_path))
            m_files.addPath(m_path);
    }
    void check()
    {
        watchPath(); // forgotten when the file was replaced
        const QString now = stamp(m_path);
        if (!m_folder && now == m_last)
            return; // something else in the folder
        m_last = now;
        m_changed();
    }

    QString m_path;
    std::function<void()> m_changed;
    QFileSystemWatcher m_files;
    QTimer m_delay;
    QString m_last;
    bool m_folder = false;
};

class Files : public Service
{
public:
    ~Files() override
    {
        for (const Cancelled &cancelled : std::as_const(m_running))
            *cancelled = true;
        m_workers.waitForDone();
        m_watchThread.quit(); // deletes what is left in `m_watches`
        m_watchThread.wait();
    }

    void start(quint64 id, const qtvalue::Nodes &request, const Reply &reply) override
    {
        size_t pos = 0;
        QByteArray what;
        QVariantList payloads;
        if (!qtvalue::readTag(request, pos, what, payloads) || payloads.isEmpty())
            return;
        if (what == "describe") {
            QStringList paths;
            for (const QVariant &path : payloads[0].toList())
                paths.append(Host::instance()->filePath(path.toString()));
            run(id, reply, [=](const Cancelled &cancelled) { return describe(paths, cancelled); });
            return;
        }
        const QString path = QDir::cleanPath(Host::instance()->filePath(payloads[0].toString()));
        const qint64 limit = payloads.value(1).toLongLong();
        if (what == "list")
            run(id, reply, [=](const Cancelled &cancelled) { return list(path, limit, cancelled); });
        else if (what == "text" || what == "bytes")
            run(id, reply, [=](const Cancelled &) { return read(path, limit, what == "text"); });
        else if (what == "sha256")
            run(id, reply, [=](const Cancelled &cancelled) { return sha256(path, cancelled); });
        else if (what == "watch")
            watch(id, reply, path);
    }

    void stop(quint64 id) override
    {
        if (const Cancelled cancelled = m_running.take(id))
            *cancelled = true;
        if (m_watchThread.isRunning())
            QMetaObject::invokeMethod(m_watches, [watches = m_watches, id] { delete watches->findChild<QObject *>(QString::number(id)); });
    }

private:
    void run(quint64 id, const Reply &reply, const std::function<Reply::Fill(const Cancelled &)> &work)
    {
        const auto cancelled = std::make_shared<std::atomic<bool>>(false);
        m_running.insert(id, cancelled);
        m_workers.start([=] {
            const Reply::Fill fill = work(cancelled);
            if (!*cancelled)
                answer(reply, fill);
        });
    }

    void watch(quint64 id, const Reply &reply, const QString &path)
    {
        if (!m_watchThread.isRunning()) {
            m_watches = new QObject;
            m_watches->moveToThread(&m_watchThread);
            QObject::connect(&m_watchThread, &QThread::finished, m_watches, &QObject::deleteLater);
            m_watchThread.start();
        }
        QMetaObject::invokeMethod(m_watches, [=, before = Watch::stamp(path), watches = m_watches] {
            auto *watch = new Watch(path, before, [=] { answer(reply, [path](qtvalue::Builder &out) { out.add(qtvalue::Str, path); }); });
            watch->setObjectName(QString::number(id));
            watch->setParent(watches);
        });
    }

    QHash<quint64, Cancelled> m_running;
    QThreadPool m_workers;
    QThread m_watchThread;
    QObject *m_watches = nullptr; // the parent of every `Watch`, in that thread
};

} // namespace

std::unique_ptr<Service> makeFiles() { return std::make_unique<Files>(); }
