#include "Devices.h"

#include <QCoreApplication>
#include <QRegularExpression>

#include <algorithm>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <optional>
#include <thread>

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <winioctl.h>

#include <initguid.h>

#include <cfgmgr32.h>
#include <devpkey.h>
#include <hidclass.h>
#include <hidsdi.h>
#include <ntddser.h>

namespace {

constexpr DWORD ReplyMs = 500;    // how long to wait for the device to say something
constexpr DWORD ByteGapMs = 50;   // a serial reply is over after this silence
constexpr DWORD DriverMs = 2000;  // more than a transfer takes, on top of its own time limit
constexpr DWORD MaxRead = 4096;
constexpr auto SettleTime = std::chrono::milliseconds(250); // Windows announces one device many times
constexpr auto ShutDownPatience = std::chrono::seconds(2);

// ---- Listing ---------------------------------------------------------------
// Everything comes from what Windows has written down about its devices. No
// device is opened for it, also not "without access", so listing can't
// disturb one.

struct Device
{
    bool serial = false;
    QString address; // COM3, or the path of a HID collection
    QString name;
    int vendor = 0, product = 0, usagePage = 0, usage = 0; // 0: not known

    bool operator==(const Device &) const = default;
};

QStringList interfacesOf(GUID kind)
{
    // The list can grow between the two calls.
    for (int attempt = 0; attempt < 5; ++attempt) {
        ULONG size = 0;
        if (CM_Get_Device_Interface_List_SizeW(&size, &kind, nullptr, CM_GET_DEVICE_INTERFACE_LIST_PRESENT) != CR_SUCCESS)
            return {};
        std::wstring buffer(size, L'\0');
        const CONFIGRET result = CM_Get_Device_Interface_ListW(&kind, nullptr, buffer.data(), size, CM_GET_DEVICE_INTERFACE_LIST_PRESENT);
        if (result == CR_SUCCESS)
            return QString::fromStdWString(buffer).split(QChar(0), Qt::SkipEmptyParts);
        if (result != CR_BUFFER_SMALL)
            return {};
    }
    return {};
}

std::optional<DEVINST> nodeOf(const QString &interfacePath)
{
    wchar_t id[MAX_DEVICE_ID_LEN + 1]{};
    ULONG size = sizeof id;
    DEVPROPTYPE type = 0;
    const std::wstring path = interfacePath.toStdWString();
    DEVINST node = 0;
    if (CM_Get_Device_Interface_PropertyW(path.c_str(), &DEVPKEY_Device_InstanceId, &type, reinterpret_cast<BYTE *>(id), &size, 0) != CR_SUCCESS
        || CM_Locate_DevNodeW(&node, id, CM_LOCATE_DEVNODE_NORMAL) != CR_SUCCESS)
        return std::nullopt;
    return node;
}

// A text, or a list of texts with a line for each.
QString property(DEVINST node, const DEVPROPKEY &key)
{
    DEVPROPTYPE type = 0;
    ULONG size = 0;
    CM_Get_DevNode_PropertyW(node, &key, &type, nullptr, &size, 0);
    if (!size || (type != DEVPROP_TYPE_STRING && type != DEVPROP_TYPE_STRING_LIST))
        return {};
    std::wstring buffer(size / sizeof(wchar_t), L'\0');
    if (CM_Get_DevNode_PropertyW(node, &key, &type, reinterpret_cast<BYTE *>(buffer.data()), &size, 0) != CR_SUCCESS)
        return {};
    return QString::fromStdWString(buffer).split(QChar(0), Qt::SkipEmptyParts).join('\n');
}

// `VID_1209` in the hardware IDs is 0x1209.
int number(const QString &ids, const QString &before)
{
    const auto match = QRegularExpression(before + "([0-9A-F]{4})", QRegularExpression::CaseInsensitiveOption).match(ids);
    return match.hasMatch() ? match.captured(1).toInt(nullptr, 16) : 0;
}

QString portName(DEVINST node)
{
    HKEY key = nullptr;
    if (CM_Open_DevNode_Key(node, KEY_QUERY_VALUE, 0, RegDisposition_OpenExisting, &key, CM_REGISTRY_HARDWARE) != CR_SUCCESS)
        return {};
    wchar_t name[64]{};
    DWORD size = sizeof name;
    const LSTATUS read = RegGetValueW(key, nullptr, L"PortName", RRF_RT_REG_SZ, nullptr, name, &size);
    RegCloseKey(key);
    return read == ERROR_SUCCESS ? QString::fromWCharArray(name).toUpper() : QString();
}

bool isPortName(const QString &name)
{
    static const QRegularExpression pattern("^COM[1-9][0-9]{0,3}$");
    return pattern.match(name).hasMatch();
}

QList<Device> list()
{
    QList<Device> found;
    for (const QString &path : interfacesOf(GUID_DEVINTERFACE_COMPORT)) {
        const auto node = nodeOf(path);
        const QString name = node ? portName(*node) : QString();
        if (!isPortName(name)) // a printer port, for example
            continue;
        const QString ids = property(*node, DEVPKEY_Device_HardwareIds);
        found.append({true, name, property(*node, DEVPKEY_Device_FriendlyName), number(ids, "VID_"), number(ids, "PID_")});
    }
    for (const QString &path : interfacesOf(GUID_DEVINTERFACE_HID)) {
        const auto node = nodeOf(path);
        if (!node)
            continue;
        const QString ids = property(*node, DEVPKEY_Device_HardwareIds);
        QString name = property(*node, DEVPKEY_Device_FriendlyName);
        if (name.isEmpty())
            name = property(*node, DEVPKEY_Device_DeviceDesc);
        // Windows' HID driver adds an ID such as HID_DEVICE_UP:FF00_U:0001.
        found.append({false, path, name, number(ids, "VID_"), number(ids, "PID_"), number(ids, "HID_DEVICE_UP:"),
                      number(ids, "HID_DEVICE_UP:[0-9A-F]{4}_U:")});
    }
    std::sort(found.begin(), found.end(), [](const Device &a, const Device &b) {
        return std::make_tuple(!a.serial, a.address.size(), a.address) < std::make_tuple(!b.serial, b.address.size(), b.address);
    });
    return found;
}

void add(qtvalue::Builder &answer, const QList<Device> &devices)
{
    answer.add(qtvalue::List);
    for (const Device &device : devices) {
        answer.add(qtvalue::Record);
        answer.add(qtvalue::Field, "address");
        answer.add(qtvalue::Str, device.address);
        answer.add(qtvalue::Field, "bus");
        answer.tag(device.serial ? "Serial" : "Hid", 0);
        answer.add(qtvalue::Field, "name");
        answer.add(qtvalue::Str, device.name);
        for (const auto &[field, value] : {std::pair("product", device.product), std::pair("usage", device.usage),
                                           std::pair("usage_page", device.usagePage), std::pair("vendor", device.vendor)}) {
            answer.add(qtvalue::Field, field);
            answer.add(qtvalue::Int, {}, value);
        }
        answer.add(qtvalue::End);
    }
    answer.add(qtvalue::End);
}

// Main thread, later.
void onMain(std::function<void()> work)
{
    QMetaObject::invokeMethod(QCoreApplication::instance(), std::move(work), Qt::QueuedConnection);
}

// What runs for one id, in a thread of its own.
class Worker : public std::enable_shared_from_this<Worker>
{
public:
    explicit Worker(Reply reply) : m_reply(std::move(reply)) {}
    virtual ~Worker() = default;

    void start()
    {
        std::thread([self = shared_from_this()] {
            self->run();
            const std::lock_guard lock(self->m_mutex);
            self->m_done = true;
            self->m_changed.notify_all();
        }).detach();
    }
    virtual void tell(const qtvalue::Nodes &input) = 0;
    virtual void stop()
    {
        const std::lock_guard lock(m_mutex);
        m_stopped = true;
        m_changed.notify_all();
    }
    void waitUntilDone()
    {
        std::unique_lock lock(m_mutex);
        m_changed.wait_for(lock, ShutDownPatience, [this] { return m_done; });
    }

protected:
    virtual void run() = 0;
    void answer(Reply::Fill fill)
    {
        const std::lock_guard lock(m_mutex);
        if (!m_stopped)
            onMain([self = shared_from_this(), fill = std::move(fill)] { self->m_reply(fill); });
    }

    std::mutex m_mutex;
    std::condition_variable m_changed;
    bool m_stopped = false;

private:
    const Reply m_reply; // main thread
    bool m_done = false;
};

// Lists the devices: now, when asked to, and when something was plugged in or
// out.
class Watch : public Worker
{
public:
    using Worker::Worker;

    void tell(const qtvalue::Nodes &) override { again(); }

protected:
    void run() override
    {
        HCMNOTIFICATION registered[2]{};
        const GUID kinds[2]{GUID_DEVINTERFACE_COMPORT, GUID_DEVINTERFACE_HID};
        for (int i = 0; i < 2; ++i) {
            CM_NOTIFY_FILTER filter{};
            filter.cbSize = sizeof filter;
            filter.FilterType = CM_NOTIFY_FILTER_TYPE_DEVICEINTERFACE;
            filter.u.DeviceInterface.ClassGuid = kinds[i];
            CM_Register_Notification(&filter, this, &Watch::changed, &registered[i]);
        }
        std::unique_lock lock(m_mutex);
        while (!m_stopped) {
            m_again = false;
            lock.unlock();
            answer([devices = list()](qtvalue::Builder &out) { add(out, devices); });
            lock.lock();
            m_changed.wait(lock, [this] { return m_stopped || m_again; });
            if (!m_stopped)
                m_changed.wait_for(lock, SettleTime, [this] { return m_stopped; });
        }
        lock.unlock();
        // Waits for a callback that is running, so without the mutex.
        for (HCMNOTIFICATION one : registered)
            if (one)
                CM_Unregister_Notification(one);
    }

private:
    static DWORD CALLBACK changed(HCMNOTIFICATION, PVOID self, CM_NOTIFY_ACTION, PCM_NOTIFY_EVENT_DATA, DWORD)
    {
        static_cast<Watch *>(self)->again();
        return ERROR_SUCCESS;
    }
    void again()
    {
        const std::lock_guard lock(m_mutex);
        m_again = true;
        m_changed.notify_all();
    }

    bool m_again = false;
};

// ---- Talking to one ----------------------------------------------------------

// A tag of `Devices.Problem`. `detail` is for Other.
struct Problem
{
    QString tag;
    QString detail;
};

struct Result
{
    std::optional<Problem> problem;
    bool timedOut = false;
    QByteArray bytes;
};

Problem problemOf(DWORD code, bool opening)
{
    switch (code) {
    case ERROR_FILE_NOT_FOUND:
    case ERROR_PATH_NOT_FOUND:
        return {"NotFound", {}};
    case ERROR_ACCESS_DENIED: // how Windows says that a port is open elsewhere
        return {opening ? "Busy" : "Disconnected", {}};
    case ERROR_SHARING_VIOLATION:
        return {"Busy", {}};
    case ERROR_INVALID_PARAMETER:
        return {"InvalidSettings", {}};
    case ERROR_GEN_FAILURE:
    case ERROR_BAD_COMMAND:
    case ERROR_OPERATION_ABORTED:
    case ERROR_DEVICE_NOT_CONNECTED:
    case ERROR_DEVICE_REMOVED:
    case ERROR_NO_SUCH_DEVICE:
    case ERROR_INVALID_HANDLE:
    case ERROR_BROKEN_PIPE:
        return {"Disconnected", {}};
    default:
        return {"Other", QString("Windows error %1").arg(code)};
    }
}

// Reads and writes that can be stopped and have a time limit.
class Channel
{
public:
    Channel() : m_stop(CreateEventW(nullptr, TRUE, FALSE, nullptr)), m_event(CreateEventW(nullptr, TRUE, FALSE, nullptr)) {}
    ~Channel()
    {
        close();
        CloseHandle(m_event);
        CloseHandle(m_stop);
    }
    Channel(const Channel &) = delete;
    Channel &operator=(const Channel &) = delete;

    HANDLE file() const { return m_file; }
    void attach(HANDLE file) { m_file = file; }
    void close()
    {
        if (m_file != INVALID_HANDLE_VALUE)
            CloseHandle(std::exchange(m_file, INVALID_HANDLE_VALUE));
    }
    // From any thread: what runs now ends, and nothing new starts.
    void stop() { SetEvent(m_stop); }

    Result read(DWORD size, DWORD ms)
    {
        QByteArray buffer(size, '\0');
        return transfer(ms, buffer, [&](OVERLAPPED *o) { return ReadFile(m_file, buffer.data(), size, nullptr, o); });
    }
    Result write(const QByteArray &bytes, DWORD ms)
    {
        QByteArray unused;
        Result result = transfer(ms, unused, [&](OVERLAPPED *o) {
            return WriteFile(m_file, bytes.constData(), static_cast<DWORD>(bytes.size()), nullptr, o);
        });
        if (!result.problem && (result.timedOut || m_count != static_cast<DWORD>(bytes.size())))
            result = {Problem{"Other", QString("only %1 of %2 bytes were sent in time").arg(m_count).arg(bytes.size())}, false, {}};
        return result;
    }
    // `buffer` is what the device gets, or where its answer goes.
    Result control(DWORD code, QByteArray buffer, bool sends, DWORD ms)
    {
        const DWORD size = static_cast<DWORD>(buffer.size());
        return transfer(ms, buffer, [&](OVERLAPPED *o) {
            return sends ? DeviceIoControl(m_file, code, buffer.data(), size, nullptr, 0, nullptr, o)
                         : DeviceIoControl(m_file, code, buffer.data(), size, buffer.data(), size, nullptr, o);
        });
    }

private:
    template <typename Begin>
    Result transfer(DWORD ms, QByteArray &buffer, Begin begin)
    {
        OVERLAPPED overlapped{};
        overlapped.hEvent = m_event;
        ResetEvent(m_event);
        m_count = 0;
        if (!begin(&overlapped) && GetLastError() != ERROR_IO_PENDING)
            return {problemOf(GetLastError(), false), false, {}};
        const HANDLE events[]{m_event, m_stop};
        const bool ours = WaitForMultipleObjects(2, events, FALSE, ms) != WAIT_OBJECT_0;
        if (ours)
            CancelIoEx(m_file, &overlapped);
        // Until this returns Windows may still use the buffer. It can also
        // have finished just before it was cancelled.
        if (!GetOverlappedResult(m_file, &overlapped, &m_count, TRUE)) {
            if (ours && GetLastError() == ERROR_OPERATION_ABORTED)
                return {std::nullopt, true, {}};
            return {problemOf(GetLastError(), false), false, {}};
        }
        return {std::nullopt, false, buffer.left(m_count)};
    }

    HANDLE m_stop, m_event, m_file = INVALID_HANDLE_VALUE;
    DWORD m_count = 0;
};

// One open port or HID collection. NOT TRIED WITH HARDWARE: written from the
// documentation of the Windows API.
class Connection : public Worker
{
public:
    Connection(Reply reply, const QVariantMap &target) : Worker(std::move(reply)), m_target(target) {}

    void tell(const qtvalue::Nodes &input) override
    {
        size_t pos = 1;
        Command command{roc::strToQString(qtvalue::text(input[0])), {}};
        if (qtvalue::kind(input[0]) == qtvalue::Tag && qtvalue::number(input[0]) == 1) {
            const QVariant payload = qtvalue::read(input, pos);
            if (payload.metaType().id() == QMetaType::QVariantList)
                for (const QVariant &byte : payload.toList())
                    command.bytes.append(static_cast<char>(byte.toInt()));
            else
                command.bytes.append(static_cast<char>(payload.toInt()));
        }
        const std::lock_guard lock(m_mutex);
        m_commands.push_back(command);
        m_changed.notify_all();
    }

    void stop() override
    {
        Worker::stop();
        m_channel.stop();
        const std::lock_guard lock(m_mutex);
        if (m_channel.file() != INVALID_HANDLE_VALUE)
            CancelIoEx(m_channel.file(), nullptr); // FlushFileBuffers
    }

protected:
    void run() override
    {
        const auto problem = m_target.contains("SerialPort") ? openPort(m_target["SerialPort"].toMap())
                                                             : openHid(m_target["HidDevice"].toString());
        if (problem)
            report("Failed", *problem);
        else
            report("Opened");
        std::unique_lock lock(m_mutex);
        while (!problem) {
            m_changed.wait(lock, [this] { return m_stopped || !m_commands.empty(); });
            if (m_stopped)
                break;
            const Command command = std::move(m_commands.front());
            m_commands.pop_front();
            lock.unlock();
            perform(command);
            lock.lock();
        }
        m_channel.close();
    }

private:
    struct Command
    {
        QString what;
        QByteArray bytes;
    };

    void report(const QString &tag)
    {
        answer([tag](qtvalue::Builder &out) { out.tag(tag, 0); });
    }
    void report(const QString &, const Problem &problem)
    {
        answer([problem](qtvalue::Builder &out) {
            out.tag("Failed", 1);
            out.tag(problem.tag, problem.tag == "Other" ? 1 : 0);
            if (problem.tag == "Other")
                out.add(qtvalue::Str, problem.detail);
        });
    }
    void report(const Result &result, bool received)
    {
        if (result.problem)
            report("Failed", *result.problem);
        else if (result.timedOut || (received && result.bytes.isEmpty()))
            report("TimedOut");
        else if (!received)
            report("Done");
        else
            answer([bytes = result.bytes](qtvalue::Builder &out) {
                out.tag("Received", 1);
                out.add(qtvalue::List);
                for (const char byte : bytes)
                    out.add(qtvalue::Int, {}, static_cast<quint8>(byte));
                out.add(qtvalue::End);
            });
    }

    std::optional<Problem> openFile(const QString &path, DWORD share)
    {
        const HANDLE file = CreateFileW(path.toStdWString().c_str(), GENERIC_READ | GENERIC_WRITE, share, nullptr, OPEN_EXISTING,
                                        FILE_FLAG_OVERLAPPED, nullptr);
        if (file == INVALID_HANDLE_VALUE)
            return problemOf(GetLastError(), true);
        const std::lock_guard lock(m_mutex);
        m_channel.attach(file);
        return std::nullopt;
    }

    std::optional<Problem> openPort(const QVariantMap &settings)
    {
        const QString name = settings["port"].toString();
        const int bits = settings["data_bits"].toInt();
        const QString parity = settings["parity"].toString(), stops = settings["stop_bits"].toString(), flow = settings["flow"].toString();
        // 1.5 stop bits only go with 5 data bits, and 2 don't (see DCB).
        if (!isPortName(name) || settings["baud"].toUInt() == 0 || bits < 5 || bits > 8 || (stops == "OnePointFive" && bits != 5)
            || (stops == "Two" && bits == 5))
            return Problem{"InvalidSettings", {}};
        if (const auto problem = openFile(R"(\\.\)" + name, 0)) // ports can't be shared
            return problem;

        DCB dcb{};
        dcb.DCBlength = sizeof dcb;
        if (!GetCommState(m_channel.file(), &dcb))
            return problemOf(GetLastError(), false);
        dcb.BaudRate = settings["baud"].toUInt();
        dcb.ByteSize = static_cast<BYTE>(bits);
        dcb.Parity = parity == "Odd" ? ODDPARITY : parity == "Even" ? EVENPARITY : NOPARITY;
        dcb.StopBits = stops == "Two" ? TWOSTOPBITS : stops == "OnePointFive" ? ONE5STOPBITS : ONESTOPBIT;
        dcb.fBinary = TRUE;
        dcb.fParity = dcb.Parity != NOPARITY;
        dcb.fOutxCtsFlow = flow == "RtsCts";
        dcb.fOutxDsrFlow = FALSE;
        dcb.fDsrSensitivity = FALSE;
        dcb.fDtrControl = settings["dtr"].toBool() ? DTR_CONTROL_ENABLE : DTR_CONTROL_DISABLE;
        dcb.fRtsControl = flow == "RtsCts" ? RTS_CONTROL_HANDSHAKE : settings["rts"].toBool() ? RTS_CONTROL_ENABLE : RTS_CONTROL_DISABLE;
        dcb.fOutX = dcb.fInX = flow == "XonXoff";
        dcb.XonChar = 17;
        dcb.XoffChar = 19;
        dcb.fErrorChar = FALSE;
        dcb.fNull = FALSE;
        dcb.fAbortOnError = FALSE;
        if (!SetCommState(m_channel.file(), &dcb))
            return problemOf(GetLastError(), false);

        // A read ends when nothing came for ReplyMs, or when what came stops
        // for ByteGapMs. A byte takes at most 12 bits on the line.
        COMMTIMEOUTS timeouts{};
        timeouts.ReadIntervalTimeout = ByteGapMs;
        timeouts.ReadTotalTimeoutConstant = ReplyMs;
        timeouts.WriteTotalTimeoutMultiplier = m_msPerByte = 12 * 1000 / dcb.BaudRate + 1;
        timeouts.WriteTotalTimeoutConstant = ReplyMs;
        if (!SetCommTimeouts(m_channel.file(), &timeouts))
            return problemOf(GetLastError(), false);
        m_readSize = MaxRead;
        m_readMs = ReplyMs + DriverMs;
        return std::nullopt;
    }

    std::optional<Problem> openHid(const QString &path)
    {
        // Only what Windows lists as a HID device, never any other path.
        const QList<Device> devices = list();
        if (std::none_of(devices.begin(), devices.end(), [&](const Device &d) { return !d.serial && d.address == path; }))
            return Problem{"NotFound", {}};
        if (const auto problem = openFile(path, FILE_SHARE_READ | FILE_SHARE_WRITE))
            return problem;
        PHIDP_PREPARSED_DATA data = nullptr;
        HIDP_CAPS sizes{};
        if (!HidD_GetPreparsedData(m_channel.file(), &data))
            return problemOf(GetLastError(), false);
        const NTSTATUS status = HidP_GetCaps(data, &sizes);
        HidD_FreePreparsedData(data);
        if (status != HIDP_STATUS_SUCCESS)
            return Problem{"Other", "can't read what reports it has"};
        m_hid = true;
        m_readSize = sizes.InputReportByteLength;
        m_writeSize = sizes.OutputReportByteLength;
        m_featureSize = sizes.FeatureReportByteLength;
        m_readMs = ReplyMs;
        return std::nullopt;
    }

    void perform(const Command &command)
    {
        const bool feature = command.what == "GetFeature" || command.what == "SetFeature";
        if (feature && m_featureSize == 0)
            return report("Failed", {"Unsupported", {}});
        if (command.what == "GetFeature") {
            QByteArray buffer(m_featureSize, '\0');
            buffer[0] = command.bytes.isEmpty() ? 0 : command.bytes[0];
            return report(m_channel.control(IOCTL_HID_GET_FEATURE, buffer, false, DriverMs), true);
        }
        if (command.what == "SetFeature") {
            if (command.bytes.size() != m_featureSize)
                return report("Failed", {"WrongReportSize", {}});
            return report(m_channel.control(IOCTL_HID_SET_FEATURE, command.bytes, true, DriverMs), false);
        }
        if (command.what == "Flush") {
            if (m_hid)
                return report("Failed", {"Unsupported", {}});
            if (!FlushFileBuffers(m_channel.file()))
                return report("Failed", problemOf(GetLastError(), false));
            return report("Done");
        }
        if (command.what == "Write" || command.what == "Exchange") {
            if (m_hid && m_writeSize == 0)
                return report("Failed", {"Unsupported", {}});
            if (m_hid && command.bytes.size() != m_writeSize)
                return report("Failed", {"WrongReportSize", {}});
            const DWORD ms = m_hid ? DriverMs : ReplyMs + DriverMs + m_msPerByte * static_cast<DWORD>(command.bytes.size());
            const Result written = m_channel.write(command.bytes, ms);
            if (written.problem || command.what == "Write")
                return report(written, false);
        }
        if (m_readSize == 0)
            return report("Failed", {"Unsupported", {}});
        report(m_channel.read(m_readSize, m_readMs), true);
    }

    const QVariantMap m_target;
    Channel m_channel;
    std::deque<Command> m_commands; // under the mutex
    bool m_hid = false;
    DWORD m_readSize = 0, m_readMs = 0, m_msPerByte = 0;
    qsizetype m_writeSize = 0, m_featureSize = 0; // of a HID report, with its ID
};

class Devices : public Service
{
public:
    ~Devices() override
    {
        for (const std::weak_ptr<Worker> &worker : m_all)
            if (const auto running = worker.lock())
                running->waitUntilDone();
    }

    // "Watch", `SerialPort(settings)` or `HidDevice(path)`.
    void start(quint64 id, const qtvalue::Nodes &request, const Reply &reply) override
    {
        size_t pos = 0;
        const QVariant what = qtvalue::read(request, pos);
        std::shared_ptr<Worker> worker;
        if (what.metaType().id() == QMetaType::QString)
            worker = std::make_shared<Watch>(reply);
        else
            worker = std::make_shared<Connection>(reply, what.toMap());
        m_workers.insert(id, worker);
        std::erase_if(m_all, [](const std::weak_ptr<Worker> &old) { return old.expired(); });
        m_all.push_back(worker);
        worker->start();
    }
    void tell(quint64 id, const qtvalue::Nodes &input) override
    {
        if (const auto worker = m_workers.value(id))
            worker->tell(input);
    }
    void stop(quint64 id) override
    {
        if (const auto worker = m_workers.take(id))
            worker->stop();
    }

private:
    QHash<quint64, std::shared_ptr<Worker>> m_workers;
    std::vector<std::weak_ptr<Worker>> m_all; // also those that are still ending
};

} // namespace

std::unique_ptr<Service> makeDevices() { return std::make_unique<Devices>(); }
