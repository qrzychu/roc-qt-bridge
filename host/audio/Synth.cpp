#include "Synth.h"

#include "ToneGenerator.h"

#include <QAudioSink>
#include <QGuiApplication>
#include <QMediaDevices>
#include <QTimer>

#include <memory>

#ifdef Q_OS_WIN
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <objbase.h>
#endif

namespace {
// Windows' sound is COM, which each thread has to start. Others need nothing.
#ifdef Q_OS_WIN
struct Com
{
    Com() : started(SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {}
    ~Com()
    {
        if (started)
            CoUninitialize();
    }
    const bool started;
};
#else
struct Com {};
#endif
}

// The sound card and what plays on it.
class SynthWorker : public QObject
{
    Q_OBJECT

public:
    void apply(bool playing, double frequency, int wave, double level, const QAudioDevice &device)
    {
        if (!playing) {
            if (m_tone)
                m_tone->level = 0;
            // Let the fade out play before the sound card is closed.
            m_closing.start(300, this);
            return;
        }
        m_closing.stop();
        if (m_sink && m_device != device)
            close();
        if (!m_sink && !open(device))
            return;
        m_tone->frequency = frequency;
        m_tone->wave = wave;
        m_tone->level = level;
        if (m_sink->state() == QAudio::StoppedState) {
            m_starting = true;
            m_sink->start(m_tone.get());
            m_starting = false;
        }
        if (m_sink->state() == QAudio::StoppedState) {
            close();
            Q_EMIT failed(tr("The audio output doesn't open."));
        }
    }
    void close()
    {
        m_closing.stop();
        if (m_sink)
            m_sink->disconnect(this);
        m_sink.reset();
        m_tone.reset();
        m_com.reset();
    }

Q_SIGNALS:
    void failed(const QString &reason);

protected:
    void timerEvent(QTimerEvent *) override { close(); }

private:
    bool open(const QAudioDevice &device)
    {
        m_com = std::make_unique<Com>();
        const QAudioDevice output = device.isNull() ? QMediaDevices::defaultAudioOutput() : device;
        if (output.isNull()) {
            Q_EMIT failed(tr("There is no audio output."));
            return false;
        }
        QAudioFormat format;
        format.setSampleRate(48000);
        format.setChannelCount(1);
        format.setSampleFormat(QAudioFormat::Float);
        if (!output.isFormatSupported(format)) {
            format = output.preferredFormat();
            if (format.sampleFormat() != QAudioFormat::Float)
                format.setSampleFormat(QAudioFormat::Int16);
        }
        m_device = device;
        m_tone = std::make_unique<ToneGenerator>(format);
        m_sink = std::make_unique<QAudioSink>(output, format);
        m_sink->setBufferSize(format.bytesForDuration(100000));
        connect(m_sink.get(), &QAudioSink::stateChanged, this, [this](QAudio::State state) {
            if (state != QAudio::StoppedState || m_starting || m_sink->error() == QAudio::NoError)
                return;
            QMetaObject::invokeMethod(this, &SynthWorker::close, Qt::QueuedConnection);
            Q_EMIT failed(tr("The audio output stopped working."));
        });
        return true;
    }

    QBasicTimer m_closing;
    bool m_starting = false;
    std::unique_ptr<Com> m_com;
    QAudioDevice m_device;
    std::unique_ptr<ToneGenerator> m_tone;
    std::unique_ptr<QAudioSink> m_sink;
};

Synth::Synth(QObject *parent) : QObject(parent) {}

Synth::~Synth()
{
    if (!m_worker)
        return;
    QMetaObject::invokeMethod(m_worker, &SynthWorker::close, Qt::BlockingQueuedConnection);
    m_thread.quit();
    m_thread.wait();
}

void Synth::apply()
{
    if (!m_worker) {
        if (!m_playing || QGuiApplication::platformName() == "offscreen")
            return;
        m_worker = new SynthWorker;
        m_worker->moveToThread(&m_thread);
        connect(&m_thread, &QThread::finished, m_worker, &QObject::deleteLater);
        connect(m_worker, &SynthWorker::failed, this, &Synth::failed);
        m_thread.start(QThread::HighPriority);
    }
    QMetaObject::invokeMethod(m_worker, [worker = m_worker, playing = m_playing, frequency = m_frequency,
                                         wave = int(m_wave), level = m_level, device = m_device] {
        worker->apply(playing, frequency, wave, level, device);
    });
}

#include "Synth.moc"
