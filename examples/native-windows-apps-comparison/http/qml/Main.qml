pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color line: dark ? "#3a3a3a" : "#e5e5e5"
    readonly property color faint: dark ? "#3d3d3d" : "#e2e2e2"

    width: 620
    height: 680
    minimumWidth: 320
    minimumHeight: 390
    visible: true
    title: "HTTP Client"
    color: dark ? "#202020" : "#f3f3f3"

    component Card: Rectangle {
        radius: 8
        color: window.card
        border.color: window.line
    }

    footer: Label {
        padding: 8
        leftPadding: 16
        elide: Text.ElideRight
        text: HttpClient.problem !== "" ? "Request failed" : HttpClient.status
        Accessible.name: "status bar: " + text
    }

    // Scrolls only if the window is too small.
    ScrollView {
        id: scroll
        anchors.fill: parent
        anchors.margins: 16
        anchors.bottomMargin: 0
        contentWidth: availableWidth
        contentHeight: page.height

        ColumnLayout {
            id: page
            width: scroll.availableWidth
            // Delayed: setting the height lays it out again, which the implicit height waits for.
            Binding on height { value: Math.max(page.implicitHeight, scroll.availableHeight); delayed: true }
            spacing: 12

            RowLayout {
                Label {
                    Layout.fillWidth: true
                    text: "HTTP"
                    font { pixelSize: 24; weight: Font.DemiBold }
                }
                Badge { text: HttpClient.badge; tone: HttpClient.tone; dark: window.dark }
            }

            Card {
                Layout.fillWidth: true
                implicitHeight: request.implicitHeight + 24
                ColumnLayout {
                    id: request
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 8
                    TextField {
                        Layout.fillWidth: true
                        placeholderText: "https://example.com"
                        Accessible.name: "URL"
                        text: HttpClient.url
                        onTextEdited: HttpClient.url = text
                        onAccepted: HttpClient.fetch()
                    }
                    RowLayout {
                        Button { text: "Fetch"; highlighted: true; enabled: HttpClient.can_fetch; onClicked: HttpClient.fetch() }
                        Button { text: "Cancel"; enabled: HttpClient.fetching; onClicked: HttpClient.cancel() }
                        ProgressBar {
                            Layout.fillWidth: true
                            Layout.leftMargin: 8
                            Accessible.name: "Request progress"
                            indeterminate: HttpClient.fetching
                        }
                    }
                }
            }

            Card {
                Layout.fillWidth: true
                implicitHeight: problem.implicitHeight + 12
                visible: HttpClient.problem !== ""
                color: window.dark ? "#442726" : "#fde7e9"
                RowLayout {
                    id: problem
                    anchors { left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: HttpClient.problem }
                    Button { flat: true; text: "Dismiss"; onClicked: HttpClient.dismissProblem() }
                }
            }

            Card {
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitHeight: answer.implicitHeight + 24
                Layout.minimumHeight: implicitHeight
                ColumnLayout {
                    id: answer
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: HttpClient.status }
                    Label {
                        Layout.fillWidth: true
                        visible: text !== ""
                        opacity: 0.7
                        wrapMode: Text.Wrap
                        text: HttpClient.metrics
                    }

                    StackLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 80
                        currentIndex: HttpClient.fetching ? 1 : HttpClient.empty ? 0 : 2

                        ColumnLayout {
                            Item { Layout.fillHeight: true }
                            Label { Layout.alignment: Qt.AlignHCenter; text: "No response yet"; font.weight: Font.DemiBold }
                            Button {
                                Layout.alignment: Qt.AlignHCenter
                                flat: true
                                text: "Fetch example.com"
                                onClicked: HttpClient.fetchExample()
                            }
                            Item { Layout.fillHeight: true }
                        }
                        Column {
                            id: loading
                            spacing: 8
                            Accessible.name: "Loading HTTP response"
                            Repeater {
                                model: [1, 1, 0.65]
                                Rectangle {
                                    required property real modelData
                                    width: loading.width * modelData
                                    height: 14
                                    radius: 4
                                    color: window.faint
                                }
                            }
                        }
                        ScrollView {
                            id: response
                            clip: true
                            contentWidth: availableWidth
                            Label {
                                width: response.availableWidth
                                text: HttpClient.body
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                font.family: "Consolas"
                            }
                        }
                    }

                    RowLayout {
                        Button {
                            text: "Copy request details"
                            enabled: HttpClient.details !== ""
                            onClicked: HttpClient.copyDetails()
                        }
                        Label { Layout.fillWidth: true; elide: Text.ElideRight; opacity: 0.7; text: HttpClient.copied }
                    }
                }
            }

            Card {
                Layout.fillWidth: true
                implicitHeight: diagnostics.implicitHeight + 8
                ColumnLayout {
                    id: diagnostics
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                    spacing: 0
                    Button {
                        id: unfold
                        flat: true
                        property bool open: false
                        text: open ? "Hide response headers" : "Show response headers"
                        onClicked: open = !open
                    }
                    ListView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 110
                        Layout.margins: 8
                        visible: unfold.open
                        clip: true
                        model: HttpClient.headers
                        ScrollBar.vertical: ScrollBar { }
                        delegate: Label {
                            required property string modelData
                            width: ListView.view.width
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: modelData
                        }
                    }
                }
            }
        }
    }

    // What to tell someone who looked away.
    Card {
        id: toast
        anchors { right: parent.right; bottom: parent.bottom; margins: 16 }
        width: message.implicitWidth + 32
        height: message.implicitHeight + 24
        visible: false
        ColumnLayout {
            id: message
            anchors.centerIn: parent
            Label { text: "Response ready"; font.weight: Font.DemiBold }
            Label { id: metrics; opacity: 0.7 }
        }
        Timer { id: hide; interval: 4000; onTriggered: toast.visible = false }
        Connections {
            target: HttpClient
            function onResponseReady(payload) {
                metrics.text = payload
                toast.visible = true
                hide.restart()
            }
        }
    }
}
