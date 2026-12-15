import QtQuick

// A placeholder for something that is still loading.
Rectangle {
    id: skeleton

    property bool animated: true

    implicitWidth: 120
    implicitHeight: 14
    radius: 4
    color: Qt.alpha(palette.windowText, 0.1)
    SequentialAnimation on opacity {
        running: skeleton.animated && skeleton.visible
        loops: Animation.Infinite
        alwaysRunToEnd: true
        NumberAnimation { to: 0.45; duration: 700; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: 700; easing.type: Easing.InOutSine }
    }
}
