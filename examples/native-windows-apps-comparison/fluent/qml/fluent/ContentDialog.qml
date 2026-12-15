import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// WinUI's modal dialog: a title, content, and two buttons of the same width on a
// strip below.
Flyout {
    id: dialog

    property string title
    property string primaryText: "OK"
    property string closeText: "Cancel"
    default property alias body: content.data

    signal accepted

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(440, (parent?.width ?? 440) - 32)
    // The style sets these four and not `padding`, and leaves room for a shadow.
    leftPadding: 0; rightPadding: 0; topPadding: 0; bottomPadding: 0
    leftInset: 0; rightInset: 0; topInset: 0; bottomInset: 0
    modal: true
    focus: true
    background: Rectangle {
        radius: 8
        color: palette.alternateBase
        border.color: Qt.alpha(palette.windowText, 0.2)
    }

    contentItem: ColumnLayout {
        Accessible.role: Accessible.Dialog
        Accessible.name: dialog.title
        spacing: 0
        ColumnLayout {
            id: content
            Layout.margins: 24
            spacing: 12
            Label { Layout.fillWidth: true; text: dialog.title; wrapMode: Text.Wrap; font { pixelSize: 20; weight: Font.DemiBold } }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 80
            bottomLeftRadius: 8
            bottomRightRadius: 8
            color: Qt.alpha(palette.windowText, 0.04)
            RowLayout {
                anchors { fill: parent; margins: 24 }
                spacing: 8
                Button { Layout.fillWidth: true; Layout.preferredWidth: 1; highlighted: true; text: dialog.primaryText; onClicked: dialog.accepted() }
                Button { Layout.fillWidth: true; Layout.preferredWidth: 1; text: dialog.closeText; onClicked: dialog.dismissed() }
            }
        }
    }
}
