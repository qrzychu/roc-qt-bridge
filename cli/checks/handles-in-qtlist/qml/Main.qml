import QtQuick
import QtQuick.Controls

ApplicationWindow {
    visible: true
    Button { text: "Add"; onClicked: Board.add() }
}
