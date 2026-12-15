import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5

    width: 820
    height: 900
    minimumWidth: 480
    minimumHeight: 400
    visible: true
    title: "TCP"
    color: dark ? "#202020" : "#f3f3f3"

    footer: RowLayout {
        Label {
            Layout.fillWidth: true
            padding: 8
            leftPadding: 16
            elide: Text.ElideRight
            text: Connection.bar
            Accessible.name: "status bar: " + text
        }
        Label { rightPadding: 16; opacity: 0.7; text: Connection.received }
    }

    ScrollView {
        id: scroll
        anchors.fill: parent
        anchors.margins: 16
        anchors.bottomMargin: 0
        contentWidth: availableWidth

        ColumnLayout {
            width: scroll.availableWidth
            spacing: 12

            Label { text: "Talk to a server over TCP"; font { pixelSize: 24; weight: Font.DemiBold } }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: problem.implicitHeight + 16
                visible: Connection.problem !== ""
                radius: 8
                color: window.dark ? "#442726" : "#fde7e9"
                RowLayout {
                    id: problem
                    anchors { left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    ColumnLayout {
                        spacing: 2
                        Label { text: Connection.title; font.weight: Font.DemiBold }
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Connection.problem }
                    }
                    Button { flat: true; text: "Dismiss"; onClicked: Connection.dismissProblem() }
                }
            }

            Section {
                dark: window.dark
                title: "Connection"
                badge: Connection.session
                tone: Connection.session_tone
                about: "Any host, over TLS. The certificate is checked against what Windows trusts, and there is no switch to skip that."
                RowLayout {
                    TextField {
                        Layout.fillWidth: true
                        placeholderText: "example.com"
                        Accessible.name: "Host"
                        enabled: !Connection.local
                        text: Connection.host
                        onTextEdited: Connection.host = text
                    }
                    TextField {
                        Layout.preferredWidth: 96
                        placeholderText: "443"
                        Accessible.name: "Port"
                        enabled: !Connection.local
                        text: Connection.port
                        onTextEdited: Connection.port = text
                    }
                }
                Switch {
                    text: "Local test server (127.0.0.1:47700, no TLS)"
                    checked: Connection.local
                    onToggled: Connection.local = checked
                }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; opacity: 0.7; text: Connection.endpoint }
                RowLayout {
                    Button {
                        text: "Connect"
                        highlighted: true
                        enabled: Connection.valid && !Connection.opening && !Connection.asking
                        onClicked: Connection.connect()
                    }
                    Button { text: "Disconnect"; enabled: Connection.linked; onClicked: Connection.disconnect() }
                }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Connection.connection_status }
            }

            Section {
                dark: window.dark
                title: "Requests on the open connection"
                badge: Connection.requests
                tone: Connection.ready ? "good" : "neutral"
                about: "Each request sends HEAD on the connection above and reads the response's head. The connection stays open for the next."
                TextField {
                    Layout.fillWidth: true
                    placeholderText: "/"
                    Accessible.name: "Path"
                    text: Connection.path
                    onTextEdited: Connection.path = text
                }
                Button { text: "Send HEAD"; highlighted: true; enabled: Connection.ready; onClicked: Connection.sendHead() }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Connection.answer_status }
                Lines { Layout.fillWidth: true; dark: window.dark; model: Connection.head }
            }

            Section {
                dark: window.dark
                title: "A long response, as it arrives"
                badge: Connection.stream_badge
                tone: Connection.streaming ? "accent" : "neutral"
                about: "Opens a connection of its own, sends GET, and shows each line of the response as it is read."
                RowLayout {
                    Button {
                        text: "Stream GET"
                        highlighted: true
                        enabled: Connection.valid && !Connection.streaming
                        onClicked: Connection.streamGet()
                    }
                    Button { text: "Stop"; enabled: Connection.streaming; onClicked: Connection.stop() }
                }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Connection.stream_status }
                Lines { Layout.fillWidth: true; dark: window.dark; model: Connection.stream_lines }
            }
        }
    }
}
