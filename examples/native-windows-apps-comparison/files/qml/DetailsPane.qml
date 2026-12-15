import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// The selected file: what is in it, and its fingerprint.
ColumnLayout {
    spacing: 8

    FileHeading {
        Layout.fillWidth: true
        visible: Inspector.name !== ""
        name: Inspector.name
        size: Inspector.size
        kind: Inspector.kind
    }
    Label {
        Layout.fillWidth: true
        visible: Inspector.name === ""
        text: Inspector.idle
        color: !Inspector.refused ? palette.windowText : palette.windowText.hslLightness > 0.5 ? "#ff99a4" : "#c42b1c"
        wrapMode: Text.Wrap
    }

    DetailsTabs { id: tabs }

    StackLayout {
        currentIndex: tabs.currentIndex

        Item {
            TextPreview { anchors.fill: parent; visible: Inspector.picture === "" }
            // Only there for a picture.
            Loader {
                anchors.fill: parent
                active: Inspector.picture !== ""
                sourceComponent: PicturePreview { source: Inspector.picture }
            }
        }
        ColumnLayout {
            spacing: 8
            Label {
                Layout.fillWidth: true
                text: Inspector.digest
                wrapMode: Text.WrapAnywhere
                font.family: "Consolas"
            }
            Button { text: "Copy SHA-256"; enabled: Inspector.can_copy; onClicked: Inspector.copyDigest() }
            Label { text: Inspector.copy_status }
            Item { Layout.fillHeight: true }
        }
    }
}
