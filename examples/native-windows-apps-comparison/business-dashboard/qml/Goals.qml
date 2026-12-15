import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

// How the quarter stands on its three targets.
Panel {
    id: panel

    component Figure: ColumnLayout {
        id: figure
        property string name
        property string value
        property string note
        property color noteColor: panel.look.quiet
        spacing: 2
        Label { text: figure.name; color: panel.look.quiet; font.pixelSize: 12 }
        Label { text: figure.value; Accessible.name: figure.name + " so far: " + text; font { pixelSize: 20; weight: Font.DemiBold } }
        Label { text: figure.note; color: figure.noteColor; font.pixelSize: 12 }
    }

    heading: Quarter.quarter_title

    RowLayout {
        Note { look: panel.look; text: "Deliver at least 95% of demand, earn a 14% operating margin and lose no more than 145 pallets in 13 weeks." }
        Label { text: Quarter.scenario_label; color: panel.look.quiet; font.pixelSize: 12 }
    }
    RowLayout {
        spacing: 40
        Repeater {
            model: Quarter.goals
            Figure {
                required property quarterGoalsRow modelData
                name: modelData.name
                value: modelData.known ? modelData.value : "–"
                note: (!modelData.known ? "" : modelData.met ? "✓ " : "✗ ") + modelData.target
                noteColor: !modelData.known ? panel.look.quiet : modelData.met ? panel.look.good : panel.look.bad
            }
        }
        Figure { name: "Profit"; value: Quarter.quarter_profit; note: "in all closed weeks" }
    }
}
