# The roc-native-windows examples, on Qt

The example apps of [roc-native-windows](https://github.com/lukewilliamboswell/roc-native-windows)
rebuilt on roc-qt, to compare two ways of writing a desktop app in Roc: there,
the interface is Roc code; here, the state is Roc and the interface is QML.

They use the Fluent 2 style that comes with Qt 6.8 (`QtQuick.Controls.FluentWinUI3`).

Where possible, an app passes the original's UI tests (`tests/*.scm`), copied
unchanged. They are under the Universal Permissive License, see
`LICENSE-roc-native-windows.txt`; the apps here are written from scratch.

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/counter

Each app, with hot reload, and as a folder that runs on a Windows computer without Qt
(`<app>\build\package\<name>\`, see [the main README](../../README.md#giving-an-app-to-someone-package)):

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/counter
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/counter

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/database-browser
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/database-browser

| App | Here | What roc-qt would need first |
| --- | --- | --- |
| [counter](counter) | done | |
| [database-browser](database-browser) | done | |
| [http](http) | done | |
| [files](files) | done, without printing and command line files | |
| [clipboard-history](clipboard-history) | done; the tray icon and the real clipboard are not tested | |
| [tcp](tcp) | done | |
| [system-monitor](system-monitor) | done | |
| [fluent](fluent) | done; Mica is painted, and the window frame is untried on a real window | |
| [business-dashboard](business-dashboard) | the game, investment priorities, finance and the log | the order investigation, the pilot charts, exports other than CSV |
| [media-player](media-player) | done | |
| [graphics](graphics) | done, without printing and copying a picture | |
| [shaders](shaders) | done, except uncapped rendering | |
| [device-configurator](device-configurator) | done with simulated devices; the real connection has never been tried with hardware | |
| [terminal-workspace](terminal-workspace) | done; only run with Command Prompt so far, not PowerShell or WSL | |

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. Every app has a
"Building from scratch" section with its commands. Most need nothing beyond the `qt6-main` package; these need more:

| App | Needs |
| --- | --- |
| [business-dashboard](business-dashboard), [system-monitor](system-monitor) | `qt6-graphs` (Qt Graphs; brings Qt Quick 3D) |
| [media-player](media-player) | `qt6-multimedia` (with a GPL build of ffmpeg), installed before `roc-qt host` so that the `RocQt.Audio` module is built |
| [tcp](tcp) | Python 3, only for the optional local test server |
| [terminal-workspace](terminal-workspace) | Windows 10 or later (pseudoconsole) |
| [shaders](shaders), [media-player](media-player) | `qsb.exe` (in `qt6-main`), only to rebuild the shaders |
