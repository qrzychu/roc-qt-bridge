#include "Telemetry.h"

#include <QCoreApplication>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QThread>
#include <QTimer>

#include <atomic>

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <winsock2.h>
#include <ws2ipdef.h>
#include <iphlpapi.h>
#include <dxgi1_4.h>
#include <pdh.h>
#include <pdhmsg.h>
#include <psapi.h>
#include <tlhelp32.h>
#include <wrl/client.h>
#endif

namespace {

constexpr int MinInterval = 250;

#ifdef Q_OS_WIN
using Microsoft::WRL::ComPtr;

constexpr int MaxProcesses = 2048;
// Rates and loads need two readings; the first time, they are this far apart.
constexpr int FirstGap = 100;

quint64 ticks(const FILETIME &time) { return (quint64(time.dwHighDateTime) << 32) | time.dwLowDateTime; }

// Windows' own counters, the ones Performance Monitor shows.
class Counters
{
public:
    Counters() : m_open(PdhOpenQueryW(nullptr, 0, &m_query) == ERROR_SUCCESS) {}
    ~Counters()
    {
        if (m_open)
            PdhCloseQuery(m_query);
    }
    Counters(const Counters &) = delete;
    Counters &operator=(const Counters &) = delete;

    // Null if this computer doesn't have it; its values are then 0.
    PDH_HCOUNTER add(const QString &path)
    {
        PDH_HCOUNTER counter = nullptr;
        if (m_open && PdhAddEnglishCounterW(m_query, qUtf16Printable(path), 0, &counter) == ERROR_SUCCESS)
            return counter;
        return nullptr;
    }
    void collect()
    {
        if (m_open)
            PdhCollectQueryData(m_query);
    }
    static double value(PDH_HCOUNTER counter)
    {
        PDH_FMT_COUNTERVALUE found{};
        if (!counter || PdhGetFormattedCounterValue(counter, PDH_FMT_DOUBLE, nullptr, &found) != ERROR_SUCCESS)
            return 0;
        return qMax(0.0, found.doubleValue);
    }
    // The values of a counter with a `*` in its path, by instance.
    static QList<QPair<QString, double>> values(PDH_HCOUNTER counter)
    {
        DWORD size = 0, count = 0;
        if (!counter || PdhGetFormattedCounterArrayW(counter, PDH_FMT_DOUBLE, &size, &count, nullptr) != PDH_STATUS(PDH_MORE_DATA))
            return {};
        std::vector<std::byte> buffer(size);
        auto *items = reinterpret_cast<PDH_FMT_COUNTERVALUE_ITEM_W *>(buffer.data());
        if (PdhGetFormattedCounterArrayW(counter, PDH_FMT_DOUBLE, &size, &count, items) != ERROR_SUCCESS)
            return {};
        QList<QPair<QString, double>> found;
        for (DWORD i = 0; i < count; ++i)
            if (items[i].FmtValue.CStatus == PDH_CSTATUS_VALID_DATA || items[i].FmtValue.CStatus == PDH_CSTATUS_NEW_DATA)
                found.append({QString::fromWCharArray(items[i].szName), items[i].FmtValue.doubleValue});
        return found;
    }

private:
    PDH_HQUERY m_query = nullptr;
    bool m_open;
};

// Takes the measurements. Lives in the thread of `Sampler`, and remembers the
// reading before, because loads and rates are differences.
class Meter
{
public:
    QVariantMap system()
    {
        if (!m_hardware || (m_hardware->factory && !m_hardware->factory->IsCurrent()))
            m_hardware = std::make_unique<Hardware>();
        if (!m_ready) {
            read();
            QThread::msleep(FirstGap);
            m_ready = true;
        }
        const Cpu cpuBefore = m_cpu;
        const Network networkBefore = m_network;
        const quint64 before = m_at;
        read();
        const double seconds = (m_at - before) / 1000.0;
        const auto rate = [seconds](quint64 now, quint64 then) {
            return seconds > 0 && now > then ? qint64((now - then) / seconds) : qint64(0);
        };

        MEMORYSTATUSEX memory{};
        memory.dwLength = sizeof memory;
        GlobalMemoryStatusEx(&memory);
        PERFORMANCE_INFORMATION performance{};
        GetPerformanceInfo(&performance, sizeof performance);

        const quint64 total = m_cpu.total - cpuBefore.total, idle = m_cpu.idle - cpuBefore.idle;
        return {
            {"commit_limit", qint64(performance.CommitLimit * performance.PageSize)},
            {"commit_used", qint64(performance.CommitTotal * performance.PageSize)},
            {"cores", cores()},
            {"cpu", total > 0 && idle <= total ? 100.0 * (total - idle) / total : 0.0},
            {"disk_read", qint64(Counters::value(m_hardware->diskRead))},
            {"disk_write", qint64(Counters::value(m_hardware->diskWrite))},
            {"gpus", gpus()},
            {"memory_total", qint64(memory.ullTotalPhys)},
            {"memory_used", qint64(memory.ullTotalPhys - memory.ullAvailPhys)},
            {"net_in", rate(m_network.in, networkBefore.in)},
            {"net_out", rate(m_network.out, networkBefore.out)},
            {"uptime_ms", qint64(GetTickCount64())},
        };
    }

    QVariantList processes()
    {
        const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if (snapshot == INVALID_HANDLE_VALUE)
            return {};
        const quint64 now = GetTickCount64();
        // All the processor time there was since the last list, in 100 ns.
        const double capacity = (now - m_processesAt) * 10000.0 * GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
        QHash<QPair<DWORD, quint64>, quint64> times;
        QVariantList rows;
        PROCESSENTRY32W entry{};
        entry.dwSize = sizeof entry;
        for (BOOL more = Process32FirstW(snapshot, &entry); more && rows.size() < MaxProcesses; more = Process32NextW(snapshot, &entry)) {
            double cpu = 0;
            PROCESS_MEMORY_COUNTERS_EX memory{};
            DWORD handles = 0;
            // Windows refuses this for protected processes: zeros then.
            if (const HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, entry.th32ProcessID)) {
                FILETIME created, exited, kernel, user;
                if (GetProcessTimes(process, &created, &exited, &kernel, &user)) {
                    // A number is used again, so the start time goes with it.
                    const QPair<DWORD, quint64> key{entry.th32ProcessID, ticks(created)};
                    const quint64 used = ticks(kernel) + ticks(user);
                    if (const auto known = m_processTimes.constFind(key); known != m_processTimes.cend() && used > *known && capacity > 0)
                        cpu = qMin(100.0, 100.0 * (used - *known) / capacity);
                    times.insert(key, used);
                }
                GetProcessMemoryInfo(process, reinterpret_cast<PROCESS_MEMORY_COUNTERS *>(&memory), sizeof memory);
                GetProcessHandleCount(process, &handles);
                CloseHandle(process);
            }
            rows.append(QVariantMap{
                {"cpu", cpu},
                {"handles", qint64(handles)},
                {"name", QString::fromWCharArray(entry.szExeFile)},
                {"pid", qint64(entry.th32ProcessID)},
                {"private_bytes", qint64(memory.PrivateUsage)},
                {"threads", qint64(entry.cntThreads)},
                {"working_set", qint64(memory.WorkingSetSize)},
            });
        }
        CloseHandle(snapshot);
        m_processTimes = times;
        m_processesAt = now;
        return rows;
    }

private:
    struct Cpu
    {
        quint64 idle = 0, total = 0;
    };
    struct Network
    {
        quint64 in = 0, out = 0;
    };
    struct Gpu
    {
        QString name;
        ComPtr<IDXGIAdapter3> adapter;
        PDH_HCOUNTER used;
    };
    struct Hardware
    {
        Counters counters;
        PDH_HCOUNTER diskRead = counters.add("\\PhysicalDisk(_Total)\\Disk Read Bytes/sec");
        PDH_HCOUNTER diskWrite = counters.add("\\PhysicalDisk(_Total)\\Disk Write Bytes/sec");
        PDH_HCOUNTER cores = counters.add("\\Processor Information(*)\\% Processor Time");
        ComPtr<IDXGIFactory1> factory;
        std::vector<Gpu> gpus;

        Hardware()
        {
            if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory))))
                return;
            ComPtr<IDXGIAdapter1> found;
            for (UINT i = 0; factory->EnumAdapters1(i, found.ReleaseAndGetAddressOf()) == S_OK; ++i) {
                DXGI_ADAPTER_DESC1 about{};
                ComPtr<IDXGIAdapter3> adapter;
                if (FAILED(found->GetDesc1(&about)) || (about.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) || FAILED(found.As(&adapter)))
                    continue;
                const QString path = QString("\\GPU Adapter Memory(luid_0x%1_0x%2_phys_0)\\Dedicated Usage")
                                         .arg(quint32(about.AdapterLuid.HighPart), 8, 16, QChar('0'))
                                         .arg(quint32(about.AdapterLuid.LowPart), 8, 16, QChar('0'));
                gpus.push_back({QString::fromWCharArray(about.Description), adapter, counters.add(path)});
            }
        }
    };

    void read()
    {
        m_hardware->counters.collect();
        FILETIME idle{}, kernel{}, user{};
        // Kernel time includes idle time.
        if (GetSystemTimes(&idle, &kernel, &user))
            m_cpu = {ticks(idle), ticks(kernel) + ticks(user)};
        m_at = GetTickCount64();
        m_network = {};
        MIB_IF_TABLE2 *table = nullptr;
        if (GetIfTable2(&table) != NO_ERROR)
            return;
        for (ULONG i = 0; i < table->NumEntries; ++i) {
            const MIB_IF_ROW2 &row = table->Table[i];
            // Windows lists filters and virtual adapters too, which count the
            // same bytes again.
            if (!row.InterfaceAndOperStatusFlags.HardwareInterface || row.InterfaceAndOperStatusFlags.FilterInterface)
                continue;
            m_network.in += row.InOctets;
            m_network.out += row.OutOctets;
        }
        FreeMibTable(table);
    }

    QVariantList cores() const
    {
        // "0,3" is processor 3 of group 0; "_Total" and "0,_Total" are sums.
        QMap<QPair<int, int>, double> byNumber;
        for (const auto &[name, load] : Counters::values(m_hardware->cores)) {
            bool isGroup = false, isNumber = false;
            const QPair<int, int> number{name.section(',', 0, 0).toInt(&isGroup), name.section(',', 1).toInt(&isNumber)};
            if (isGroup && isNumber)
                byNumber.insert(number, qBound(0.0, load, 100.0));
        }
        QVariantList loads;
        for (const double load : byNumber)
            loads.append(load);
        return loads;
    }

    QVariantList gpus() const
    {
        QVariantList found;
        for (const Gpu &gpu : m_hardware->gpus) {
            DXGI_QUERY_VIDEO_MEMORY_INFO info{};
            gpu.adapter->QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &info);
            found.append(QVariantMap{{"budget", qint64(info.Budget)}, {"name", gpu.name}, {"used", qint64(Counters::value(gpu.used))}});
        }
        return found;
    }

    std::unique_ptr<Hardware> m_hardware;
    bool m_ready = false;
    Cpu m_cpu;
    Network m_network;
    quint64 m_at = 0, m_processesAt = 0;
    QHash<QPair<DWORD, quint64>, quint64> m_processTimes;
};
#else
// Not written yet; `Sampler::start` says so.
struct Meter
{
    QVariantMap system() { return {}; }
    QVariantList processes() { return {}; }
};
#endif

// Fixed measurements instead of real ones, for tests: the file in
// ROC_QT_MEASUREMENTS, a list of runs, each a list of samples. Every `start`
// gives the samples of the next run, then nothing more.
QList<QVariantList> fixedRuns()
{
    QFile file(qEnvironmentVariable("ROC_QT_MEASUREMENTS"));
    QList<QVariantList> runs;
    if (file.fileName().isEmpty())
        return runs;
    QJsonParseError error;
    if (file.open(QIODevice::ReadOnly))
        for (const QVariant &run : QJsonDocument::fromJson(file.readAll(), &error).array().toVariantList())
            runs.append(run.toList());
    if (runs.isEmpty())
        qWarning("roc-qt: no measurements in %s: %s", qPrintable(file.fileName()), qPrintable(error.errorString()));
    return runs;
}

// Lives in a thread of its own; everything but the constructor runs there.
class Sampler : public QObject
{
public:
    Sampler() : m_fixed(qEnvironmentVariableIsSet("ROC_QT_MEASUREMENTS")), m_runs(fixedRuns()) {}

    void start(quint64 id, int interval, bool processes, const Reply &reply)
    {
        stop(id);
#ifndef Q_OS_WIN
        // A sample has no place for an error, and one full of zeros would be a lie.
        if (!m_fixed) {
            qWarning("roc-qt: Telemetry is only available on Windows; nothing is measured");
            return;
        }
#endif
        auto *timer = new QTimer(this);
        m_timers.insert(id, timer);
        timer->setInterval(qMax(interval, MinInterval));
        const auto waiting = std::make_shared<std::atomic_bool>(false);
        const auto run = std::make_shared<QVariantList>();
        if (m_fixed && !m_runs.isEmpty())
            *run = m_runs.takeFirst();
        const auto give = [=, this] {
            // Still handling the one before: leave this one out.
            if (waiting->load())
                return;
            QVariantMap sample;
            if (!m_fixed) {
                sample = {{"processes", processes ? m_meter.processes() : QVariantList()}, {"system", m_meter.system()}};
            } else if (!run->isEmpty()) {
                sample = run->takeFirst().toMap();
                if (!processes)
                    sample.insert("processes", QVariantList());
            } else {
                timer->stop();
                return;
            }
            waiting->store(true);
            QMetaObject::invokeMethod(qApp, [reply, sample, waiting] {
                reply([&](qtvalue::Builder &answer) { answer.value(QVariant(sample)); });
                waiting->store(false);
            });
        };
        if (interval > 0) {
            connect(timer, &QTimer::timeout, this, give);
            timer->start();
        }
        give();
    }
    void stop(quint64 id) { delete m_timers.take(id); }

private:
    Meter m_meter;
    const bool m_fixed;
    QList<QVariantList> m_runs;
    QHash<quint64, QTimer *> m_timers;
};

class Telemetry : public Service
{
public:
    Telemetry()
    {
        m_sampler->moveToThread(&m_thread);
        QObject::connect(&m_thread, &QThread::finished, m_sampler, &QObject::deleteLater);
        m_thread.setObjectName("telemetry");
        m_thread.start(QThread::LowPriority);
    }
    ~Telemetry() override
    {
        m_thread.quit();
        m_thread.wait();
    }

    // `Watch(every_ms, processes)`; 0 ms is once.
    void start(quint64 id, const qtvalue::Nodes &request, const Reply &reply) override
    {
        const int interval = int(qMin<qint64>(qtvalue::number(request[1]), 24 * 60 * 60 * 1000));
        const bool processes = qtvalue::number(request[2]) != 0;
        QMetaObject::invokeMethod(m_sampler, [=, sampler = m_sampler] { sampler->start(id, interval, processes, reply); });
    }
    void stop(quint64 id) override
    {
        QMetaObject::invokeMethod(m_sampler, [id, sampler = m_sampler] { sampler->stop(id); });
    }

private:
    QThread m_thread;
    Sampler *m_sampler = new Sampler;
};

} // namespace

std::unique_ptr<Service> makeTelemetry() { return std::make_unique<Telemetry>(); }
