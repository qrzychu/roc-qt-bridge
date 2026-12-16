import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Dialogs
import QtQuick.Layouts

ApplicationWindow {
    id: window

    width: 1160
    height: 760
    minimumWidth: 1020
    minimumHeight: 680
    visible: true
    visibility: Aurora.full ? Window.FullScreen : Window.Windowed
    title: "Aurora"
    color: "#0b0f1a"

    // Always dark, like the original.
    Component.onCompleted: {
        Application.styleHints.colorScheme = Qt.Dark
        Aurora.start()
    }

    // Not while a panel is open, where keys are for its controls.
    readonly property bool keys: Aurora.panel === "Closed"
    Shortcut { sequence: "Ctrl+P"; enabled: window.keys; onActivated: Aurora.toggle() }
    Shortcut { sequence: "Ctrl+Left"; enabled: window.keys; onActivated: Aurora.previous() }
    Shortcut { sequence: "Ctrl+Right"; enabled: window.keys; onActivated: Aurora.next() }
    Shortcut { sequence: "Ctrl+M"; enabled: window.keys; onActivated: Aurora.toggleMute() }
    Shortcut { sequence: "F11"; enabled: window.keys; onActivated: Aurora.full = !Aurora.full }
    Shortcut { sequence: "Escape"; enabled: window.keys && Aurora.full; onActivated: Aurora.full = false }

    FrameAnimation {
        running: Aurora.animating
        onTriggered: Aurora.frame(frameTime * 1000)
    }

    FileDialog {
        id: files
        fileMode: FileDialog.OpenFiles
        nameFilters: ["Music and video (*.wav *.mp3 *.flac *.aac *.m4a *.wma *.ogg *.mp4 *.m4v *.mov *.mkv *.webm *.wmv)"]
        onAccepted: Aurora.open(selectedFiles.map(url => url.toString()))
    }

    DetailsPanel { panel: "Details" }
    OutputPanel { panel: "Output" }
    TonePanel { panel: "Tone" }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 26
        spacing: 24

        ColumnLayout {
            spacing: 14

            RowLayout {
                visible: !Aurora.full
                spacing: 12
                Mark {}
                Label { text: "Aurora"; font { pixelSize: 28; weight: Font.DemiBold } }
                Item { Layout.fillWidth: true }
                GlyphButton { glyph: "\ue7f5"; text: "Audio output"; flat: true; onClicked: Aurora.show("Output") }
                GlyphButton { glyph: "\ue9d9"; text: "Tone synth"; flat: true; onClicked: Aurora.show("Tone") }
                GlyphButton {
                    glyph: "\ue714"
                    text: "Sync test"
                    flat: true
                    hint: "Play a 10-second video. Each beep should come with the flash in the middle."
                    onClicked: Aurora.syncTest()
                }
                GlyphButton { glyph: "\ue8e5"; text: "Open files"; onClicked: files.open() }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: problem.implicitHeight + 12
                visible: Aurora.problem !== ""
                radius: 6
                color: "#4a3a12"
                RowLayout {
                    id: problem
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 4 }
                    Label { text: Aurora.problem; textFormat: Text.PlainText; wrapMode: Text.Wrap; Layout.fillWidth: true }
                    IconButton { text: ""; name: "Dismiss"; onClicked: Aurora.dismissProblem() }
                }
            }

            Rectangle {
                id: stage
                Layout.fillWidth: true
                Layout.fillHeight: true
                color: "#050918"
                clip: true

                Media { anchors.fill: parent }
                Trails {
                    id: trails
                    anchors.fill: parent
                    visible: Aurora.stage === "Trails"
                    Accessible.role: Accessible.Graphic
                    Accessible.name: Aurora.following ? "Music visualization responding to bass, midrange and treble" : "Music visualization"
                    time: Aurora.time
                    bass: Aurora.bands.bass
                    middle: Aurora.bands.middle
                    treble: Aurora.bands.treble
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 48
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    visible: text !== ""
                    text: GraphicsInfo.api === GraphicsInfo.Software && (Aurora.film || trails.visible) ? "This window is drawn without the graphics card, so the picture can't be shown."
                        : trails.visible && trails.status === ShaderEffect.Error ? trails.log : ""
                }
                Waveform {
                    anchors.centerIn: parent
                    width: parent.width - 48
                    height: 185
                    visible: Aurora.stage === "Waveform"
                    Accessible.role: Accessible.Graphic
                    Accessible.name: "Waveform of " + Aurora.title
                    peaks: Aurora.peaks.values
                    played: Aurora.progress / 1000
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 194
                    height: 194
                    radius: 18
                    visible: Aurora.stage === "Cover"
                    Accessible.role: Accessible.Graphic
                    Accessible.name: "Cover of " + Aurora.title
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#2fbecd" }
                        GradientStop { position: 1; color: "#8b43b3" }
                    }
                    Label { anchors.centerIn: parent; text: ""; font { family: "Segoe Fluent Icons"; pixelSize: 68 } }
                }
            }

            RowLayout {
                spacing: 6
                ColumnLayout {
                    spacing: 2
                    Label {
                        Layout.fillWidth: true
                        text: Aurora.title
                        Accessible.name: "Selected: " + text
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font { pixelSize: 28; weight: Font.DemiBold }
                    }
                    Label { text: Aurora.artist; opacity: 0.7 }
                }
                Button { visible: !Aurora.film; flat: true; text: Aurora.view_label; onClicked: Aurora.toggleView() }
                Button { visible: Aurora.film; flat: true; text: "−1 frame"; onClicked: Aurora.stepFrame(-1) }
                Button { visible: Aurora.film; flat: true; text: "+1 frame"; onClicked: Aurora.stepFrame(1) }
                Button {
                    visible: Aurora.film
                    text: Aurora.rate_label
                    Accessible.name: "Speed " + text
                    onClicked: speeds.popup(0, -speeds.height)
                    Menu {
                        id: speeds
                        MenuItem { text: "0.5×"; onTriggered: Aurora.rate = 50 }
                        MenuItem { text: "1×"; onTriggered: Aurora.rate = 100 }
                        MenuItem { text: "1.5×"; onTriggered: Aurora.rate = 150 }
                        MenuItem { text: "2×"; onTriggered: Aurora.rate = 200 }
                    }
                }
                Button {
                    visible: Aurora.film
                    text: Aurora.fit
                    Accessible.name: "Fit " + text
                    onClicked: fits.popup(0, -fits.height)
                    Menu {
                        id: fits
                        MenuItem { text: "Contain"; onTriggered: Aurora.fit = text }
                        MenuItem { text: "Cover"; onTriggered: Aurora.fit = text }
                        MenuItem { text: "Fill"; onTriggered: Aurora.fit = text }
                    }
                }
                IconButton { text: ""; name: Aurora.film ? "Clip details" : "About this track"; onClicked: Aurora.show("Details") }
            }

            RowLayout {
                spacing: 14
                Label { text: Aurora.elapsed; font { weight: Font.DemiBold; features: { "tnum": 1 } } }
                Slider {
                    Layout.fillWidth: true
                    Accessible.name: "Seek"
                    from: 0
                    to: 1000
                    enabled: Aurora.ready
                    value: Aurora.progress
                    onMoved: Aurora.seek(Math.round(value))
                }
                Label { text: Aurora.total; opacity: 0.7; font.features: { "tnum": 1 } }
            }

            // Equal sides, so that Play is in the middle.
            RowLayout {
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    IconButton { text: Aurora.muted ? "" : ""; name: Aurora.muted ? "Unmute" : "Mute"; shortcut: "Ctrl+M"; onClicked: Aurora.toggleMute() }
                    Slider {
                        Layout.preferredWidth: 120
                        Accessible.name: "Volume"
                        from: 0
                        to: 100
                        value: Aurora.volume
                        onMoved: Aurora.volume = Math.round(value)
                    }
                    Item { Layout.fillWidth: true }
                }
                IconButton { text: ""; name: "Previous"; shortcut: "Ctrl+Left"; onClicked: Aurora.previous() }
                RoundButton {
                    id: play
                    implicitWidth: 58
                    implicitHeight: 58
                    Accessible.name: Aurora.playing ? "Pause" : "Play"
                    onClicked: Aurora.toggle()
                    background: Rectangle {
                        radius: 29
                        color: play.down ? "#5bc7dd" : play.hovered ? "#a1f0ff" : "#70e2f5"
                        border { width: play.visualFocus ? 2 : 0; color: "white" }
                    }
                    contentItem: Text {
                        text: Aurora.playing ? "" : ""
                        color: "#0c172a"
                        font { family: "Segoe Fluent Icons"; pixelSize: 22 }
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                IconButton { text: ""; name: "Next"; shortcut: "Ctrl+Right"; onClicked: Aurora.next() }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Item { Layout.fillWidth: true }
                    IconButton { text: ""; name: "Stop"; onClicked: Aurora.halt() }
                    IconButton { text: Aurora.full ? "" : ""; name: Aurora.full ? "Exit fullscreen" : "Fullscreen"; shortcut: "F11"; onClicked: Aurora.full = !Aurora.full }
                }
            }
        }

        Queue {
            Layout.preferredWidth: Math.min(372, window.width - 720)
            Layout.fillHeight: true
            visible: !Aurora.full
        }
    }
}
