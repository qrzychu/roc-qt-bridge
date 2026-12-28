import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import CalculatorApp

ApplicationWindow {
    width: 360
    height: 300
    visible: true
    title: "Calculator"

    component Key: Button {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1
    }

    GridLayout {
        anchors.fill: parent
        anchors.margins: 8
        columns: 6

        TextField {
            Layout.columnSpan: 6
            Layout.fillWidth: true
            readOnly: true
            horizontalAlignment: Text.AlignRight
            font.pixelSize: 24
            Accessible.name: "display"
            text: Calculator.display
        }

        Key { Layout.columnSpan: 2; Layout.preferredWidth: 2; text: "Backspace"; onClicked: Calculator.backspace() }
        Key { Layout.columnSpan: 2; Layout.preferredWidth: 2; text: "Clear"; onClicked: Calculator.clear() }
        Key { Layout.columnSpan: 2; Layout.preferredWidth: 2; text: "Clear All"; onClicked: Calculator.clearAll() }

        Key { text: "MC"; onClicked: Calculator.clearMemory() }
        Key { text: "7"; onClicked: Calculator.digit(7) }
        Key { text: "8"; onClicked: Calculator.digit(8) }
        Key { text: "9"; onClicked: Calculator.digit(9) }
        Key { text: "÷"; onClicked: Calculator.divide() }
        Key { text: "Sqrt"; onClicked: Calculator.squareRoot() }

        Key { text: "MR"; onClicked: Calculator.readMemory() }
        Key { text: "4"; onClicked: Calculator.digit(4) }
        Key { text: "5"; onClicked: Calculator.digit(5) }
        Key { text: "6"; onClicked: Calculator.digit(6) }
        Key { text: "×"; onClicked: Calculator.times() }
        Key { text: "x²"; onClicked: Calculator.square() }

        Key { text: "MS"; onClicked: Calculator.setMemory() }
        Key { text: "1"; onClicked: Calculator.digit(1) }
        Key { text: "2"; onClicked: Calculator.digit(2) }
        Key { text: "3"; onClicked: Calculator.digit(3) }
        Key { text: "-"; onClicked: Calculator.minus() }
        Key { text: "1/x"; onClicked: Calculator.reciprocal() }

        Key { text: "M+"; onClicked: Calculator.addToMemory() }
        Key { text: "0"; onClicked: Calculator.digit(0) }
        Key { text: "."; onClicked: Calculator.point() }
        Key { text: "±"; onClicked: Calculator.changeSign() }
        Key { text: "+"; onClicked: Calculator.plus() }
        Key { text: "="; highlighted: true; onClicked: Calculator.equals() }
    }
}
