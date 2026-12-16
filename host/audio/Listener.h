// What a player is playing, as samples, for code that wants to look at it:
//
//     Listener { player: media; onHeard: (samples, rate) => Viewer.heard({ samples, rate }) }
//
// About every 50 ms while `active`: up to 1,024 samples, mono, from the moment
// that is playing. They are from before volume and mute. Each is a character,
// from 1 to 127, and 64 is silence: in Roc, `samples.to_utf8()` is the list. As a
// string they reach Roc in a tenth of the time that a list of numbers takes.
// It works without an AudioOutput, so also in UI tests. Only with Qt's ffmpeg
// backend: with the other (`roc-qt package --no-ffmpeg`) nothing is heard.
#pragma once

#include <QAudioBuffer>
#include <QAudioBufferOutput>
#include <QMediaPlayer>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>

#include <vector>

class Listener : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QMediaPlayer *player READ player WRITE setPlayer NOTIFY playerChanged FINAL)
    Q_PROPERTY(bool active MEMBER m_active NOTIFY activeChanged FINAL)

public:
    explicit Listener(QObject *parent = nullptr);
    ~Listener() override;

    QMediaPlayer *player() const { return m_player; }
    void setPlayer(QMediaPlayer *player);

Q_SIGNALS:
    void heard(const QString &samples, int rate);
    void playerChanged();
    void activeChanged();

private:
    void keep(const QAudioBuffer &buffer);
    void report(qint64 position);

    QPointer<QMediaPlayer> m_player;
    QAudioBufferOutput m_output;
    bool m_active = true;
    // The last samples that came. They come a little before they are heard.
    std::vector<char> m_samples;
    qint64 m_end = 0; // the time after the last of them, in microseconds
    int m_rate = 0;
};
