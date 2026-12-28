import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts

ApplicationWindow {
    width: 420
    height: 300
    visible: true
    title: "Subscription"

    GridLayout {
        anchors.centerIn: parent
        columns: 2
        columnSpacing: 24
        rowSpacing: 16

        Label { text: "Country" }
        RowLayout {
            Repeater {
                model: ["Germany", "Finland", "Norway"]
                Button {
                    required property string modelData
                    text: modelData
                    highlighted: Subscription.country === modelData
                    onClicked: Subscription.country = modelData
                }
            }
        }

        Label { text: "Age" }
        SpinBox {
            editable: true
            Accessible.name: "Age"
            value: Subscription.age
            onValueModified: Subscription.age = value
        }

        Label { text: "Interval" }
        RowLayout {
            Repeater {
                model: ["Monthly", "Quarterly", "Yearly"]
                RadioButton {
                    required property string modelData
                    text: modelData
                    checked: Subscription.duration === modelData
                    onClicked: Subscription.duration = modelData
                }
            }
        }

        Label { text: "Price/month" }
        Label {
            readonly property var locales: ({ Germany: "de_DE", Finland: "fi_FI", Norway: "nb_NO" })
            enabled: Subscription.valid
            font.pixelSize: 24
            Accessible.name: "price " + Subscription.price_per_month
            text: Number(Subscription.price_per_month).toLocaleCurrencyString(Qt.locale(locales[Subscription.country] ?? ""))
        }
    }
}
