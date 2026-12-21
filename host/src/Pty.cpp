#include "Pty.h"

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QStandardPaths>
#include <QStringDecoder>
#include <QTimer>

#include <condition_variable>
#include <deque>
#include <mutex>
#include <optional>
#include <thread>

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

namespace {

constexpr qsizetype ChunkSize = 64 * 1024;    // the most one message to Roc carries
constexpr qsizetype BufferSize = 1024 * 1024; // then the program has to wait
constexpr int FrameMs = 16;                   // the least time between two messages
constexpr auto ShutDownPatience = std::chrono::seconds(2);

class Handle
{
public:
    explicit Handle(HANDLE handle = nullptr) : m_handle(handle) {}
    ~Handle() { close(); }
    Handle(const Handle &) = delete;
    Handle &operator=(const Handle &) = delete;

    HANDLE get() const { return m_handle; }
    HANDLE *out() { return &m_handle; }
    void close()
    {
        if (m_handle)
            CloseHandle(m_handle);
        m_handle = nullptr;
    }

private:
    HANDLE m_handle;
};

// As CommandLineToArgvW and the C runtime take it apart again.
QString quoted(const QString &argument)
{
    if (!argument.isEmpty() && !argument.contains(' ') && !argument.contains('\t') && !argument.contains('"'))
        return argument;
    QString out = "\"";
    int backslashes = 0;
    for (const QChar c : argument) {
        if (c == '\\') {
            ++backslashes;
            continue;
        }
        // Backslashes only count in front of a quote.
        out += QString(c == '"' ? 2 * backslashes + 1 : backslashes, '\\') + c;
        backslashes = 0;
    }
    return out + QString(2 * backslashes, '\\') + '"';
}

QString windowsError(DWORD code)
{
    wchar_t *text = nullptr;
    const DWORD length = FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
                                        nullptr, code, 0, reinterpret_cast<wchar_t *>(&text), 0, nullptr);
    const QString message = QString::fromWCharArray(text, length).trimmed();
    LocalFree(text);
    return message.isEmpty() ? QString("error %1").arg(code) : message;
}

struct Command
{
    QString program;
    QStringList arguments;
    QString folder;
    COORD size;
};

// One program. It and everything it starts are in a job that Windows ends with
// the last handle to it: so also when the app crashes or is killed.
//
// `run` has a thread that starts the program and waits for it, with one to read
// and one to write. Nothing here waits on the main thread.
class Session : public std::enable_shared_from_this<Session>
{
public:
    Session(Command command, Reply reply) : m_command(std::move(command)), m_reply(std::move(reply)) {}

    void start()
    {
        std::thread([self = shared_from_this()] {
            self->run();
            const std::lock_guard lock(self->m_mutex);
            self->m_done = true;
            self->m_changed.notify_all();
        }).detach();
    }

    void write(const QByteArray &bytes)
    {
        const std::lock_guard lock(m_mutex);
        m_input.push_back({bytes, {}});
        m_changed.notify_all();
    }

    void resize(COORD size)
    {
        const std::lock_guard lock(m_mutex);
        // While a window is dragged only the last size matters.
        if (!m_input.empty() && m_input.back().size)
            m_input.back().size = size;
        else
            m_input.push_back({{}, size});
        m_changed.notify_all();
    }

    // Ends the program; what it wrote and that it ended are still reported.
    void kill()
    {
        const std::lock_guard lock(m_mutex);
        m_killed = true;
        if (m_job.get())
            TerminateJobObject(m_job.get(), 1);
    }

    // Ends it and reports nothing more.
    void close()
    {
        kill();
        const std::lock_guard lock(m_mutex);
        m_closed = true;
        m_changed.notify_all();
    }

    void waitUntilDone()
    {
        std::unique_lock lock(m_mutex);
        m_changed.wait_for(lock, ShutDownPatience, [this] { return m_done; });
    }

private:
    struct Input
    {
        QByteArray bytes;
        std::optional<COORD> size;
    };

    void run()
    {
        Handle inputRead, inputWrite, outputRead, outputWrite, process;
        HPCON console = nullptr;
        if (!CreatePipe(inputRead.out(), inputWrite.out(), nullptr, 0) || !CreatePipe(outputRead.out(), outputWrite.out(), nullptr, 0))
            return finish("Failed", windowsError(GetLastError()));
        const HRESULT made = CreatePseudoConsole(m_command.size, inputRead.get(), outputWrite.get(), 0, &console);
        if (FAILED(made))
            return finish("Failed", windowsError(static_cast<DWORD>(made)));
        // The console has its own handles to these. With ours open, reading
        // would never end.
        inputRead.close();
        outputWrite.close();

        std::thread reader([&] { read(outputRead.get()); });
        const DWORD problem = launch(console, process);
        if (problem) {
            ClosePseudoConsole(console);
            reader.join();
            return finish(problem == ERROR_FILE_NOT_FOUND ? "NotFound" : "Failed", windowsError(problem));
        }
        std::thread writer([&] { writeInput(inputWrite.get(), console); });

        WaitForSingleObject(process.get(), INFINITE);
        DWORD code = 0;
        GetExitCodeProcess(process.get(), &code);
        TerminateJobObject(m_job.get(), 1); // what it left running

        {
            const std::lock_guard lock(m_mutex);
            m_stopWriting = true;
            m_changed.notify_all();
        }
        // It may be stuck in WriteFile, if nobody read what it wrote.
        while (WaitForSingleObject(writer.native_handle(), 10) == WAIT_TIMEOUT)
            CancelSynchronousIo(writer.native_handle());
        writer.join();
        // Sends the last output, and can wait until it has been read.
        ClosePseudoConsole(console);
        reader.join();
        finish("Exited", static_cast<int>(code));
    }

    // 0, or the Windows error.
    DWORD launch(HPCON console, Handle &process)
    {
        const QString program = QStandardPaths::findExecutable(m_command.program);
        if (program.isEmpty())
            return ERROR_FILE_NOT_FOUND;
        QStringList words{quoted(QDir::toNativeSeparators(program))};
        for (const QString &argument : m_command.arguments)
            words.append(quoted(argument));
        std::wstring line = words.join(' ').toStdWString();
        const std::wstring application = QDir::toNativeSeparators(program).toStdWString();
        const std::wstring folder = QDir::toNativeSeparators(m_command.folder).toStdWString();

        HANDLE job = CreateJobObjectW(nullptr, nullptr);
        if (!job)
            return GetLastError();
        {
            const std::lock_guard lock(m_mutex);
            *m_job.out() = job;
        }
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits))
            return GetLastError();

        SIZE_T size = 0;
        InitializeProcThreadAttributeList(nullptr, 2, 0, &size);
        std::vector<char> memory(size);
        const auto attributes = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(memory.data());
        if (!InitializeProcThreadAttributeList(attributes, 2, 0, &size))
            return GetLastError();
        // In the job from its first instruction on.
        DWORD problem = 0;
        if (!UpdateProcThreadAttribute(attributes, 0, PROC_THREAD_ATTRIBUTE_JOB_LIST, &job, sizeof job, nullptr, nullptr)
            || !UpdateProcThreadAttribute(attributes, 0, PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE, console, sizeof console, nullptr, nullptr))
            problem = GetLastError();
        if (!problem) {
            STARTUPINFOEXW startup{};
            startup.StartupInfo.cb = sizeof startup;
            // Without this it would write to the app's own output, if that goes
            // to a file or a pipe, instead of the console.
            startup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
            startup.lpAttributeList = attributes;
            PROCESS_INFORMATION info{};
            if (CreateProcessW(application.c_str(), line.data(), nullptr, nullptr, FALSE, EXTENDED_STARTUPINFO_PRESENT, nullptr,
                               folder.c_str(), &startup.StartupInfo, &info)) {
                *process.out() = info.hProcess;
                CloseHandle(info.hThread);
            } else {
                problem = GetLastError();
            }
        }
        DeleteProcThreadAttributeList(attributes);
        if (!problem) {
            const std::lock_guard lock(m_mutex);
            if (m_killed)
                TerminateJobObject(job, 1); // closed while it was starting
            else
                m_started = true;
            post();
        }
        return problem;
    }

    void read(HANDLE pipe)
    {
        // Keeps the start of a character that the next read completes.
        QStringDecoder decode(QStringDecoder::Utf8);
        char bytes[16 * 1024];
        DWORD count = 0;
        while (ReadFile(pipe, bytes, sizeof bytes, &count, nullptr) && count > 0) {
            const QString text = decode(QByteArrayView(bytes, count));
            std::unique_lock lock(m_mutex);
            m_changed.wait(lock, [this] { return m_closed || m_output.size() < BufferSize; });
            if (m_closed)
                continue; // read on, or closing the console would wait forever
            m_output += text;
            post();
        }
    }

    void writeInput(HANDLE pipe, HPCON console)
    {
        std::unique_lock lock(m_mutex);
        while (true) {
            m_changed.wait(lock, [this] { return m_stopWriting || !m_input.empty(); });
            if (m_stopWriting)
                return;
            const Input input = std::move(m_input.front());
            m_input.pop_front();
            lock.unlock();
            if (input.size)
                ResizePseudoConsole(console, *input.size);
            DWORD written = 0;
            for (qsizetype at = 0; at < input.bytes.size(); at += written)
                if (!WriteFile(pipe, input.bytes.constData() + at, static_cast<DWORD>(input.bytes.size() - at), &written, nullptr) || !written)
                    break;
            lock.lock();
        }
    }

    void finish(const QString &tag, const QVariant &payload)
    {
        const std::lock_guard lock(m_mutex);
        m_ending = {tag, payload};
        post();
    }

    // With the mutex locked: has `deliver` run on the main thread.
    void post()
    {
        if (m_posted || m_closed)
            return;
        m_posted = true;
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self = shared_from_this()] { self->deliver(); }, Qt::QueuedConnection);
    }

    // Main thread: passes on what there is, not more often than the screen
    // can show it.
    void deliver()
    {
        QString text;
        bool started = false;
        std::optional<std::pair<QString, QVariant>> ending;
        {
            const std::lock_guard lock(m_mutex);
            if (m_closed)
                return;
            if (m_sinceLast.isValid() && m_sinceLast.elapsed() < FrameMs)
                return again(FrameMs - static_cast<int>(m_sinceLast.elapsed()));
            m_sinceLast.start();
            started = std::exchange(m_started, false);
            qsizetype size = qMin(m_output.size(), ChunkSize);
            if (size < m_output.size() && m_output[size - 1].isHighSurrogate())
                --size;
            text = m_output.left(size);
            m_output.remove(0, size);
            if (m_output.isEmpty()) {
                ending = std::exchange(m_ending, std::nullopt);
                m_posted = false;
            } else {
                again(0);
            }
            m_changed.notify_all(); // there is room again
        }
        if (started)
            m_reply([](qtvalue::Builder &answer) { answer.tag("Started", 0); });
        if (!text.isEmpty())
            m_reply([&](qtvalue::Builder &answer) {
                answer.tag("Output", 1);
                answer.add(qtvalue::Str, text);
            });
        if (ending)
            m_reply([&](qtvalue::Builder &answer) {
                answer.tag(ending->first, ending->first == "NotFound" ? 0 : 1);
                if (ending->first != "NotFound")
                    answer.value(ending->second);
            });
    }

    void again(int ms)
    {
        QTimer::singleShot(ms, QCoreApplication::instance(), [self = shared_from_this()] { self->deliver(); });
    }

    const Command m_command;
    const Reply m_reply;          // main thread
    QElapsedTimer m_sinceLast;    // main thread

    std::mutex m_mutex; // for everything below
    std::condition_variable m_changed;
    Handle m_job;
    std::deque<Input> m_input;
    QString m_output;
    std::optional<std::pair<QString, QVariant>> m_ending;
    bool m_started = false, m_posted = false, m_killed = false, m_closed = false, m_stopWriting = false, m_done = false;
};

COORD sizeOf(const QVariantMap &from)
{
    const auto bounded = [&](const char *field) { return static_cast<SHORT>(qBound(1, from[field].toInt(), 1000)); };
    return {bounded("columns"), bounded("rows")};
}

class Pty : public Service
{
public:
    ~Pty() override
    {
        // All were told to end; give them the time to do it properly.
        for (const std::weak_ptr<Session> &session : m_all)
            if (const auto running = session.lock())
                running->waitUntilDone();
    }

    void start(quint64 id, const qtvalue::Nodes &request, const Reply &reply) override
    {
        size_t pos = 0;
        const QVariantMap map = qtvalue::read(request, pos).toMap();
        Command command{map["program"].toString(), map["arguments"].toStringList(), map["folder"].toString(), sizeOf(map)};
        if (command.folder.isEmpty())
            command.folder = QDir::homePath();
        const auto session = std::make_shared<Session>(command, reply);
        m_sessions.insert(id, session);
        std::erase_if(m_all, [](const std::weak_ptr<Session> &old) { return old.expired(); });
        m_all.push_back(session);
        session->start();
    }

    // `Write(text)`, `Resize({ columns, rows })` or `Kill`.
    void tell(quint64 id, const qtvalue::Nodes &input) override
    {
        const auto session = m_sessions.value(id);
        if (!session)
            return;
        size_t pos = 1;
        const QString what = roc::strToQString(qtvalue::text(input[0]));
        if (what == "Write")
            session->write(qtvalue::read(input, pos).toString().toUtf8());
        else if (what == "Resize")
            session->resize(sizeOf(qtvalue::read(input, pos).toMap()));
        else if (what == "Kill")
            session->kill();
    }

    void stop(quint64 id) override
    {
        if (const auto session = m_sessions.take(id))
            session->close();
    }

private:
    QHash<quint64, std::shared_ptr<Session>> m_sessions;
    std::vector<std::weak_ptr<Session>> m_all; // also those that are still ending
};

} // namespace

std::unique_ptr<Service> makePty() { return std::make_unique<Pty>(); }
