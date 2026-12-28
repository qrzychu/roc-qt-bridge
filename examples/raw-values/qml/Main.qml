import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// What QML gets of the raw values (see main.roc), and what it sends back.
ApplicationWindow {
    width: 600
    height: 300
    visible: true
    title: "Raw values"

    function hex(buffer: var): string {
        return Array.from(new Uint8Array(buffer)).map(b => b.toString(16).padStart(2, "0")).join(" ")
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        Row {
            spacing: 6
            Button { text: "Send bytes"; onClicked: Raw.setBytes(new Uint8Array([9, 8, 7]).buffer) }
            Button { text: "Send date"; onClicked: Raw.setAt(new Date(Date.UTC(2000, 0, 1))) }
            Button { text: "Grow"; onClicked: Raw.grow() }
        }
        Label { text: "bytes: " + hex(Raw.bytes); Accessible.name: text }
        Label { text: "bytes are an ArrayBuffer: " + (Raw.bytes instanceof ArrayBuffer); Accessible.name: text }
        Label { text: "words: " + hex(Raw.words); Accessible.name: text }
        Label { text: "at is a Date: " + (Raw.at instanceof Date); Accessible.name: text }
        Label { text: "at: " + Raw.at.getTime(); Accessible.name: text }
        Label { text: "size: " + Raw.size; Accessible.name: text }
    }
}
