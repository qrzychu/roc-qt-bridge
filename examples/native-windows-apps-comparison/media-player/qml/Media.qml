import QtQuick
import QtMultimedia

// Plays what Roc says, shows the picture of a film, and reports back.
Item {
    id: media

    // Without a window this is a test. It must not make a sound, or need a
    // sound card: there is no AudioOutput then, and Qt plays against the clock.
    readonly property bool silent: Qt.platform.pluginName === "offscreen"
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

    Component.onCompleted: apply()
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
        onPositionChanged: {
            Aurora.moved(Math.max(0, player.position))
            // With no AudioOutput, Qt doesn't say when sound has ended.
            if (media.silent && !player.hasVideo && player.duration > 0 && player.position >= player.duration)
                Qt.callLater(media.ended)
        }
        onMediaStatusChanged: if (mediaStatus === MediaPlayer.EndOfMedia) Qt.callLater(media.ended)
        onMetaDataChanged: {
            const size = metaData.value(MediaMetaData.Resolution)
            if (size)
                Aurora.measured({ width: size.width, height: size.height, fps: metaData.value(MediaMetaData.VideoFrameRate) || 0 })
        }
        onErrorOccurred: (error, reason) => Aurora.failed(reason)
    }

    component Speaker: Item {
        property alias output: output
        AudioOutput {
            id: output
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
