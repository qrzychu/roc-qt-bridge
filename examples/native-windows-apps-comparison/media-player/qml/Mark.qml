import QtQuick

// Aurora's mark: five bars.
Row {
    id: mark

    property bool small: false

    spacing: small ? 2 : 3
    Repeater {
        model: [{ height: 10, color: "#56e7f4" }, { height: 22, color: "#5bcdfd" }, { height: 32, color: "#7aa6ff" },
                { height: 18, color: "#9884ff" }, { height: 10, color: "#b981ff" }]
        Rectangle {
            required property var modelData
            anchors.verticalCenter: parent.verticalCenter
            width: mark.small ? 2 : 4
            height: modelData.height / (mark.small ? 2 : 1)
            radius: 2
            color: modelData.color
        }
    }
}
