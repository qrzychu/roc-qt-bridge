import QtQuick
import QtQuick.Controls.FluentWinUI3

ApplicationWindow {
    visible: true
    Button { text: "Add"; onClicked: Board.add() }
}
