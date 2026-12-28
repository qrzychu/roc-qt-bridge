// The app's texts, made by roc-qt from i18n/en.txt: don't edit this file,
// change the files in i18n. `Tr.loginHeader` is a text in the chosen
// language, and so is `Tr.of(Object.prop)` for a prop of the type Tr (Tr.roc).
pragma Singleton
import QtQml

QtObject {
    // Greetings
    readonly property string windowTitle: qsTrId("Window_Title")
    // Language
    readonly property string language: qsTrId("Language")
    // Your name
    readonly property string namePlaceholder: qsTrId("Name_Placeholder")
    // Add one
    readonly property string add: qsTrId("Add")
    // Type your name.
    readonly property string nameMissing: qsTrId("Name_Missing")
    // Hello, %1! Clicks: %2.
    function greeting(a1: string, a2: string): string { return qsTrId("Greeting").arg(a1).arg(a2) }
    // A big number: %1
    function bigNumber(a1: string): string { return qsTrId("Big_Number").arg(a1) }

    // A Tr from Roc, as QML gets it: "LoginHeader", or { FieldInvalid: "Age" },
    // or { DocumentInfo: ["a.png", "640", "480"] } for one with more arguments.
    function of(value: var): string {
        if (value === undefined || value === null)
            return ""
        const tag = typeof value === "string" ? value : Object.keys(value)[0]
        const id = ids[tag]
        if (id === undefined)
            return tag
        const payload = typeof value === "string" ? [] : value[tag]
        // More than one argument is a list from Qt, not a JS array.
        const many = typeof payload === "object" && payload !== null && payload.length !== undefined
        const count = many ? payload.length : 1
        let text = qsTrId(id)
        for (let i = 0; i < count; ++i)
            text = text.arg(many ? payload[i] : payload)
        return text
    }

    readonly property var ids: ({
        WindowTitle: "Window_Title",
        Language: "Language",
        NamePlaceholder: "Name_Placeholder",
        Add: "Add",
        NameMissing: "Name_Missing",
        Greeting: "Greeting",
        BigNumber: "Big_Number"
    })
}
