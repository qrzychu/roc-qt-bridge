#include "Clock.h"

#include <QElapsedTimer>
#include <QPointer>
#include <QTimer>

#include <algorithm>
#include <vector>

namespace {

struct Alarm
{
    qint64 due;
    QPointer<QObject> owner;
    std::function<void()> then;
};

bool g_frozen = false;
qint64 g_now = 0;
std::vector<Alarm> g_alarms; // only if frozen

} // namespace

qint64 appclock::now()
{
    static const QElapsedTimer started = [] {
        QElapsedTimer timer;
        timer.start();
        return timer;
    }();
    return g_frozen ? g_now : started.elapsed();
}

void appclock::after(qint64 ms, QObject *owner, std::function<void()> then)
{
    if (g_frozen)
        g_alarms.push_back({g_now + ms, owner, std::move(then)});
    else
        QTimer::singleShot(std::chrono::milliseconds(ms), owner, std::move(then));
}

void appclock::freeze() { g_frozen = true; }

void appclock::advance(qint64 ms)
{
    const qint64 until = g_now + ms;
    while (true) {
        const auto next = std::min_element(g_alarms.begin(), g_alarms.end(),
                                           [](const Alarm &a, const Alarm &b) { return a.due < b.due; });
        if (next == g_alarms.end() || next->due > until)
            break;
        const Alarm alarm = std::move(*next);
        g_alarms.erase(next);
        g_now = std::max(g_now, alarm.due);
        if (alarm.owner)
            alarm.then();
    }
    g_now = until;
}
