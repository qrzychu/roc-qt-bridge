import QtQuick
import QtQuick.Controls.FluentWinUI3

// A pill to switch on and off, or with `removable` one to take away.
AbstractButton {
    id: chip

    property bool on: false
    property bool removable: false

    leftPadding: 12
    rightPadding: 12
    implicitHeight: 28
    implicitWidth: row.implicitWidth + 24
    Accessible.name: removable ? "Remove " + text : text
    background: Rectangle {
        radius: height / 2
        color: chip.on ? Qt.alpha(palette.accent, chip.hovered ? 0.24 : 0.16) : Qt.alpha(palette.windowText, chip.hovered ? 0.1 : 0.05)
        border.color: chip.on ? palette.accent : Qt.alpha(palette.windowText, 0.14)
    }
    contentItem: Row {
        id: row
        spacing: 6
        FontIcon { visible: chip.on; anchors.verticalCenter: parent.verticalCenter; text: ""; font.pixelSize: 11 }
        Label { anchors.verticalCenter: parent.verticalCenter; text: chip.text; font.pixelSize: 13 }
        FontIcon { visible: chip.removable; anchors.verticalCenter: parent.verticalCenter; text: ""; font.pixelSize: 9 }
    }
}
