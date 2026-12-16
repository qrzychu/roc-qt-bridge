// Plays a tone:
//
//     Synth { playing: Tone.on; frequency: 440; wave: Synth.Sine; level: 0.08; onFailed: reason => ... }
//
// The samples are made in a thread of its own, so a busy window doesn't
// interrupt the sound. Without a window (UI tests, `package`'s check) it does
// everything but open the sound card: there is never a sound then.
#pragma once

#include <QAudioDevice>
#include <QObject>
#include <QQmlEngine>
#include <QThread>

class SynthWorker;

class Synth : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool playing READ playing WRITE setPlaying NOTIFY changed FINAL)
    Q_PROPERTY(double frequency READ frequency WRITE setFrequency NOTIFY changed FINAL)
    Q_PROPERTY(Wave wave READ wave WRITE setWave NOTIFY changed FINAL)
    Q_PROPERTY(double level READ level WRITE setLevel NOTIFY changed FINAL)
    Q_PROPERTY(QAudioDevice device READ device WRITE setDevice NOTIFY changed FINAL)

public:
    enum Wave { Sine, Triangle, Square };
    Q_ENUM(Wave)

    explicit Synth(QObject *parent = nullptr);
    ~Synth() override;

    bool playing() const { return m_playing; }
    void setPlaying(bool playing) { set(m_playing, playing); }
    double frequency() const { return m_frequency; }
    void setFrequency(double frequency) { set(m_frequency, frequency); }
    Wave wave() const { return m_wave; }
    void setWave(Wave wave) { set(m_wave, wave); }
    double level() const { return m_level; }
    void setLevel(double level) { set(m_level, level); }
    QAudioDevice device() const { return m_device; }
    void setDevice(const QAudioDevice &device) { set(m_device, device); }

Q_SIGNALS:
    void changed();
    void failed(const QString &reason);

private:
    template<typename T> void set(T &member, const T &value)
    {
        if (member == value)
            return;
        member = value;
        Q_EMIT changed();
        apply();
    }
    void apply();

    bool m_playing = false;
    double m_frequency = 440;
    Wave m_wave = Sine;
    double m_level = 0.08;
    QAudioDevice m_device; // none: Windows' default
    QThread m_thread;
    SynthWorker *m_worker = nullptr; // lives in m_thread; made when first needed
};
