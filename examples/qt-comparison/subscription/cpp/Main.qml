import QtQuick
import QtQuick.Controls.FluentWinUI3
import QtQuick.Layouts
import SubscriptionApp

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
                    highlighted: Subscription.country === Subscription[modelData]
                    onClicked: Subscription.country = Subscription[modelData]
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
                    checked: Subscription.duration === Subscription[modelData]
                    onClicked: Subscription.duration = Subscription[modelData]
                }
            }
        }

        Label { text: "Price/month" }
        Label {
            readonly property var locales: ["", "de_DE", "fi_FI", "nb_NO"]
            enabled: Subscription.valid
            font.pixelSize: 24
            Accessible.name: "price " + Subscription.pricePerMonth
            text: Number(Subscription.pricePerMonth).toLocaleCurrencyString(Qt.locale(locales[Subscription.country]))
        }
    }
}
