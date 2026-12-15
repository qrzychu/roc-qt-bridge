import Qt.labs.platform as Platform
import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color line: dark ? "#3a3a3a" : "#e5e5e5"

    width: 960
    height: 640
    minimumWidth: 720
    minimumHeight: 420
    visible: true
    title: "Clipboard History"
    color: dark ? "#202020" : "#f3f3f3"

    Component.onCompleted: Clips.start()

    // Minimized, the window only leaves the icon next to the clock. Where there is no
    // place for icons, it minimizes as usual.
    onVisibilityChanged: if (window.visibility === Window.Minimized && tray.available) hide()

    Platform.SystemTrayIcon {
        id: tray
        visible: available
        tooltip: "Clipboard History (" + Clips.total + " items)"
        icon.source: "tray.png"
        onActivated: {
            window.showNormal()
            window.raise()
            window.requestActivate()
        }
    }

    component Card: Rectangle {
        radius: 8
        color: window.card
        border.color: window.line
    }

    footer: Label {
        padding: 8
        leftPadding: 16
        text: Clips.status
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        anchors.bottomMargin: 0
        spacing: 12

        RowLayout {
            Label {
                Layout.fillWidth: true
                text: "Clipboard History"
                font { pixelSize: 24; weight: Font.DemiBold }
            }
            Label { text: Clips.badge; opacity: 0.8 }
        }

        RowLayout {
            spacing: 6
            TextField {
                Layout.fillWidth: true
                placeholderText: "Search text, format, or app..."
                Accessible.name: "Search clipboard history"
                text: Clips.query
                onTextEdited: Clips.query = text
            }
            Button { text: "All"; checkable: true; checked: Clips.filter === text; autoExclusive: true; onClicked: Clips.showAll() }
            Button { text: "Text"; checkable: true; checked: Clips.filter === text; autoExclusive: true; onClicked: Clips.showText() }
            Button { text: "Images"; checkable: true; checked: Clips.filter === text; autoExclusive: true; onClicked: Clips.showImages() }
            Button {
                Layout.leftMargin: 8
                text: Clips.paused ? "Resume Capture" : "Pause Capture"
                onClicked: Clips.togglePaused()
            }
            Button { text: "Clear unpinned"; enabled: Clips.can_clear; onClicked: Clips.clearUnpinned() }
        }

        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Card {
                SplitView.preferredWidth: 430
                SplitView.minimumWidth: 260
                ListView {
                    id: list
                    anchors.fill: parent
                    anchors.margins: 6
                    clip: true
                    model: Clips.rows
                    Accessible.role: Accessible.List
                    Accessible.name: "Captured clipboard items"
                    ScrollBar.vertical: ScrollBar { }
                    delegate: ClipRow { width: list.width }
                }
            }

            Card {
                SplitView.fillWidth: true
                SplitView.minimumWidth: 300
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    RowLayout {
                        ColumnLayout {
                            spacing: 2
                            Label { text: Clips.title; font { pixelSize: 18; weight: Font.DemiBold } }
                            Label {
                                Layout.fillWidth: true
                                text: Clips.info
                                opacity: 0.7
                                wrapMode: Text.Wrap
                            }
                        }
                        Button {
                            text: Clips.pinned ? "Unpin" : "Pin"
                            enabled: Clips.selected !== ""
                            onClicked: Clips.togglePin()
                        }
                        Button { text: "Copy"; highlighted: true; enabled: Clips.text !== ""; onClicked: Clips.copyBack() }
                    }
                    ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: Clips.text !== ""
                        TextArea {
                            readOnly: true
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            verticalAlignment: TextEdit.AlignTop
                            font.family: "Consolas"
                            Accessible.name: "Copied text"
                            text: Clips.text
                        }
                    }
                    Image {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: Clips.image !== ""
                        source: Clips.image
                        fillMode: sourceSize.width > width || sourceSize.height > height ? Image.PreserveAspectFit : Image.Pad
                        asynchronous: true
                        cache: false
                        Accessible.role: Accessible.Graphic
                        Accessible.name: "Captured clipboard image preview"
                    }
                    Item {
                        Layout.fillHeight: true
                        visible: Clips.selected === ""
                    }
                }
            }
        }
    }
}
