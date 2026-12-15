# The roc-native-windows examples, on Qt

The example apps of [roc-native-windows](https://github.com/lukewilliamboswell/roc-native-windows)
rebuilt on roc-qt, to compare two ways of writing a desktop app in Roc: there,
the interface is Roc code; here, the state is Roc and the interface is QML.

They use the Fluent 2 style that comes with Qt 6.8 (`QtQuick.Controls.FluentWinUI3`).

Where possible, an app passes the original's UI tests (`tests/*.scm`), copied
unchanged. They are under the Universal Permissive License, see
`LICENSE-roc-native-windows.txt`; the apps here are written from scratch.

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/counter

| App | Here | What roc-qt would need first |
| --- | --- | --- |
| [counter](counter) | done | |
| [database-browser](database-browser) | done | |
| http | | HTTP requests that can be cancelled |
| files | | file dialogs, reading and writing files |
| clipboard-history | | the clipboard, a tray icon |
| tcp | | TCP connections, background work |
| [system-monitor](system-monitor) | done | |
| fluent | | a gallery of their controls; mostly QML work here |
| [business-dashboard](business-dashboard) | the game, investment priorities, finance and the log | the order investigation, the pilot charts, exports other than CSV |
| media-player | | audio |
| graphics | | drawing from Roc |
| shaders | | shaders in QML; little Roc in it |
| device-configurator | | serial ports and USB devices |
| terminal-workspace | | a terminal (Windows pseudoconsole) |
