// The sound of Synth: a steady tone without clicks. Starting, stopping and every change fade
// over a few milliseconds, and the wave goes on from where it is.
#pragma once

#include <QAudioFormat>
#include <QIODevice>

#include <array>
#include <atomic>

class ToneGenerator : public QIODevice
{
public:
    enum Wave { Sine, Triangle, Square };

    explicit ToneGenerator(const QAudioFormat &format) : m_format(format) { open(ReadOnly | Unbuffered); }

    // Any thread may set these.
    std::atomic<double> frequency{440};
    std::atomic<double> level{0}; // 0 to 1
    std::atomic<int> wave{Sine};

    float next();

protected:
    // Endless: whatever is asked for is there.
    qint64 readData(char *data, qint64 size) override;
    qint64 writeData(const char *, qint64) override { return -1; }
    qint64 bytesAvailable() const override { return m_format.bytesForDuration(1000000); }
    bool isSequential() const override { return true; }

private:
    const QAudioFormat m_format;
    double m_phase = 0; // of a cycle
    double m_frequency = 0; // 0: not started
    double m_level = 0;
    std::array<double, 3> m_mix{};
};
