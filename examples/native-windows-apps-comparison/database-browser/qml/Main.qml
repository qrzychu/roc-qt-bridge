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

    width: 1100
    height: 760
    minimumWidth: 800
    minimumHeight: 560
    visible: true
    title: "Database Browser"
    color: dark ? "#202020" : "#f3f3f3"

    Component.onCompleted: {
        Database.open("assets/sample.db")
        Database.run()
    }

    FileDialog {
        id: openDialog
        nameFilters: ["SQLite databases (*.db *.sqlite *.sqlite3)"]
        onAccepted: Database.open(selectedFile)
    }
    FileDialog {
        id: exportDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "csv"
        nameFilters: ["CSV (*.csv)"]
        onAccepted: Database.export(selectedFile)
    }

    component Card: Rectangle {
        radius: 8
        color: window.card
        border.color: window.line
    }

    footer: Label {
        padding: 8
        text: Database.status
        Accessible.name: "status: " + text
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        anchors.bottomMargin: 0
        spacing: 12

        RowLayout {
            Label { text: Database.name; font { pixelSize: 24; weight: Font.DemiBold } }
            Label { text: "Read only"; opacity: 0.7; Layout.fillWidth: true }
            Button { text: "Open .db File..."; onClicked: openDialog.open() }
        }

        Card {
            Layout.fillWidth: true
            implicitHeight: problem.implicitHeight + 20
            visible: Database.problem !== ""
            color: window.dark ? "#442726" : "#fde7e9"
            Label {
                id: problem
                anchors { left: parent.left; right: parent.right; margins: 12; verticalCenter: parent.verticalCenter }
                wrapMode: Text.Wrap
                text: "Database error: " + Database.problem
            }
        }

        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Card {
                SplitView.preferredWidth: 240
                SplitView.minimumWidth: 160
                ListView {
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    model: Database.tables
                    delegate: SchemaTable { width: ListView.view.width }
                }
            }

            ColumnLayout {
                SplitView.fillWidth: true
                spacing: 8

                TabBar {
                    id: tabs
                    Layout.leftMargin: 8
                    TabButton { text: "Query"; width: implicitWidth }
                    TabButton { text: "Saved queries"; width: implicitWidth }
                }
                StackLayout {
                    Layout.leftMargin: 8
                    currentIndex: tabs.currentIndex
                    QueryPage { onExportRequested: exportDialog.open() }
                    SavedPage { onEdited: tabs.currentIndex = 0 }
                }
            }
        }
    }
}
