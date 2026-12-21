#include "Clipboard.h"

#include <QBuffer>
#include <QClipboard>
#include <QCoreApplication>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImage>
#include <QMimeData>
#include <QThreadPool>

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#endif

namespace {

constexpr qsizetype MaxText = 1024 * 1024;
constexpr qsizetype MaxImage = 32 * 1024 * 1024; // as PNG

// UI tests have a clipboard of their own, inside the app. Never ask Windows
// about the real one then.
bool isSystemClipboard()
{
#ifdef Q_OS_WIN
    return QGuiApplication::platformName() == QLatin1String("windows");
#else
    return QGuiApplication::platformName() != QLatin1String("offscreen");
#endif
}

#ifdef Q_OS_WIN
// Password managers and the like ask clipboard histories to leave a copy alone.
// https://learn.microsoft.com/windows/win32/dataxchg/clipboard-formats#cloud-clipboard-and-clipboard-history-formats
bool wantsPrivacy()
{
    static const UINT exclude = RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing");
    static const UINT history = RegisterClipboardFormatW(L"CanIncludeInClipboardHistory");
    if (IsClipboardFormatAvailable(exclude))
        return true;
    if (!IsClipboardFormatAvailable(history))
        return false;
    // Only 0 says no. If it can't be read, leave the copy alone.
    bool allowed = false;
    if (OpenClipboard(nullptr)) {
        if (const HANDLE data = GetClipboardData(history); data && GlobalSize(data) >= sizeof(DWORD)) {
            if (const void *value = GlobalLock(data)) {
                allowed = *static_cast<const DWORD *>(value) != 0;
                GlobalUnlock(data);
            }
        }
        CloseClipboard();
    }
    return !allowed;
}

// "notepad.exe", or "" if it isn't known.
QString ownerApp()
{
    DWORD process = 0;
    const HWND owner = GetClipboardOwner();
    if (!owner || !GetWindowThreadProcessId(owner, &process))
        return {};
    const HANDLE handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, process);
    if (!handle)
        return {};
    wchar_t path[1024];
    DWORD size = 1024;
    const bool ok = QueryFullProcessImageNameW(handle, 0, path, &size);
    CloseHandle(handle);
    return ok ? QFileInfo(QString::fromWCharArray(path, static_cast<int>(size))).fileName() : QString();
}
#else
// What KDE's clipboard history and its password managers agreed on.
bool wantsPrivacy()
{
    const QMimeData *data = QGuiApplication::clipboard()->mimeData();
    return data && data->data("x-kde-passwordManagerHint") == "secret";
}

QString ownerApp() { return {}; } // X11 and Wayland have no reliable way to ask
#endif

// What is on the clipboard (`Clipboard.Copied`).
struct Content
{
    QString tag, value;
    QImage image; // becomes `value` in another thread
    QString source;
    bool html = false, own = false;
};

void encodeImage(Content &content)
{
    QByteArray png;
    QBuffer buffer(&png);
    // 80: hardly any compression, which is much faster.
    const bool ok = content.image.save(&buffer, "PNG", 80) && png.size() <= MaxImage;
    content.image = {};
    if (ok)
        content.value = QStringLiteral("data:image/png;base64,") + QString::fromLatin1(png.toBase64());
    else
        content.tag = "TooLarge";
}

class Clipboard : public Service
{
public:
    Clipboard() { m_encoder.setMaxThreadCount(1); }
    ~Clipboard() override { m_encoder.waitForDone(); }

    // "read", or `write(text)`.
    void call(const qtvalue::Nodes &request, qtvalue::Builder &answer) override
    {
        size_t pos = 1;
        if (qtvalue::kind(request[0]) == qtvalue::Tag) {
            m_written = qtvalue::read(request, pos).toString();
            m_writing = true;
            QGuiApplication::clipboard()->setText(m_written);
            m_writing = false;
        }
        answer.add(qtvalue::Str, QGuiApplication::clipboard()->text());
    }

    // Without a request, for the text only; else for everything.
    void start(quint64 id, const qtvalue::Nodes &request, const Reply &reply) override
    {
        QClipboard *clipboard = QGuiApplication::clipboard();
        if (request.count > 0) {
            m_watching.insert(id, QObject::connect(clipboard, &QClipboard::dataChanged, clipboard, [this, reply] { send(reply); }));
            return;
        }
        m_watching.insert(id, QObject::connect(clipboard, &QClipboard::dataChanged, clipboard, [reply, clipboard] {
            reply([&](qtvalue::Builder &answer) { answer.add(qtvalue::Str, clipboard->text()); });
        }));
    }

    void stop(quint64 id) override { QObject::disconnect(m_watching.take(id)); }

private:
    Content read() const
    {
        Content content;
        const bool system = isSystemClipboard();
        if (system) {
            if (wantsPrivacy()) {
                content.tag = "Private";
                return content;
            }
            content.source = ownerApp();
        }
        const QClipboard *clipboard = QGuiApplication::clipboard();
        const QMimeData *data = clipboard->mimeData();
        content.tag = "Other";
        if (!data)
            return content;
        content.html = data->hasHtml();
        // Not `hasText`: that is true for files too.
        if (data->hasFormat("text/plain")) {
            content.value = data->text();
            content.own = content.value == m_written && (m_writing || (system && clipboard->ownsClipboard()));
            content.tag = content.value.size() > MaxText ? "TooLarge" : "Text";
        } else if (data->hasImage()) {
            content.image = clipboard->image();
            if (!content.image.isNull())
                content.tag = "Image";
        }
        return content;
    }

    void send(const Reply &reply)
    {
        // The one thread keeps the answers in order.
        m_encoder.start([reply, content = read()]() mutable {
            if (!content.image.isNull())
                encodeImage(content);
            QMetaObject::invokeMethod(QCoreApplication::instance(), [reply, content] {
                reply([&](qtvalue::Builder &answer) {
                    const bool value = content.tag == "Text" || content.tag == "Image";
                    answer.add(qtvalue::Record);
                    answer.add(qtvalue::Field, "content");
                    answer.tag(content.tag, value ? 1 : 0);
                    if (value)
                        answer.add(qtvalue::Str, content.value);
                    answer.add(qtvalue::Field, "html");
                    answer.add(qtvalue::Bool, {}, content.html);
                    answer.add(qtvalue::Field, "own");
                    answer.add(qtvalue::Bool, {}, content.own);
                    answer.add(qtvalue::Field, "source");
                    answer.add(qtvalue::Str, content.source);
                    answer.add(qtvalue::End);
                });
            });
        });
    }

    QHash<quint64, QMetaObject::Connection> m_watching;
    QThreadPool m_encoder;
    QString m_written; // by this app, last
    bool m_writing = false;
};

} // namespace

std::unique_ptr<Service> makeClipboard() { return std::make_unique<Clipboard>(); }
