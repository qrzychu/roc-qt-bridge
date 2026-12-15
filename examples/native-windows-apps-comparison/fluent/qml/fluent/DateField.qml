import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// A date like 2027-03-15, typed or chosen in a calendar. The app checks what is
// typed: bind `text`, `note` and `tone`.
InputField {
    id: field

    function iso(date) { return date.toLocaleDateString(Qt.locale("C"), "yyyy-MM-dd") }

    placeholderText: "yyyy-mm-dd"

    IconButton {
        glyph: ""
        glyphSize: 16
        name: "Calendar for " + field.label
        onClicked: {
            const typed = Date.fromLocaleDateString(Qt.locale("C"), field.text, "yyyy-MM-dd")
            const start = isNaN(typed.getTime()) ? new Date() : typed
            grid.month = start.getMonth()
            grid.year = start.getFullYear()
            calendar.open()
        }

        Popup {
            id: calendar
            x: parent.width - width
            y: parent.height + 4
            padding: 12

            function turn(months) {
                const first = new Date(grid.year, grid.month + months, 1)
                grid.year = first.getFullYear()
                grid.month = first.getMonth()
            }

            contentItem: ColumnLayout {
                spacing: 8
                RowLayout {
                    Label {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        text: new Date(grid.year, grid.month, 1).toLocaleDateString(grid.locale, "MMMM yyyy")
                        font.weight: Font.DemiBold
                    }
                    IconButton { glyph: ""; name: "Previous month"; onClicked: calendar.turn(-1) }
                    IconButton { glyph: ""; name: "Next month"; onClicked: calendar.turn(1) }
                }
                DayOfWeekRow {
                    locale: grid.locale
                    spacing: 8
                    padding: 0
                    delegate: Caption {
                        width: 34
                        required property string shortName
                        horizontalAlignment: Text.AlignHCenter
                        text: shortName.slice(0, 2)
                    }
                }
                MonthGrid {
                    id: grid
                    locale: Qt.locale("en_GB") // Monday first
                    spacing: 8
                    padding: 0
                    onClicked: date => {
                        field.edited(field.iso(date))
                        calendar.close()
                    }
                    delegate: Label {
                        id: day
                        required property var model
                        readonly property bool here: model.month === grid.month
                        readonly property bool chosen: here && field.iso(model.date) === field.text
                        width: 34
                        height: 34
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: model.day
                        color: chosen ? palette.window : Qt.alpha(palette.windowText, here ? 1 : 0.4)
                        background: Rectangle {
                            radius: 17
                            color: day.chosen ? palette.accent : "transparent"
                            border.color: day.model.today ? palette.accent : "transparent"
                        }
                    }
                }
            }
        }
    }
}
