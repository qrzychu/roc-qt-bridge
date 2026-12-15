import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import "fluent"
import "fluent/tones.js" as Tones

DemoPage {
    DemoCard {
        title: "Buttons & Hyperlinks"
        caption: "Four kinds of button, one that is off, and a link."
        Flow {
            Layout.fillWidth: true
            spacing: 8
            Button { text: "Standard"; onClicked: Basics.press("Standard button") }
            Button { text: "Accent"; highlighted: true; onClicked: Basics.press("Accent button") }
            Button { text: "Subtle"; flat: true; onClicked: Basics.press("Subtle button") }
            Button {
                text: "Critical"
                highlighted: true
                palette.accent: Tones.ink("critical", Look.dark, "")
                onClicked: Basics.press("Critical button")
            }
            Button { text: "Disabled"; enabled: false }
        }
        Label {
            text: "<a href='link'>A link</a>"
            textFormat: Text.StyledText
            linkColor: palette.accent
            onLinkActivated: Basics.press("the link")
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }
        Choice {
            Layout.maximumWidth: 280
            label: "Accent role"
            options: [{ key: "cta", label: "Primary call to action" }, { key: "nav", label: "Navigation selection pill" }, { key: "focus", label: "Keyboard focus stroke" }]
            key: Basics.role
            onChosen: key => Basics.role = key
        }
        RowLayout {
            spacing: 8
            Label { Layout.fillWidth: true; text: Basics.note; wrapMode: Text.Wrap }
            Badge { text: "Clicks: " + Basics.clicks }
            Button { text: "Reset counter"; flat: true; enabled: Basics.clicks > 0; onClicked: Basics.resetClicks() }
        }
    }
    DemoCard {
        title: "Sliders & Ranges"
        caption: "One value, and a range with two handles."
        RowLayout {
            spacing: 14
            ColumnLayout {
                Label { text: "Corner radius (DIP)" }
                Slider {
                    Layout.fillWidth: true
                    Accessible.name: "Corner radius (DIP)"
                    from: 0; to: 24
                    value: Basics.radius
                    onMoved: Basics.radius = Math.round(value)
                }
            }
            Rectangle { implicitWidth: 72; implicitHeight: 48; radius: Basics.radius; color: Qt.alpha(palette.accent, 0.16); border.color: palette.accent }
        }
        Caption { text: "Radius: " + Basics.radius + " DIP" }
        Label { text: "Luminance window" }
        RangeSlider {
            Layout.fillWidth: true
            Accessible.name: "Luminance window"
            from: 0; to: 100
            first { value: Basics.low; onMoved: Basics.low = Math.round(first.value) }
            second { value: Basics.high; onMoved: Basics.high = Math.round(second.value) }
        }
        Caption { text: Basics.range_note }
    }
    DemoCard {
        title: "Checkboxes & Aggregate"
        caption: "The first box stands for the other three."
        CheckBox {
            text: "Enable all Fluent effects"
            tristate: true
            checkState: Basics.effects
            nextCheckState: () => checkState // Roc decides
            onClicked: Basics.toggleEffects()
        }
        CheckBox { Layout.leftMargin: 28; text: "Rounded 8 DIP corners"; checked: Basics.rounded; onToggled: Basics.rounded = checked }
        CheckBox { Layout.leftMargin: 28; text: "Animate placeholders"; checked: Basics.motion; onToggled: Basics.motion = checked }
        CheckBox { Layout.leftMargin: 28; text: "High-visibility focus ring"; checked: Basics.focus; onToggled: Basics.focus = checked }
    }
    DemoCard {
        title: "Toggles & RadioGroup"
        caption: "Two switches, and the density of the whole window."
        Switch { text: "Adaptive Mica"; checked: Basics.adaptive; onToggled: Basics.adaptive = checked }
        Switch { text: "Compact rows"; checked: Basics.compact_rows; onToggled: Basics.compact_rows = checked }
        Flow {
            Layout.fillWidth: true
            spacing: 12
            Accessible.role: Accessible.Grouping
            Accessible.name: "Control density"
            Repeater {
                model: [{ key: "comfortable", label: "Comfortable" }, { key: "standard", label: "Standard" }, { key: "compact", label: "Compact" }]
                RadioButton {
                    required property var modelData
                    readonly property string key: modelData.key
                    text: modelData.label
                    checked: Look.density === key
                    onClicked: Look.density = key
                }
            }
        }
    }
    DemoCard {
        title: "Forms NumberBox & Precision Range"
        caption: "Type a number or a sum, like 12 * 3."
        RowLayout {
            spacing: Look.gap
            InputField {
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                label: "Seat count"
                text: Basics.seats
                note: Basics.seats_problem
                tone: "error"
                onEdited: text => Basics.seats = text
                IconButton { glyph: ""; name: "Fewer seats"; onClicked: Basics.addSeats(-1) }
                IconButton { glyph: ""; name: "More seats"; onClicked: Basics.addSeats(1) }
            }
            InputField {
                Layout.preferredWidth: 1
                Layout.alignment: Qt.AlignTop
                label: "Unit price"
                text: Basics.price
                note: Basics.price_problem
                tone: "error"
                onEdited: text => Basics.price = text
            }
        }
        Label { text: Basics.total; font.weight: Font.DemiBold }
        Caption { text: Basics.total_price }
    }
    DemoCard {
        title: "Forms 3-Step Wizard & UndoStack"
        caption: Basics.wizard_note
        RowLayout {
            spacing: 8
            Repeater {
                model: ["Identity", "Budget", "Review"]
                RowLayout {
                    id: stepper
                    required property string modelData
                    required property int index
                    readonly property bool done: index < Basics.step
                    readonly property bool active: index === Basics.step
                    spacing: 8
                    Rectangle {
                        implicitWidth: 24; implicitHeight: 24; radius: 12
                        color: stepper.done || stepper.active ? palette.accent : Qt.alpha(palette.windowText, 0.1)
                        Label {
                            anchors.centerIn: parent
                            text: stepper.index + 1
                            font { pixelSize: 12; weight: Font.DemiBold }
                            color: stepper.done || stepper.active ? (Look.dark ? "black" : "white") : palette.windowText
                        }
                    }
                    Label { text: stepper.modelData; font.weight: stepper.active ? Font.DemiBold : Font.Normal }
                    Rectangle { visible: stepper.index < 2; implicitWidth: 20; implicitHeight: 1; color: Qt.alpha(palette.windowText, 0.3) }
                }
            }
        }
        ColumnLayout {
            visible: Basics.step === 0
            spacing: 8
            InputField {
                label: "Wizard project name"
                text: Basics.project
                note: Basics.project_problem
                tone: "error"
                onEdited: text => Basics.project = text
                onFinished: Basics.pauseProject()
                IconButton { glyph: ""; name: "Undo name"; enabled: Basics.can_undo; onClicked: Basics.undoProject() }
                IconButton { glyph: ""; name: "Redo name"; enabled: Basics.can_redo; onClicked: Basics.redoProject() }
            }
            InputField {
                label: "Contact email"
                text: Basics.email
                note: Basics.email_note
                tone: Basics.email_tone
                onEdited: text => Basics.email = text
            }
        }
        InputField {
            visible: Basics.step === 1
            label: "Monthly allocation"
            text: Basics.budget
            note: Basics.budget_problem || Basics.allocation
            tone: Basics.budget_problem ? "error" : ""
            onEdited: text => Basics.budget = text
        }
        ColumnLayout {
            visible: Basics.step === 2
            spacing: 4
            Label { text: "Workspace: " + Basics.project; font.weight: Font.DemiBold }
            Label { text: Basics.email }
            Label { text: Basics.allocation }
        }
        Item { Layout.fillHeight: true }
        RowLayout {
            spacing: 8
            Button { text: "Back"; enabled: Basics.step > 0; onClicked: Basics.back() }
            Button { text: Basics.step < 2 ? "Next" : "Finish"; highlighted: true; enabled: Basics.step_is_good; onClicked: Basics.next() }
        }
    }
}
