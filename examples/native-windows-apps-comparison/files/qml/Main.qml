import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Dialogs
import QtQuick.Layouts

ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color line: dark ? "#3a3a3a" : "#e5e5e5"

    width: 900
    height: 640
    minimumWidth: 640
    minimumHeight: 480
    visible: true
    title: "Files"
    color: dark ? "#202020" : "#f3f3f3"

    // The comparison stays open without this window.
    onClosing: Inspector.clear()

    FileDialog {
        id: openDialog
        fileMode: FileDialog.OpenFiles
        onAccepted: Inspector.open(selectedFiles.map(String))
    }
    FolderDialog {
        id: folderDialog
        onAccepted: Inspector.openFolder(String(selectedFolder))
    }
    Loader {
        active: Inspector.comparing
        sourceComponent: CompareWindow { }
    }

    component Card: Rectangle {
        radius: 8
        color: window.card
        border.color: window.line
    }

    footer: Label {
        padding: 8
        leftPadding: 16
        text: Inspector.status
        Accessible.name: "status: " + text
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        anchors.bottomMargin: 0
        spacing: 12

        RowLayout {
            spacing: 6
            Label {
                Layout.fillWidth: true
                text: "Files"
                font { pixelSize: 24; weight: Font.DemiBold }
            }
            Button { text: "Choose Files…"; highlighted: true; onClicked: openDialog.open() }
            Button { text: "Choose Folder…"; onClicked: folderDialog.open() }
            Button { text: "Clear"; onClicked: Inspector.clear() }
            Button { text: "Open in New Window"; enabled: Inspector.name !== "" && !Inspector.comparing; onClicked: Inspector.compare() }
        }

        Card {
            Layout.fillWidth: true
            implicitHeight: noticeRow.implicitHeight + 8
            visible: Inspector.notice !== ""
            color: !Inspector.warning ? window.card : window.dark ? "#433519" : "#fff4ce"
            RowLayout {
                id: noticeRow
                anchors { left: parent.left; right: parent.right; leftMargin: 12; rightMargin: 4; verticalCenter: parent.verticalCenter }
                Label { Layout.fillWidth: true; text: Inspector.notice; wrapMode: Text.Wrap; textFormat: Text.PlainText }
                ToolButton { text: "✕"; Accessible.name: "Close the message"; onClicked: Inspector.closeNotice() }
            }
        }

        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Card {
                SplitView.preferredWidth: 280
                SplitView.minimumWidth: 200
                border.color: dropArea.containsDrag ? palette.accent : window.line

                DropArea {
                    id: dropArea
                    anchors.fill: parent
                    Accessible.name: "Drop files here"
                    onEntered: drag => drag.accepted = drag.hasUrls
                    onDropped: drop => {
                        Inspector.open(drop.urls.map(String))
                        drop.acceptProposedAction()
                    }
                }
                QueuePane {
                    anchors.fill: parent
                    anchors.margins: 12
                }
            }
            Card {
                SplitView.fillWidth: true
                SplitView.minimumWidth: 340
                DetailsPane {
                    anchors.fill: parent
                    anchors.margins: 12
                }
            }
        }
    }
}
