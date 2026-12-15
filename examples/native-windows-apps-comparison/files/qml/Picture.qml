import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A picture from a file, and whether it could be read.
ColumnLayout {
    id: picture

    required property url source

    spacing: 4

    Image {
        id: image
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: status !== Image.Error
        source: picture.source
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        cache: false
        Accessible.role: Accessible.Graphic
        Accessible.name: "Original image"
    }
    Label {
        text: image.status === Image.Ready ? "Image ready" : image.status === Image.Error ? "Could not preview image" : "Decoding image…"
        opacity: 0.7
    }
}
