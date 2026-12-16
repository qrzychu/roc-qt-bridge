#include "Taskbar.h"

#include <QAbstractNativeEventFilter>
#include <QGuiApplication>
#include <QWindow>

#include <algorithm>

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shobjidl.h>
#endif

namespace {

constexpr int Steps = 1000;

struct Progress
{
    QString state = "none"; // or normal, paused, error, busy
    int steps = 0;
    bool operator==(const Progress &) const = default;
} g_progress;

class Taskbar : public Service, public QAbstractNativeEventFilter
{
public:
    Taskbar()
    {
#ifdef Q_OS_WIN
        // Without a window there is no button.
        if (QGuiApplication::platformName() != "windows")
            return;
        m_buttonCreated = RegisterWindowMessageW(L"TaskbarButtonCreated");
        // Qt has initialised COM on this thread.
        if (SUCCEEDED(CoCreateInstance(__uuidof(TaskbarList), nullptr, CLSCTX_INPROC_SERVER, __uuidof(ITaskbarList3), reinterpret_cast<void **>(&m_list)))
            && FAILED(m_list->HrInit())) {
            m_list->Release();
            m_list = nullptr;
        }
        qApp->installNativeEventFilter(this);
#endif
    }
    ~Taskbar() override
    {
        g_progress = {};
        show();
#ifdef Q_OS_WIN
        if (m_list)
            m_list->Release();
#endif
        if (qApp)
            qApp->removeNativeEventFilter(this);
    }

    // `state(fraction)`
    void call(const qtvalue::Nodes &request, qtvalue::Builder &answer) override
    {
        size_t pos = 0;
        QByteArray state;
        QVariantList values;
        qtvalue::readTag(request, pos, state, values);
        const Progress next{QString::fromUtf8(state), int(std::clamp(values.value(0).toDouble(), 0.0, 1.0) * Steps)};
        if (next != g_progress) {
            g_progress = next;
            show();
        }
        answer.add(qtvalue::Null);
    }

    // The button is made after the window, and again when Explorer restarts. Until
    // then Windows ignores what it is told.
    bool nativeEventFilter(const QByteArray &, [[maybe_unused]] void *message, qintptr *) override
    {
#ifdef Q_OS_WIN
        if (static_cast<MSG *>(message)->message == m_buttonCreated)
            QMetaObject::invokeMethod(qApp, [this] { show(); }, Qt::QueuedConnection);
#endif
        return false;
    }

private:
    // Elsewhere the progress is only remembered, for tests.
    void show()
    {
#ifdef Q_OS_WIN
        if (!m_list)
            return;
        for (QWindow *window : QGuiApplication::topLevelWindows()) {
            // The app's own windows have a button, its menus and tooltips don't.
            if (window->type() != Qt::Window || window->transientParent() || !window->handle())
                continue;
            const HWND handle = reinterpret_cast<HWND>(window->winId());
            const QString &state = g_progress.state;
            if (state != "none" && state != "busy")
                m_list->SetProgressValue(handle, g_progress.steps, Steps);
            m_list->SetProgressState(handle, state == "normal" ? TBPF_NORMAL : state == "paused" ? TBPF_PAUSED : state == "error" ? TBPF_ERROR
                                                     : state == "busy" ? TBPF_INDETERMINATE : TBPF_NOPROGRESS);
        }
#endif
    }

#ifdef Q_OS_WIN
    ITaskbarList3 *m_list = nullptr;
    UINT m_buttonCreated = 0;
#endif
};

} // namespace

std::unique_ptr<Service> makeTaskbar() { return std::make_unique<Taskbar>(); }

QString taskbarProgress()
{
    const QString &state = g_progress.state;
    return state == "none" || state == "busy" ? state : QString("%1 %2").arg(state).arg(g_progress.steps * 100 / Steps);
}
