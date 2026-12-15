import QtQuick

// The lines of `Terminal`, the cursor, and the keyboard for it.
Rectangle {
    id: view

    readonly property real cellWidth: metrics.advanceWidth / 100
    readonly property real cellHeight: Math.ceil(metrics.height * 1.1)
    readonly property int columns: Math.floor((width - 2 * grid.x) / cellWidth)
    readonly property int rows: Math.floor((height - 2 * grid.y) / cellHeight)

    function tellSize() {
        if (columns > 0 && rows > 0)
            Terminal.resize({ columns: columns, rows: rows })
    }

    onColumnsChanged: tellSize()
    onRowsChanged: tellSize()

    radius: 8
    color: "#10151e"
    border.color: activeFocus ? "#609efd" : "transparent"
    clip: true
    activeFocusOnTab: true
    Accessible.role: Accessible.Terminal
    Accessible.name: "Terminal"

    TextMetrics {
        id: metrics
        font { family: Qt.fontFamilies().includes("Cascadia Mono") ? "Cascadia Mono" : "Consolas"; pixelSize: 14 }
        text: "0".repeat(100)
    }

    Keys.onShortcutOverride: event => event.accepted = true
    Keys.onPressed: event => {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0
        if (ctrl && shift && event.key === Qt.Key_C)
            Terminal.copyScreen()
        else if (ctrl && shift && event.key === Qt.Key_V)
            Terminal.paste()
        else
            Terminal.press({ key: event.key, text: event.text, shift: shift, ctrl: ctrl, alt: (event.modifiers & Qt.AltModifier) !== 0 })
        event.accepted = true
    }

    TapHandler { onTapped: view.forceActiveFocus() }
    WheelHandler {
        property real rest: 0
        onWheel: event => {
            // Three lines for a step of the wheel; a touchpad has smaller steps.
            rest += event.angleDelta.y / 40
            const lines = Math.trunc(rest)
            rest -= lines
            if (lines !== 0)
                Terminal.scroll(lines)
        }
    }

    Item {
        id: grid
        x: 10
        y: 8

        Repeater {
            model: Terminal.lines
            delegate: Item {
                id: row
                required property int index
                required property terminalLinesRow modelData
                y: index * view.cellHeight
                readonly property var runs: modelData.runs
                Accessible.role: Accessible.StaticText
                Accessible.name: modelData.text

                Repeater {
                    // By number, so that a line that changes keeps its items.
                    model: row.runs.length
                    delegate: Rectangle {
                        id: run
                        required property int index
                        readonly property var piece: row.runs[index] ?? { x: 0, width: 0, text: "", fg: "white", bg: "", bold: false }
                        x: piece.x * view.cellWidth
                        width: piece.width * view.cellWidth
                        height: view.cellHeight
                        color: piece.bg || "transparent"
                        Text {
                            height: parent.height
                            verticalAlignment: Text.AlignVCenter
                            textFormat: Text.PlainText
                            font { family: metrics.font.family; pixelSize: metrics.font.pixelSize; bold: run.piece.bold }
                            color: run.piece.fg
                            text: run.piece.text
                        }
                    }
                }
            }
        }

        Rectangle {
            visible: Terminal.cursor_shown
            x: Terminal.cursor_x * view.cellWidth
            y: (Terminal.cursor_y + 1) * view.cellHeight - height
            width: view.cellWidth
            height: view.activeFocus ? 3 : 1
            color: "#81d0ff"
        }
    }
}
