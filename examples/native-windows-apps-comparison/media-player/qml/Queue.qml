pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

Rectangle {
    id: queue

    radius: 16
    color: "#151b2a"
    border.color: "#273146"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 14

        RowLayout {
            Label { text: "Queue"; font { pixelSize: 20; weight: Font.DemiBold } }
            Item { Layout.fillWidth: true }
            Label { text: Aurora.place; opacity: 0.7 }
        }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 6
            model: Aurora.songs
            delegate: AbstractButton {
                id: row
                required property auroraSongsRow modelData
                required property int index

                width: ListView.view.width
                padding: 10
                Accessible.name: "Play " + modelData.title
                onClicked: Aurora.choose(index)

                background: Rectangle {
                    radius: 10
                    color: row.modelData.selected ? "#25374f" : row.hovered ? "#30415c" : "transparent"
                    border.color: row.visualFocus ? "#70e2f5" : row.modelData.selected ? "#3e5c7a" : "transparent"
                }
                contentItem: RowLayout {
                    spacing: 12
                    Rectangle {
                        implicitWidth: 48
                        implicitHeight: 48
                        radius: 8
                        gradient: Gradient {
                            GradientStop { position: 0; color: row.modelData.film ? "#28535e" : "#5467dc" }
                            GradientStop { position: 1; color: row.modelData.film ? "#256ba6" : "#a445e8" }
                        }
                        Label {
                            anchors.centerIn: parent
                            text: row.modelData.film ? "" : ""
                            font { family: "Segoe Fluent Icons"; pixelSize: 20 }
                        }
                    }
                    ColumnLayout {
                        spacing: 2
                        Label { text: row.modelData.title; font.weight: Font.DemiBold; elide: Text.ElideRight; textFormat: Text.PlainText; Layout.fillWidth: true }
                        Label { text: row.modelData.artist; font.pixelSize: 12; opacity: 0.7; elide: Text.ElideRight; Layout.fillWidth: true }
                    }
                }
            }
        }
        RowLayout {
            Item { Layout.fillWidth: true }
            Button {
                text: "Manage"
                onClicked: menu.popup(0, -menu.height)
                Menu {
                    id: menu
                    MenuItem { text: "Remove current item"; enabled: Aurora.can_remove; onTriggered: Aurora.removeCurrent() }
                    MenuItem { text: "Restore collection"; onTriggered: Aurora.restore() }
                }
            }
        }
    }
}
