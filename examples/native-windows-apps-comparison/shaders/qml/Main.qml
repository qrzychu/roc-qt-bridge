import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    id: window

    // Windows' setting, as the style sees it.
    readonly property bool dark: palette.windowText.hslLightness > 0.5
    readonly property color card: dark ? "#2b2b2b" : "#fbfbfb"
    readonly property color line: dark ? "#3a3a3a" : "#e5e5e5"

    width: 1000
    height: 720
    minimumWidth: 560
    minimumHeight: 450
    visible: true
    title: "Shader Studio"
    color: dark ? "#202020" : "#f3f3f3"

    FrameAnimation {
        running: ShaderStudio.running
        onTriggered: ShaderStudio.frame(frameTime * 1000)
    }

    component Card: Rectangle {
        default property alias content: inside.data
        radius: 8
        color: window.card
        border.color: window.line
        implicitWidth: inside.implicitWidth + 24
        implicitHeight: inside.implicitHeight + 16
        RowLayout {
            id: inside
            anchors { fill: parent; leftMargin: 12; rightMargin: 12; topMargin: 8; bottomMargin: 8 }
        }
    }

    component Percent: ColumnLayout {
        id: percent
        property string name
        property int value
        signal moved(int value)
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Label { text: percent.name + "  " + percent.value }
        Slider {
            Layout.fillWidth: true
            Accessible.name: percent.name
            from: 0
            to: 100
            value: percent.value
            onMoved: percent.moved(Math.round(value))
        }
    }

    ScrollView {
        id: scroll
        anchors.fill: parent
        contentWidth: availableWidth
        contentHeight: page.implicitHeight + 48

        ColumnLayout {
            id: page
            x: 24
            y: 24
            width: scroll.availableWidth - 48
            height: Math.max(implicitHeight, scroll.availableHeight - 48)
            spacing: 12

            GridLayout {
                columns: window.width < 650 ? 1 : 3
                Label { text: "Shader Studio"; font { pixelSize: 28; weight: Font.DemiBold } }
                Label { text: "Pacing: " + ShaderStudio.pacing; opacity: 0.7; Layout.fillWidth: true }
                Card { Label { text: ShaderStudio.meter; font { weight: Font.DemiBold; features: { "tnum": 1 } } } }
            }

            TabBar {
                Layout.fillWidth: true
                Repeater {
                    model: ShaderStudio.studies
                    TabButton {
                        required property shaderStudioStudiesRow modelData
                        text: modelData.title
                        checked: modelData.selected
                        width: implicitWidth
                        onClicked: ShaderStudio.select(modelData.study)
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 290
                color: window.card

                Preview {
                    id: preview
                    anchors.fill: parent
                    Accessible.role: Accessible.Graphic
                    Accessible.name: "Shader preview: " + ShaderStudio.study
                    shader: ShaderStudio.shader
                    follow: ShaderStudio.pointer
                    dark: window.dark ? 1 : 0
                    time: ShaderStudio.time
                    speed: ShaderStudio.uniforms.speed
                    gloss: ShaderStudio.uniforms.gloss
                    hue: ShaderStudio.uniforms.hue
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 48
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    visible: text !== ""
                    text: GraphicsInfo.api === GraphicsInfo.Software ? "This window is drawn without the graphics card, so the shader can't be shown."
                        : preview.status === ShaderEffect.Error ? preview.log : ""
                }
            }

            GridLayout {
                columns: window.width < 780 ? 1 : 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14
                    Button {
                        text: ShaderStudio.play_label
                        highlighted: true
                        enabled: ShaderStudio.can_play
                        onClicked: ShaderStudio.togglePlay()
                    }
                    Switch { text: "Pointer"; checked: ShaderStudio.pointer; onToggled: ShaderStudio.pointer = checked }
                    Switch { text: "Reduce motion"; checked: ShaderStudio.reduced; onToggled: ShaderStudio.reduced = checked }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    spacing: 6
                    Repeater {
                        model: ShaderStudio.pacings
                        Button {
                            required property shaderStudioPacingsRow modelData
                            text: modelData.label
                            checkable: true
                            autoExclusive: true
                            checked: modelData.selected
                            ToolTip.visible: hovered
                            ToolTip.delay: 600
                            ToolTip.text: modelData.hint
                            onClicked: ShaderStudio.choosePacing(modelData.pacing)
                        }
                    }
                }
            }
            Label { text: ShaderStudio.pacing_hint; opacity: 0.7; Layout.fillWidth: true; wrapMode: Text.Wrap }

            Card {
                Layout.fillWidth: true
                ColumnLayout {
                    spacing: 8
                    Label { text: ShaderStudio.hint; Layout.fillWidth: true; wrapMode: Text.Wrap }
                    RowLayout {
                        spacing: 24
                        Percent { name: "Speed"; value: ShaderStudio.speed; onMoved: value => ShaderStudio.speed = value }
                        Percent { name: "Gloss"; value: ShaderStudio.gloss; onMoved: value => ShaderStudio.gloss = value }
                        Percent { name: "Hue"; value: ShaderStudio.hue; onMoved: value => ShaderStudio.hue = value }
                    }
                }
            }
        }
    }
}
