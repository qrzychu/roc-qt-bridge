#include "Motion.h"

#include <QAbstractNativeEventFilter>
#include <QGuiApplication>

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#endif

namespace {

class Motion;
Motion *g_motion = nullptr;
bool g_testAnimations = true;

class Motion : public Service, public QAbstractNativeEventFilter
{
public:
    Motion()
    {
        g_motion = this;
        qApp->installNativeEventFilter(this);
    }
    ~Motion() override
    {
        g_motion = nullptr;
        if (qApp)
            qApp->removeNativeEventFilter(this);
    }

    // Settings > Accessibility > Visual effects > Animation effects.
    static bool reduced()
    {
#ifdef Q_OS_WIN
        if (QGuiApplication::platformName() != "windows")
            return !g_testAnimations;
        BOOL animations = TRUE;
        SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animations, 0);
        return !animations;
#else
        // Each desktop has a setting of its own, and Qt 6.8 doesn't give it: only tests change this.
        return !g_testAnimations;
#endif
    }

    void start(quint64 id, const qtvalue::Nodes &, const Reply &reply) override
    {
        m_reduced = reduced();
        m_watching.insert(id, reply);
        tell(reply);
    }
    void stop(quint64 id) override { m_watching.remove(id); }

    // Windows sends this to every window when a setting changes.
    bool nativeEventFilter(const QByteArray &, [[maybe_unused]] void *message, qintptr *) override
    {
#ifdef Q_OS_WIN
        if (static_cast<MSG *>(message)->message == WM_SETTINGCHANGE)
            QMetaObject::invokeMethod(qApp, [] {
                if (g_motion)
                    g_motion->check();
            }, Qt::QueuedConnection);
#endif
        return false;
    }

    void check()
    {
        if (reduced() == m_reduced)
            return;
        m_reduced = !m_reduced;
        for (const Reply &reply : std::as_const(m_watching))
            tell(reply);
    }

private:
    void tell(const Reply &reply)
    {
        reply([this](qtvalue::Builder &answer) { answer.add(qtvalue::Bool, {}, m_reduced); });
    }

    bool m_reduced = false;
    QHash<quint64, Reply> m_watching;
};

} // namespace

std::unique_ptr<Service> makeMotion() { return std::make_unique<Motion>(); }

void setAnimationsForTest(bool on)
{
    g_testAnimations = on;
    if (g_motion)
        g_motion->check();
}
