#include "Listener.h"

#include <algorithm>
#include <cmath>

namespace {
constexpr qint64 WindowSamples = 1024;
constexpr qint64 Second = 1000000;
}

Listener::Listener(QObject *parent) : QObject(parent)
{
    // From another thread; this queues it.
    connect(&m_output, &QAudioBufferOutput::audioBufferReceived, this, &Listener::keep);
}

Listener::~Listener() { setPlayer(nullptr); }

void Listener::setPlayer(QMediaPlayer *player)
{
    if (player == m_player)
        return;
    if (m_player) {
        m_player->disconnect(this);
        m_player->setAudioBufferOutput(nullptr);
    }
    m_player = player;
    m_samples.clear();
    if (player) {
        player->setAudioBufferOutput(&m_output);
        connect(player, &QMediaPlayer::positionChanged, this, &Listener::report);
    }
    Q_EMIT playerChanged();
}

void Listener::keep(const QAudioBuffer &buffer)
{
    const QAudioFormat format = buffer.format();
    const int channels = format.channelCount(), step = format.bytesPerSample();
    if (!buffer.isValid() || channels < 1)
        return;
    // After a seek, or in another file, the old ones are of no use.
    if (format.sampleRate() != m_rate || std::abs(buffer.startTime() - m_end) > Second / 10)
        m_samples.clear();
    m_rate = format.sampleRate();
    m_end = buffer.startTime() + buffer.duration();
    const char *data = buffer.constData<char>();
    for (qsizetype frame = 0; frame < buffer.frameCount(); ++frame) {
        float sum = 0;
        for (int channel = 0; channel < channels; ++channel, data += step)
            sum += format.normalizedSampleValue(data);
        m_samples.push_back(static_cast<char>(std::lround(std::clamp(64.f + 63.f * sum / channels, 1.f, 127.f))));
    }
    const size_t most = 2 * m_rate;
    if (m_samples.size() > 2 * most)
        m_samples.erase(m_samples.begin(), m_samples.end() - most);
}

// The player says where it is about every 50 ms.
void Listener::report(qint64 position)
{
    if (!m_active || m_rate == 0 || m_player->playbackState() != QMediaPlayer::PlayingState)
        return;
    const qint64 size = m_samples.size();
    const qint64 end = std::min(size, size - (m_end - position * 1000) * m_rate / Second);
    const qint64 begin = std::max<qint64>(0, end - WindowSamples);
    if (end > begin)
        Q_EMIT heard(QString::fromLatin1(m_samples.data() + begin, end - begin), m_rate);
}
