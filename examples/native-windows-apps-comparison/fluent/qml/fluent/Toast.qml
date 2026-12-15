import QtQuick

// A message that goes away by itself after `seconds` on screen, unless the mouse
// is over it.
InfoBar {
    id: toast

    property real seconds: 4

    signal expired

    width: 340
    closable: true

    HoverHandler { id: hover }
    Timer {
        interval: toast.seconds * 1000
        running: !hover.hovered
        onTriggered: toast.expired()
    }
    NumberAnimation on opacity { from: 0; to: 1; duration: 167 }
}
