import QtQuick
import QtQuick.Controls.FluentWinUI3

// A time like 09:45, typed or chosen from a list with every half hour.
InputField {
    id: field

    placeholderText: "hh:mm"

    IconButton {
        glyph: ""
        glyphSize: 16
        name: "Times for " + field.label
        onClicked: times.open()

        Popup {
            id: times
            x: parent.width - width
            y: parent.height + 4
            width: 110
            height: 260
            padding: 6
            contentItem: ListView {
                id: list
                clip: true
                model: 48
                currentIndex: -1
                ScrollBar.vertical: ScrollBar { }
                delegate: ItemDelegate {
                    required property int index
                    width: list.width
                    height: 32
                    text: String(Math.floor(index / 2)).padStart(2, "0") + (index % 2 ? ":30" : ":00")
                    highlighted: text === field.text
                    onClicked: {
                        field.edited(text)
                        times.close()
                    }
                }
            }
        }
    }
}
