#include "ToneGenerator.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <numbers>

namespace {
constexpr double FadeSeconds = 0.01;

void approach(double &value, double target, double step)
{
    value += std::clamp(target - value, -step, step);
}
}

float ToneGenerator::next()
{
    const double target = std::clamp(frequency.load(), 20.0, 20000.0);
    const double step = 1.0 / (FadeSeconds * m_format.sampleRate());
    const int chosen = std::clamp(wave.load(), 0, 2);
    if (m_frequency == 0) {
        m_frequency = target;
        m_mix[chosen] = 1;
    }
    m_frequency += (target - m_frequency) * step;
    approach(m_level, std::clamp(level.load(), 0.0, 1.0), step * 0.1);
    for (int i = 0; i < 3; ++i)
        approach(m_mix[i], i == chosen ? 1 : 0, step);

    m_phase += m_frequency / m_format.sampleRate();
    m_phase -= std::floor(m_phase);
    const double sample = m_mix[Sine] * std::sin(m_phase * 2 * std::numbers::pi)
                          + m_mix[Triangle] * (1 - 4 * std::abs(m_phase - 0.5))
                          + m_mix[Square] * (m_phase < 0.5 ? 1 : -1);
    return static_cast<float>(sample * m_level);
}

qint64 ToneGenerator::readData(char *data, qint64 size)
{
    const int width = m_format.bytesPerSample(), channels = m_format.channelCount();
    const qint64 frames = size / (width * channels);
    for (qint64 frame = 0; frame < frames; ++frame) {
        const float sample = next();
        for (int channel = 0; channel < channels; ++channel, data += width) {
            if (m_format.sampleFormat() == QAudioFormat::Int16) {
                const qint16 value = static_cast<qint16>(std::lround(sample * 32767));
                std::memcpy(data, &value, width);
            } else {
                std::memcpy(data, &sample, width);
            }
        }
    }
    return frames * width * channels;
}
