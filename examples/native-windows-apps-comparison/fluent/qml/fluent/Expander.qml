import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A header that shows or hides what is under it. Bind `expanded`, and change it
// when `toggled` says so.
Rectangle {
    id: expander

    property string title
    property string caption
    property string glyph
    property bool expanded: false
    default property alias content: body.data

    signal toggled(bool expanded)

    implicitWidth: 320
    implicitHeight: header.height + (expanded ? body.implicitHeight + 32 : 0)
    radius: 6
    clip: true
    color: Qt.tint(palette.alternateBase, Qt.alpha(palette.windowText, 0.02))
    border.color: Qt.alpha(palette.windowText, 0.09)
    Behavior on implicitHeight { NumberAnimation { duration: 167; easing.type: Easing.OutCubic } }

    AbstractButton {
        id: header
        width: parent.width
        height: 56
        Accessible.name: expander.title
        onClicked: expander.toggled(!expander.expanded)
        background: Rectangle {
            radius: 6
            color: Qt.alpha(palette.windowText, header.pressed ? 0.03 : header.hovered ? 0.05 : 0)
        }
        contentItem: RowLayout {
            spacing: 14
            FontIcon { Layout.leftMargin: 14; visible: text !== ""; text: expander.glyph }
            ColumnLayout {
                Layout.leftMargin: expander.glyph ? 0 : 14
                spacing: 0
                Label { Layout.fillWidth: true; text: expander.title; elide: Text.ElideRight }
                Caption { Layout.fillWidth: true; visible: text !== ""; text: expander.caption; wrapMode: Text.NoWrap; elide: Text.ElideRight }
            }
            FontIcon {
                Layout.rightMargin: 16
                text: ""
                font.pixelSize: 12
                rotation: expander.expanded ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: 167 } }
            }
        }
    }
    Rectangle {
        y: header.height
        width: parent.width
        height: 1
        visible: expander.expanded
        color: Qt.alpha(palette.windowText, 0.09)
    }
    ColumnLayout {
        id: body
        visible: expander.expanded
        anchors { left: parent.left; right: parent.right; top: header.bottom; margins: 16 }
        spacing: 8
    }
}
