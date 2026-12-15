// The time that time limits and durations of Http and Tcp go by. In a UI test
// it stands still, and only the step `advance-time` moves it, so that no test
// has to wait or depends on how fast the computer is.
#pragma once

#include <QObject>

#include <functional>

namespace appclock {

// Milliseconds since some moment; not the time of day.
qint64 now();

// Calls `then` once, after `ms`, unless `owner` is gone by then.
void after(qint64 ms, QObject *owner, std::function<void()> then);

// For tests.
void freeze();
void advance(qint64 ms);

} // namespace appclock
