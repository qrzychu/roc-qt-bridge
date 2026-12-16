import QtQuick
import QtMultimedia
import RocQt.Audio

// Plays what Roc says, shows the picture of a film, and reports back. The test
// tone is here too.
Item {
    id: media

    // Without a window this is a test. It must not make a sound, or need a
    // sound card: there is no AudioOutput then, and Qt plays against the clock.
    // (Synth looks after itself.)
    readonly property bool silent: Qt.platform.pluginName === "offscreen"
    // The chosen output, or Windows' default.
    readonly property audioDevice output: devices.audioOutputs.find(device => idOf(device) === Aurora.output) ?? devices.defaultAudioOutput
    property int turn: -1
    property int seekTo: -1

    function apply() {
        if (turn !== Aurora.turn) {
            turn = Aurora.turn
            player.stop()
            player.source = Qt.resolvedUrl(Aurora.source)
        }
        if (Aurora.action === "Play")
            player.play()
        else if (Aurora.action === "Pause")
            player.pause()
        else
            player.stop()
        if (seekTo >= 0)
            player.position = seekTo
        seekTo = -1
    }
    // Later, so that all that changed at once is applied together, and the
    // player isn't told what to do while it is reporting something.
    function applyLater() { Qt.callLater(apply) }
    function ended() { Aurora.ended() }

    // Qt's id is bytes.
    function idOf(device) { return String.fromCharCode(...new Uint8Array(device.id)) }
    function reportOutputs() { Aurora.foundOutputs(devices.audioOutputs.map(device => ({ id: idOf(device), name: device.description }))) }

    Component.onCompleted: {
        reportOutputs()
        apply()
    }
    Connections {
        target: Aurora
        function onTurnChanged() { media.applyLater() }
        function onActionChanged() { media.applyLater() }
        function onSeekTo(position) {
            media.seekTo = position
            media.applyLater()
        }
    }

    MediaPlayer {
        id: player
        playbackRate: Aurora.rate / 100
        videoOutput: picture
        audioOutput: speaker.item ? (speaker.item as Speaker).output : null

        onDurationChanged: if (player.duration > 0) Aurora.loaded(player.duration)
        onPositionChanged: Aurora.moved(Math.max(0, player.position))
        onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) Qt.callLater(media.ended)
        onMetaDataChanged: {
            const size = metaData.value(MediaMetaData.Resolution)
            if (size)
                Aurora.measured({ width: size.width, height: size.height, fps: metaData.value(MediaMetaData.VideoFrameRate) || 0 })
        }
        onErrorOccurred: (error, reason) => Aurora.failed(reason)
    }

    MediaDevices {
        id: devices
        onAudioOutputsChanged: media.reportOutputs()
    }

    Listener {
        player: player
        active: Aurora.listening
        onHeard: (samples, rate) => Aurora.heard({ samples: samples, rate: rate })
    }

    Synth {
        playing: Aurora.tone_on
        frequency: Aurora.frequency
        wave: Aurora.wave === "Triangle" ? Synth.Triangle : Aurora.wave === "Square" ? Synth.Square : Synth.Sine
        level: 0.08
        device: media.output
        onFailed: reason => Aurora.toneFailed(reason)
    }

    component Speaker: Item {
        property alias output: output
        AudioOutput {
            id: output
            device: media.output
            volume: Aurora.volume / 100
            muted: Aurora.muted
        }
    }
    Loader {
        id: speaker
        active: !media.silent
        sourceComponent: Speaker {}
    }

    VideoOutput {
        id: picture
        anchors.fill: parent
        visible: Aurora.film
        fillMode: Aurora.fit === "Cover" ? VideoOutput.PreserveAspectCrop
                : Aurora.fit === "Fill" ? VideoOutput.Stretch : VideoOutput.PreserveAspectFit
    }
}
