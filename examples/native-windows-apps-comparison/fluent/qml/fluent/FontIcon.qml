import QtQuick

// A character of Windows' icon font. Windows 10 has the older one.
Text {
    font.family: Qt.fontFamilies().includes("Segoe Fluent Icons") ? "Segoe Fluent Icons" : "Segoe MDL2 Assets"
    font.pixelSize: 16
    color: palette.windowText
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    Accessible.ignored: true
}
