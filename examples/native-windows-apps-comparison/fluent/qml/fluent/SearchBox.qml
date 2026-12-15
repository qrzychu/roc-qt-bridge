import QtQuick
import QtQuick.Controls.FluentWinUI3

// A text field with a magnifier and a button to clear it; Escape clears too.
TextField {
    id: field

    signal edited(string text)

    rightPadding: 60
    onTextEdited: edited(text)
    Keys.onEscapePressed: event => {
        event.accepted = text !== ""
        if (text !== "")
            edited("")
    }

    FontIcon {
        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
        text: ""
        font.pixelSize: 13
        opacity: 0.7
    }
    IconButton {
        anchors { right: parent.right; rightMargin: 32; verticalCenter: parent.verticalCenter }
        implicitWidth: 24
        implicitHeight: 24
        visible: field.text !== ""
        glyph: ""
        glyphSize: 10
        name: "Clear"
        onClicked: field.edited("")
    }
}
