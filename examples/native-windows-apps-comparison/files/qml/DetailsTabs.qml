import QtQuick
import QtQuick.Controls.FluentWinUI3

TabBar {
    Accessible.name: "File details"
    TabButton { objectName: "preview"; text: "Preview"; width: implicitWidth }
    TabButton { objectName: "fingerprint"; text: "Fingerprint"; width: implicitWidth }
}
