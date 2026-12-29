# roc-qt

A Roc platform for Qt Quick apps. The app logic is Roc: each object is a pure
state machine. Qt shows it through QML, and the C++ host connects the two.

```roc
counter = QtObject.address(Counter)

qt_counter = QtObject.create(counter, "/counter")
	.with_public_props(|state| { count: state.count, dirty: state.unsaved > 0 })
	.with_slots(|{ state, .. }, slot| match slot { Update(Inc) => Ok((step(state, 1), [])) ... })
```

```qml
Label { text: "Count: " + Counter.count + (Counter.dirty ? " (unsaved)" : "") }
Button { text: "+"; onClicked: Counter.send("Update", "Inc") }
Connections { target: Counter; function onSaved(payload) { console.log(payload.count) } }
```

Each Roc object becomes a real `QObject`, a QML singleton type (`Counter`, from `import Roc`), with:

- typed `Q_PROPERTY`s with NOTIFY signals for the public props;
- native list models for `List` props;
- one Qt signal per tag of its signal type (`[CounterAtZero, Saved({ count : U64 })]`);
- `send(tag, payload)` for slots;
- writable props for two-way bindings: fields that are only stored (`with_setters_for`), or
  through slots like `SetDraft`.

To see what apps look like, start with [the showcase](docs/showcase.md).

Roc diffs the props, and only changed fields cross into Qt: of a list only the
rows that changed, and of a group of objects only the one that changed. See
[the native boundary](docs/native-boundary.md) for what crosses and why.

## Layout

| Path | What |
| --- | --- |
| `platform/` | The Roc platform: `QtObject` (builder), `QApp`, `Entity`, `QtValue` (the value format), `QtBytes`, `QtWords` and `QtDateTime` (raw values), `QtList`, `QtCache` and `QtView` (long lists and tables), `Slots`, `Host`, `Logger`, `SQLite`, `Drawing`, `Text`, and the host features `Files`, `Clipboard`, `Http`, `Tcp`, `Telemetry`, `Motion`, `Taskbar`, `Translations`, `WindowFrame`, `Pty`, `Devices`, `Service`. `main.roc` is the platform, `dev.roc` the same for hot reload |
| `host/` | The C++/Qt host (`host.lib`, and `roc_qt_dev.exe` for `dev` and `ui-test`): `RocObject` (dynamic QObject), `RocGroup`, `RocListModel`, `Host` (objects, invoke, hot reload), and one file for each host feature. `host/audio` is `RocQt.Audio`, a QML module of its own |
| `cli/roc-qt.roc` | The CLI, written in Roc (basic-cli). `cli/I18n.roc` makes an app's translations |
| `examples/todos` | A todo list in which every todo is an object of its own (`create_many`), and a writable `draft` validated as you type |
| `examples/todos-elm` | The same todo list as one object, Elm style: one state, a pure `update`, rows as plain records |
| `examples/todos-modules` | The same todo list with each object in a file of its own, and the annotations that takes. [The three styles compared](examples/todos-styles.md) |
| `examples/pin-lock` | A state with an opaque type (`::`) in it: the PIN and the rules for it live in `Lock.roc`, out of reach of the rest of the app and of QML |
| `examples/prop-mistakes` | Two mistakes in the props that stop an app at start, and the UI test that expects their messages |
| `examples/raw-values` | Bytes, 32-bit words and a point in time as QML's own `ArrayBuffer` and `Date`, both ways and through a hot reload |
| `examples/translations` | Texts in English, Polish and Spanish, switched at once: texts Roc chooses (with arguments), texts QML shows, numbers, and Qt's own. A wrong name is a compile error on both sides. See [Translations](#translations) |
| `examples/long-list` | 10,000 rows as a `QtList`: a change to one row costs the same as in a list of five |
| `examples/data-grid` | A table of 10,000 people from a `QtCache`: search, sort by column, scrolling through all rows, edits in place, live updates; with a grid component in QML |
| `examples/roc-and-cpp` | Roc working out a savings calculator, Qt Graphs (a C++ library) drawing it |
| `examples/qt-comparison` | Qt's own examples (calculator, contact list, subscription), with the logic in Roc and in C++, and the same UI tests for both |
| `examples/native-windows-apps-comparison` | The apps of roc-native-windows rebuilt on roc-qt, from a counter to a media player and a terminal |
| `docs/` | [Showcase](docs/showcase.md) (what the code of each example looks like, and how it compares), [architecture](docs/architecture.md), [native boundary](docs/native-boundary.md), [hot reload](docs/hot-reload.md), [memory and speed](docs/performance.md) |
| `TODO.md` | What is not done |

## Building from scratch

For a Windows 10 or 11 x64 computer with nothing on it. Everything is built from a clone; nothing is
installed system-wide except Visual Studio's build tools.

The examples assume this layout, which the CLI looks for by default: the clone is `...\qt\roc-qt-bridge`, Qt is in
`...\qt\tools\qtenv` (next to the clone, in a folder called `tools`), and the Roc source is in `...\roc` (two levels up).
`ROC_QT_PREFIX` and `ROC_QT_GLUE_SPEC` change the last two.

**1. Roc 0.1.0.** `roc version` has to say `Roc compiler version 0.1.0`, and `roc` has to be on `PATH`. This is the
Zig-based compiler of [roc-lang/roc](https://github.com/roc-lang/roc), tag `0.1.0`; its `BUILDING_FROM_SOURCE.md` says how
to build it (Zig 0.17.1, `zig build roc`). Newer builds are not tried: see "Before updating Roc" in [TODO.md](TODO.md).

**2. Visual Studio 2022 Build Tools** (17.x; VS 2026, 18.x, does not work: the CLI asks `vswhere` for `[17.0,18.0)`).
In the installer pick the workload **Desktop development with C++**. The parts the CLI uses are:

- MSVC v143 x64/x86 build tools (the component `Microsoft.VisualStudio.Component.VC.Tools.x86.x64`, which the CLI asks
  for), with `cl`, `link`, `dumpbin` and `editbin`;
- a Windows 10 or 11 SDK (the host links `dxgi`, `iphlpapi`, `pdh`, `cfgmgr32`, `hid`);
- C++ CMake tools for Windows, which gives CMake and Ninja. The CLI gets them from the environment `vcvars64.bat` makes, so
  they need not be on `PATH`.

**3. Qt 6.8.3 from conda-forge**, with [micromamba](https://github.com/mamba-org/micromamba-releases/releases) (one
`micromamba.exe`; no conda is needed). From the `qt` folder, the parent of the clone:

```
mkdir tools\micromamba
# put micromamba.exe from the release page in tools\micromamba
tools\micromamba\micromamba.exe create -y --no-rc --override-channels -c conda-forge --platform win-64 -r tools\mamba-root -p tools\qtenv qt6-main=6.8.3 qt6-graphs=6.8.3 qt6-multimedia=6.8.3
```

That is how `tools\qtenv` of this repository's author was made (in three steps: `qt6-main`, then `qt6-graphs`, then
`qt6-multimedia`, each with `=6.8.3`; the Linux dev container takes the same packages, see `.devcontainer/qt.lock`). The CLI
needs `tools\qtenv\Library\lib\cmake\Qt6` to exist, and expects conda-forge's layout (`Library\lib\qt6\plugins`, `...\qml`,
`...\bin`). What each package gives, and who needs it:

| Package | Qt modules | Needed for |
| --- | --- | --- |
| `qt6-main` | Core, Gui, Network, Qml, Quick, Quick Controls 2 (with the Fluent style `QtQuick.Controls.FluentWinUI3`), Quick Layouts, Dialogs, Shapes, Effects, Sql with its SQLite driver, Svg, Shader Tools (`qsb.exe`), the TLS plugins, `qmllint` | The host (`host/CMakeLists.txt` links Core, Gui, Network, Qml, Quick, Sql) and every app. `qsb` is only used to rebuild the shaders of `shaders` and `media-player` (the `.qsb` files are committed) |
| `qt6-graphs` (brings Quick 3D, which Qt Graphs loads) | Graphs | `business-dashboard`, `system-monitor`, `roc-and-cpp` (`import QtGraphs`). Without it their QML does not load; the other apps do not mind |
| `qt6-multimedia` (brings ffmpeg, a GPL build) | Multimedia | `media-player`, and the QML module `RocQt.Audio`. `roc-qt host` builds that module only if Multimedia is installed (CMake says `Qt Multimedia isn't installed: no RocQt.Audio` otherwise); install the package first, or run `roc-qt host` again afterwards |

Qt Serial Port is not needed: `device-configurator` and `Devices` use the Windows API directly.

**4. The Roc source, for `roc glue` only.** The host's view of the platform's types, `host/src/generated/roc_platform_abi.h`,
is committed. You only need `roc-qt glue` (and so the source) after changing a type that crosses the boundary (see
[architecture](docs/architecture.md#regenerating-the-abi)). Then clone `roc-lang/roc` at tag `0.1.0`, the same as your `roc`,
into `...\roc` (so that `...\roc\src\glue\src\CGlue.roc` exists), or point `ROC_QT_GLUE_SPEC` at another `CGlue.roc`.

```
git clone --branch 0.1.0 https://github.com/roc-lang/roc ..\..\roc
```

**5. The first commands**, in the clone (`roc-qt-bridge`), in a normal PowerShell or `cmd`; they find Visual Studio
themselves:

```
roc cli/roc-qt.roc -- host                      build host.lib, the dev host roc_qt_dev.exe and RocQt.Audio with CMake and Ninja
roc cli/roc-qt.roc -- ui-test examples/todos    check that it works: runs the app's UI tests, with no window
roc cli/roc-qt.roc -- dev examples/todos        the app with hot reload (opens a window)
roc cli/roc-qt.roc -- build examples/todos      build examples/todos/build/todos.exe
roc cli/roc-qt.roc -- package examples/todos    make a folder that runs without Qt
```

The first run of `cli/roc-qt.roc` downloads basic-cli 0.28.1 from GitHub, so it needs a network connection. `host` is also
done by the first `build`, `run` or `dev` if `host.lib` is missing; run it yourself after changes to `host/` (C++) or
to install Qt Multimedia. Run `roc cli/roc-qt.roc -- types examples/todos` once after a clone for editors (see
[Editor support](#editor-support)). `roc cli/roc-qt.roc -- help` lists the commands.

Each example's README has a "Building from scratch" section for what that example needs beyond this.

## Settings

- `ROC_QT_HOME`: the `roc-qt-bridge` folder, when the CLI is not run from inside it.
- `ROC_QT_PREFIX`: the Qt prefix (the folder with `lib\cmake\Qt6`). Default: `..\tools\qtenv\Library`.
- `ROC_QT_GLUE_SPEC`: `CGlue.roc` for `glue`. Default: `..\..\roc\src\glue\src\CGlue.roc`.

## Usage

Run the CLI from anywhere inside this folder (or set `ROC_QT_HOME`):

```
roc cli/roc-qt.roc -- run examples/todos       build host.lib if missing, build, run
roc cli/roc-qt.roc -- dev examples/todos       run with hot reload
roc cli/roc-qt.roc -- build examples/todos     check the QML, build examples/todos/build/todos.exe
roc cli/roc-qt.roc -- package examples/todos   a folder that runs on a computer without Qt (see below)
roc cli/roc-qt.roc -- new examples/mine        scaffold an app
roc cli/roc-qt.roc -- types examples/todos     describe the Roc objects to QML editors
roc cli/roc-qt.roc -- translations examples/translations   make Tr.roc, Tr.qml and the .qm files from i18n/
roc cli/roc-qt.roc -- test examples/todos      roc test
roc cli/roc-qt.roc -- ui-test examples/todos   run the app's UI tests without a window (see below)
roc cli/roc-qt.roc -- host [--clean]           rebuild host.lib after C++ changes
roc cli/roc-qt.roc -- glue                     regenerate the host's ABI header after platform type changes
```

`roc build cli/roc-qt.roc --output=roc-qt.exe` gives a standalone `roc-qt`.

The examples each give their own `dev` and `package` command in their README.

### The exe that `build` and `run` leave

`<app>\build\<name>.exe` starts by itself on this computer: from Explorer, a
debugger or a terminal, whatever the working directory. `build` puts the DLLs it
needs next to it, as hard links to Qt's files, so they take no space (copies if
Qt is on another drive). A build with nothing new to link skips this step;
`build\qt-dlls.txt` is the list. Plugins and QML modules stay in the Qt install:
`build\qt.conf` names it with absolute paths, so this exe is for this computer
only. It finds the app's QML, `assets\` and database one folder up, as `run`
does. It is a console program, so a double click also opens a console with its
log.

`dev` has no exe to start: the hot-reload build is `build\dev\app.dll`, which
`roc_qt_dev.exe` loads. Use `dev` to run it.

## Giving an app to someone: `package`

    roc cli/roc-qt.roc -- package examples/todos

makes `examples\todos\build\package\todos\`, replacing the one from last time.
Zip that folder, unzip it on another Windows 10 or 11 x64 computer, and start
`todos.exe` there. Nothing has to be installed: not Qt, Roc or Visual Studio.

The exe is named after the app: its folder (`todos.exe`), or its file for
`<file>.roc`. `--name=<name>` names it `<name>.exe` instead, and the folder
`build\package\<name>\`. The name is also the folder of the app's database (see
below), so keep it once the app is in use.

The command checks the QML like `build` (problems fail it), builds the Roc code
with `--opt=speed`, and then finds what the app needs from Qt:

- **QML modules** with `qmlimportscanner`, from the app's QML files and what
  the modules import in turn (dialogs, effects, Qt Graphs, Qt Multimedia), in Qt's
  folder and in `platform/targets/qml`, where `roc-qt host` puts its own.
  Of the control styles it keeps the ones the app names, the two Qt picks on
  Windows when the app names none (FluentWinUI3 on Windows 11, Windows on 10),
  and the styles those fall back on. An app that picks another style at run
  time (`QT_QUICK_CONTROLS_STYLE`) has to import it somewhere.
  Of a module that loads its QML from its DLL (its `qmldir` says `prefer :/`,
  as in all of Qt's and roc-qt's) only the `qmldir` and the DLLs are taken:
  the `.qml` files and images next to them are for tools. The qmldirs go into
  `qml.rcc` (see below), the DLLs into `qt\qml-plugins\`. A module without
  `prefer :/` would be copied whole to `qt\qml\<module>\`; none of Qt 6.8.3's is
  like that.
- **Plugins** by the Qt libraries in use, because Qt loads them by name:
  `qwindows` (and `qoffscreen`, for the check below), all image formats, the
  SQLite driver, Windows' own TLS (schannel; not OpenSSL), and for Qt Multimedia
  both backends. The table is `plugins_for!` in `cli/roc-qt.roc`.
- **DLLs** from the import tables (`dumpbin`) of the exe, the QML modules and
  the plugins, and of every DLL found that way. A DLL that is in neither Qt's
  folder nor Windows stops the command, with its name and who needs it. The
  MSVC runtime comes from Qt's folder or from Visual Studio, whichever is newer.

What is in the folder:

| | |
| --- | --- |
| `todos.exe` | the app; no console window opens behind it |
| `qml.rcc` | one resource file: the app's QML folder (with its images) and the `qmldir` of every QML module |
| `assets\`, `schema.sql` | the app's own files, if it has them |
| `roc.types.json` | the app's Roc types: slot methods and typed rows in QML |
| `*.dll` | Qt, what Qt needs, and the MSVC runtime |
| `qt\plugins\` | Qt's plugins |
| `qt\qml-plugins\` | the DLLs of the QML modules, all in one folder |
| `qt.conf` | where the plugins are, relative to the exe |
| `translations\` | Qt's own texts (`qtbase_pl.qm`, `qtdeclarative_pl.qm`) in each language of an app with [translations](#translations); the app's own are in `qml.rcc` |
| `THIRD-PARTY-LICENSES.txt` | the licence of every DLL, see below |

Not in it: the source, tests, `roc.qmltypes`, the hot-reload build, and the
`roc_qt.sqlite` of your own runs.

**Size.** `examples/todos` is 59 MB in 86 files, of which the app is 2 MB:
45 DLLs next to the exe (52 MB), 16 plugins, the DLLs of 20 QML modules, and
`qml.rcc` (14 KB: 21 qmldirs and the app's 3 QML files). Qt Graphs adds 11 MB
and about 7 files, Qt Multimedia with ffmpeg about 120 MB.

**`qml.rcc`.** `rcc` (from Qt's folder, `lib\qt6\rcc.exe`) packs the app's QML
folder under its own name (`qrc:/qml/Main.qml`) and each `qmldir` under
`qrc:/qt/qml/<module>/`, where Qt looks for QML modules by itself. The host
registers the file when the app starts, loads the QML from it, and tells Qt to
find the modules' DLLs in `qt\qml-plugins\`. A URL the QML makes from its own
that leads out of the QML folder, such as `Qt.resolvedUrl("../assets/a.qsb")`,
is the file of that path in the exe's folder (`assets\a.qsb`). `assets\` stays
a folder so that SQLite and the media players get real files.

**The app's database.** A packaged app may be in a folder it can't write to
(Program Files), so `roc_qt.sqlite` is in the user's local app data:
`%LOCALAPPDATA%\<exe name>\roc_qt.sqlite`. Two apps with the same exe name share
it. In development it stays next to `main.roc`. `ROC_QT_SQLITE` overrides both.
An app counts as packaged when `qml.rcc` is next to the exe and `main.roc`
isn't; then it takes its QML from `qml.rcc`, and `assets\` and `schema.sql` from the exe's folder,
whatever the working directory and whatever `ROC_QT_PROJECT` says. Paths in Roc
that aren't absolute are relative to that folder, so use them for reading.

**The check.** The command ends by starting the packaged exe with
`--roc-qt-check`, with only Windows on `PATH`, no Qt or roc-qt variables, and
another working directory. That runs the app for half a second without a window
and with a temporary database, and reports whether the QML loaded without
warnings, what the Roc objects answered, and whether every DLL in the folder
loads, `qwindows.dll` included. It fails the command if not. On the other
computer the same check is:

    todos.exe --roc-qt-check | more

The check can't see what the app only uses later (a file it opens on a click),
and "only Windows on `PATH`" still means this computer's Windows.

**Options.** `--console` keeps the console window, to read the app's log.
`--name=<name>` names the exe, see above.
`--no-ffmpeg` leaves out Qt Multimedia's ffmpeg backend, so that Qt uses
Windows Media Foundation: smaller and without the GPL, but with other formats, and
without the samples of `RocQt.Audio`. Not listened to yet.

**Not solved.**

- One exe with everything in it would need Qt built as static libraries, which
  conda-forge doesn't offer, and under the LGPL the app's object files would
  have to be given out too, so that people can link it with another Qt. So
  Qt's DLLs, plugins and QML module DLLs stay separate files.
- Hot reload doesn't work on a package: its QML is in `qml.rcc`. Edit the app
  and package it again.
- No installer, no Start menu entry, no uninstaller, no updates: it is a folder.
- No signature. Windows SmartScreen may warn about an unknown publisher, and a
  zip from the internet is marked as such. A code-signing certificate fixes the
  first.
- No icon in the exe, and no version information.
- A packaged app that can't start (a missing QML file) shows nothing. Run the
  check above, or package with `--console`.
- `windeployqt` isn't used: with this Qt it leaves out every DLL that isn't
  Qt's own (zlib, pcre2, sqlite3, ffmpeg) and takes all styles and SQL drivers.
- Only the conda-forge layout of Qt (`lib\qt6\plugins`), like the rest of the CLI.

### Licences, before you give a package to anyone

The package contains other people's software. `THIRD-PARTY-LICENSES.txt` in it
lists every DLL with its licence, as the Qt install records it (Qt's SBOM files
and conda's package records), and the command prints the summary. These are
facts to check, not legal advice.

- **Qt is LGPL-3.0** for most modules (or GPL, or commercial): Core, Gui, Qml,
  Quick, Quick Controls, Network, Sql, Svg, Multimedia, and by this build's SBOM
  also ShaderTools (check that one against Qt's licensing page). The LGPL
  lets you keep your app's licence if you say that the app uses Qt under the
  LGPL, include the licence text, say where Qt's source is, and let people
  replace the Qt DLLs with their own build. A package has Qt as separate DLLs,
  so that last point holds.
- **Some Qt modules have no LGPL option:** Qt Graphs and Qt Quick 3D (which
  Qt Graphs loads) are GPL-3.0 or commercial. A package with them, such as
  `examples/roc-and-cpp`, can only be given away under the GPL, source of the
  app included, or with a commercial Qt licence. Qt Charts, Data Visualization,
  Virtual Keyboard and a few more are the same; they aren't installed here.
- **conda-forge's ffmpeg is a GPL build** (GPL-2.0-or-later, with x264 and
  x265). Qt Multimedia uses it, so a package of an app that imports
  `QtMultimedia` is under the GPL too, unless it is made with `--no-ffmpeg`.
- **The rest** (zlib, libpng, freetype, pcre2, sqlite, OpenSSL's libcrypto,
  libjpeg, libtiff, libwebp, zstd and others) have permissive licences that
  ask for their text and copyright notice to come along. The MSVC runtime may
  be redistributed under Microsoft's terms for it.
- **The licence texts are not in the package.** The conda environment doesn't
  have most of them, so add them yourself.
- The app's own Roc code and the roc-qt host are compiled into the exe.

## Linux

Works on Linux x64 with glibc, in the dev container (Debian 13, GCC 14, and the
same Qt 6.8.3 from conda-forge as on Windows): building an app, `roc test`, and UI tests
including hot reload. The examples pass their UI tests there, except where the next list
says otherwise. No app has been shown in a real window on Linux yet.

In VS Code, with the Dev Containers extension: "Reopen in Container". With Docker
alone, in PowerShell in this folder:

```
docker build -t roc-qt-dev .devcontainer
docker run -it --name roc-qt-linux -v "${PWD}:/source:ro" -v roc-qt-workspace:/workspaces/roc-qt roc-qt-dev

bash /source/.devcontainer/get-source.sh
roc-qt host
roc-qt ui-test examples/qt-comparison/calculator
```

`get-source.sh` copies this folder into a volume, where everything is built;
this folder is only read. VS Code does that once, when it makes the container. Run the
script again to get later changes. What you change in the container stays in the
volume until you push it with git or copy it out.

`roc-qt` is a shell script there (`.devcontainer/roc-qt`) with `host`, `build`, `run`,
`test` and `ui-test`.

Missing:

- The other commands: `cli/roc-qt.roc` only knows Windows paths and MSVC.
- `Pty` and `Devices` are only written for Windows. On Linux `Pty.start!` and
  `Devices.open!` answer `Failed` with "not available on Linux yet", so `terminal-workspace`
  starts, but can't run a shell. `Devices.watch!` finds nothing, and `Telemetry.watch!`
  sends nothing; both log a warning. `WindowFrame` and `Taskbar` do nothing.
  `Motion.watch!` always says that animations are on.
- The clipboard doesn't say which app something was copied from.
- Seeing the app. Not tried, but with Docker Desktop on WSL 2 this should
  show it on the Windows desktop through WSLg: add
  `-v /run/desktop/mnt/host/wslg/.X11-unix:/tmp/.X11-unix -e DISPLAY=:0 -e QT_QUICK_BACKEND=software`
  to `docker run`, then `roc-qt run <app>`.

How it links: Roc's linker (lld) adds nothing by itself, so `x64glibc` in
`platform/main.roc` lists the C startup files, `libhost.a`, the app and each shared
library. The host's CMake build copies them into `platform/targets/x64glibc`. The app then
needs the same Qt 6 and a glibc at least as new on the computer it runs on. Qt isn't in a
system folder here, so `roc-qt run` sets `LD_LIBRARY_PATH`. The exact Qt packages are in
`.devcontainer/qt.lock`.

## Editor support

`run`, `dev` and `types` write `<app>/build/roc.qmltypes`, which describes the
app's Roc objects to the QML tools (`qmlls`, `qmllint`): props with their
types, signals and `send`. Editors then complete `Todos.` and report
`Todos.drafft`. `dev` updates the file when an object changes shape. After a
fresh clone, run `types` once.

`build`, `run` and `dev` also check the QML with `qmllint` against the current
Roc types. Problems fail `build`; `run` and `dev` only print them (`dev` after
every reload). Plain `roc build` compiles the Roc code only.

The `qmldir` next to the app's main QML file points the tools at that file, and
its `import Roc` line gives the QML the row types, also at runtime. The host
creates it if it's missing; commit it. Only QML files in that folder see the
types.

The tools can't check slot names in `send("...")` (use the slot methods), the
arguments of slot methods, signal payloads, or the row fields behind `model.` in
a delegate (use `modelData`, see below).

The slot methods and row types come from the app's Roc types, which roc-qt reads
with `roc docs` on every build and saves in `build/roc.types.json`. It has to be
next to the exe; `package` puts it there. Objects have to be written as `qt_todos = QtObject.create(todos, ...)`,
with `todos = QtObject.address(Todos)`, at the top level of `main.roc` for this; others only have `send`. Plain
`roc build` doesn't update the file.

## UI tests

`roc-qt ui-test <app>` runs the tests in `<app>/tests/*.scm`. The app really runs, but
without a window, and without using the mouse or keyboard. `host/src/UiScript.h`
lists the steps; the format is that of roc-native-windows.

Tests have no internet. A server on this computer stands in for every host, and the app's real
network code talks to it, TLS included. The test says what it answers (`host/src/TestServer.h`).
The server needs Qt's OpenSSL plugin, which the Qt of `ROC_QT_PREFIX` usually has. Time limits and
durations don't pass by themselves; `(advance-time 15000)` moves them.

```scheme
(test "adding a todo"
  (steps
    (fill (text-field "new todo") "Docs")
    (click (button "Add"))
    (expect-visible (checkbox "Docs"))))
```

`roc-qt ui-test <app> <folder of tests> --opt=speed` runs them with an optimised build of the app,
for tests of what only such a build does: see [Long lists: `QtList`](#long-lists-qtlist).

## Writing an app

An object is a `QtObject(state, props, slots, signals, errors, left)`, `left` being the
errors its `handle_errors` or `recover` leaves for the app's. They are inferred, so the object
needs no annotation: the slots are the tags `with_update` or `with_slots` matches
on, and QML that uses a slot or prop the Roc code doesn't have fails
`roc-qt build`. Roc makes a bare `0` a `Dec`, which is a `double` in QML; for an
integer write `0.I64`, or annotate the state (`initial : Model`).

A `Dec` stays exact in Roc, also across a hot reload and in messages between
objects. QML only gets a `double`, so do the arithmetic in Roc, and for long
results give QML a text prop: `display: state.value.to_str()`.

To lock the types in, annotate them. The signals then include `NoSignals`, and
`Changed` with the props, which the platform sends to subscribers (see "Objects
talking to each other"): `QtObject(Model, Props, Slots, [Changed(Props), NoSignals, Saved(U64)], _, _)`.

- **state**: any record (or nominal type) the object keeps. It must be
  encodable and parseable. Nominal types opt in with `encoder_for : _`,
  `parser_for : _` and `is_eq : _`. Use `::` (opaque) to hide the fields from
  other modules; `:=` leaves them open. See `examples/pin-lock`.
- **props** (`with_public_props`): what QML sees. Without it, and without anything
  below that adds props, this is the state itself. Fields become properties,
  typed by their first value:

  | Roc | Qt property |
  | --- | --- |
  | `Bool` | `bool` |
  | integers | `qlonglong` |
  | `F32`/`F64`/`Dec` | `double` |
  | `Str` | `QString` |
  | `List(_)` | a list model: `count`, `get(i)`, `values` (a JS array that stays up to date), and a `ListView` model whose roles are the record fields, plus `modelData` (the whole row) |
  | `QtBytes` | `QVariant` with a `QByteArray`: an `ArrayBuffer` in JS. An `ArrayBuffer` from QML parses as one |
  | `QtWords` (`List(U32)`, e.g. ARGB32 pixels) | the same, with the words' bytes (little-endian, 4 a word). Only Roc makes them |
  | `QtDateTime` (ms since 1970 UTC) | `QVariant` with a `QDateTime`: a `Date` in JS. A `Date` from QML parses as one |
  | records, tags | `QVariant`: a JS object, or a tag (`"Name"` / `{ Name: payload }`) |

  `QtBytes`, `QtWords` and `QtDateTime` cross as one node each, however long they are.
  A `List(U8)` is a list of numbers, a node for each. The props are compared with
  `==` to find what changed, so a large `QtBytes` or `QtWords` is compared byte by
  byte at every call. For large ones that change often, a type that is compared by a
  version number, as a `QtList` is (`Format.Brief`), is still to come. See
  `examples/raw-values`.

- **computed props** (`with_computed`): props that are slow to work out, or long
  lists. The first function picks a key from the state; only when that changes is
  the second one called, and are its props compared and sent again:

  ```roc
  .with_computed(
  	|model| model.items,
  	|items| { items, remaining: items.count_if(|item| !item.done) },
  )
  ```

  The second function gets only the key, so it can't read a field the key leaves
  out: that is a compile error, not a prop that goes stale.

  Every field of the state plus a few computed props: the state itself as the
  public props, then `with_computed`:

  ```roc
  .with_public_props(|model| model)
  .with_computed(|model| model, |model| { price_per_month: price_per_month(model), valid: is_valid(model) })
  ```

  With the whole state as the key, the extras are worked out after every change;
  a narrower key (`|model| (model.country, model.interval)`) works them out less often.
- **the order of the builders**: `with_public_props` comes first,
  once. `with_computed`, `with_rows`, `with_view` and `with_setters_for` add props after it, as
  many times as needed; without `with_public_props` they add to nothing (the whole state is
  the props only while nothing names them). Props are added as tuples, so the compiler can't
  see two mistakes; they stop the app at start, and are logged after a hot reload:

  ```
  roc-qt: Contacts: prop "items" is defined twice (with_public_props, with_computed)
  roc-qt: Form: with_computed comes before with_public_props, which drops its props: use with_public_props first, once
  ```

  See `examples/prop-mistakes`.
- **long lists** (`with_rows`): any list prop sends only the rows that changed,
  but Roc finds them by encoding all rows first. `with_rows` compares the rows
  as they are in the state and encodes only those that changed, which is several
  times faster for a list of a thousand rows:

  ```roc
  .with_rows(|model| model.contacts, |contacts| { items: contacts })
  ```

  The first function picks the list from the state, the second names the prop.
  It may also make each row what QML sees (`contacts.map(...)`), but only row
  by row: it gets just the rows that changed, so it can't sort, filter or count.
- **very long lists** (`QtList`): a list type that writes down its own changes,
  so nothing is compared and a call costs the same however long the list is.
  See [Long lists: `QtList`](#long-lists-qtlist).
- **tables** (`QtCache` and `QtView`): rows by key, shown filtered, sorted, and one page at
  a time, where a change moves just the rows it is about.
  See [Tables: `QtCache` and views](#tables-qtcache-and-views).
- **list rows**: the records of a list prop get a QML type named after the Roc
  type, so rows of `Todo` have the type `todo`. (Records without a name, and
  names QML already uses, are named after the object and the prop:
  `todosItemsRow`.) A delegate declares one property and has every Roc field,
  typed:

  ```qml
  required property todo modelData   // modelData.title, modelData.done
  ```

  The row types come from the app's types (`build/roc.types.json`), so a list that
  starts empty is typed too, and so is a group that starts without objects.
- **slots** (`with_update`, `with_effects`, `with_slots`): a tag union of messages. Each is a
  method in QML: `Toggle(U64)` is `Todos.toggle(id)`. Roc checks the arguments. QML can also call
  `Obj.send("Tag")`, `Obj.send("Tag", payload)` or
  `Obj.send("Tag", payload1, payload2)`. Roc parses the message into the
  union. Anything else never reaches the handler: the platform logs
  `[Counter] bad message <the message>` and the state stays (see errors below).

  When the slots only change the state, give a pure `update`; it is easy to test
  with `expect`:

  ```roc
  update = |model, slot|
  	match slot {
  		Increase => { ..model, count: model.count + 1 }
  		SetName(name) => { ..model, name }
  	}

  qt_counter = QtObject.create(counter, "/counter").with_update(update)

  expect update({ count: 1, name: "" }, Increase).count == 2
  ```

  Effects go next to it in `with_effects`, which runs after the slot changed the
  state and gets `{ before, after, me, objects, outbox, logger, id, key }` and the slot. It can't
  change the state or fail: what should change the state goes to a slot
  (`outbox.send!(me, msg)`). It also covers "only when it changed":

  ```roc
  .with_update(change_look)
  .with_effects(
  	|{ before, after, .. }, slot| {
  		match slot {
  			Copy(text) => Clipboard.write!(text)
  			_ => {}
  		}
  		if frame_of(after) != frame_of(before) {
  			WindowFrame.set!(frame_of(after))
  		}
  	},
  )
  ```

  The state from before is kept until the effects ran, so a slot that changes a
  long list in the state changes a copy of it there: keep those on `with_slots`.

  `with_slots` is the general form, for slots that emit signals, fail, or run
  effects that decide the next state. Its handler gets `{ state, me, objects, outbox, logger, id, key }`
  and the slot, and returns `Ok((state, signals))` or `Err(e)`:
  `.with_slots(|{ state, .. }, slot| match slot { Save => Ok((state, [Saved(state.count)])) })`.
  `with_effects` works after it too.
- **signals**: each tag of the object's signal type is a QML signal with a
  lower-camel name and one `payload` parameter (or `payload0`, `payload1`, ...).
  A slot returns the signals to emit. `roc-qt` finds them in the Roc types.
- **writable props**: for fields that are only stored, `with_setters_for` makes
  each top-level field of a record in the state a prop that QML may assign:

  ```roc
  Model : { settings : { baud : Str, dtr : Bool }, status : Str }

  qt_device = QtObject.create(device, "/device")
  	.with_public_props(|model| { status: model.status })
  	.with_setters_for(|model| model.settings, |model, settings| { ..model, settings })
  ```

  `Device.baud = "9600"` in QML puts the value into the field, and the second
  function puts the record back into the state, synchronously, with no slot.
  A value of the wrong type changes nothing, is logged as a bad message
  (`[Device] bad message {"=baud":5}`), and QML's bindings read the prop again. A
  field that is a record is written as a whole (for its own fields, call
  `with_setters_for` on it too), and a list field is a list model QML can only
  read. It can be used more than once; for an object whose whole state is stored,
  `.with_setters_for(|todo| todo, |_, todo| todo)`. See
  `examples/native-windows-apps-comparison/device-configurator`.

  A slot `SetDraft(Str)` makes the prop `draft : Str` writable too
  (`max_count` goes with `SetMaxCount`), for a write that Roc checks:
  `Todos.draft = text` runs the slot
  with the value, synchronously, so validation on every
  keystroke works: Roc can keep, change or reject the value. If the prop then
  differs from what QML wrote, the host emits `<prop>Changed()` anyway, and a
  binding such as `text: Todos.draft` shows Roc's value. List props can't be
  writable. A field that is only stored needs no slot: see `with_setters_for`.
  See `examples/todos`.
- **effects**: slots run effects directly. `SQLite.query!` runs a query with typed values
  and parameters, on the app's own database (`roc_qt.sqlite` next to the app, or in `%LOCALAPPDATA%` for a packaged app; made when it is first
  used, after running `schema.sql` if present) or read-only on any other file. `SQLite.start!` does
  it in the background: the answer is a message `QueryDone`, and `SQLite.cancel!` stops it.
  `Files.write!` writes a text file. See `examples/native-windows-apps-comparison/database-browser`.
  The rest of `Files` works in the background and answers with messages: look files up, list a
  folder, read text or bytes, SHA-256, and watch for changes (`.../files`). `Clipboard` reads, writes
  and watches text; `Clipboard.watch_all!` also gives images and the app they come from
  (`.../clipboard-history`). Files are picked with QML's `FileDialog` and dropped on a `DropArea`.
  `Telemetry.watch!` measures the computer (processor, memory, disks, network, graphics cards,
  processes) in another thread and sends a message `Measured` at an interval, until `Telemetry.stop!`.
  See `examples/native-windows-apps-comparison/system-monitor`.
  `Motion.watch!` says whether Windows' animations are off, now and when that changes, and
  `Taskbar.show!` puts progress on the app's taskbar button (`.../media-player` uses both).
  `Pty.start!` runs a program, such as a shell, in a Windows pseudoconsole: its output comes as messages `PtyEvent`,
  and it ends with the app at the latest. See `examples/native-windows-apps-comparison/terminal-workspace`.
  `Devices.watch!` lists serial ports and HID devices, and `Devices.open!` and `Devices.run!` use one. That part has
  never been tried with hardware. See `examples/native-windows-apps-comparison/device-configurator`.
  `Host.wait!` and `logger.log_error!` are also available.
- **HTTP**: `Http.start!(client, 1, Http.get(url))` sends a request in the background. The answer is
  a message `HttpDone`, with the status, headers and body, or what went wrong. `Http.cancel!(1)`
  stops it. Method, headers, body and a time limit are in the request. See
  `examples/native-windows-apps-comparison/http`.
- **TCP**: `Tcp.connect!` opens a connection, with TLS or without; what happens on it comes as
  messages `TcpEvent`. `Tcp.send!` and `Tcp.close!` do the rest. See
  `examples/native-windows-apps-comparison/tcp`.
- **https and TLS** use Windows' own (Schannel), and trust what Windows trusts. An app that runs
  without Qt installed needs `Qt6Network.dll` and Qt's plugin `tls/qschannelbackend.dll`; OpenSSL
  and its plugin aren't needed.
- **drawing**: a prop of type `List(Drawing.Shape)` is a picture, which QML shows with the
  type `Drawing`:

  ```roc
  shapes: [
  	Polyline({ xs: [0, 100], ys: [0, 50] }, [Stroke("axis", 2)]),
  	Circle({ x: 100, y: 50, r: 13 }, [Fill("#009a70"), Mark({ layer: "nodes", id: 1, label: "Parser" })]),
  ]
  ```

  ```qml
  Drawing {
      shapes: Graph.shapes
      colors: ({ axis: palette.mid })
      onInput: event => Graph.canvas(event)
  }
  ```

  Clicks, drags, the wheel and keys arrive in the slot `Canvas(Drawing.Event)`, with the mark they
  are on. `Drawing.navigate` turns them into panning and zooming (the `view` property), and
  `Drawing.to_svg` makes an SVG file of the same shapes. `platform/Drawing.roc` describes all shapes
  and events; `examples/native-windows-apps-comparison/graphics` uses them and has measurements. An
  app whose `qmldir` is older needs the line `depends QtQuick` in it for `roc-qt build` to know the type.
- **the window's frame**: `WindowFrame.set!` colors the title bar and the border and chooses the
  corners, on Windows 11. See `examples/native-windows-apps-comparison/fluent`.
- **sound**: Qt Multimedia plays, from QML. `import RocQt.Audio` adds what it has only for C++:
  `Listener`, the samples of what is playing, and `Synth`, a tone. It is a DLL of its own
  (`host/audio`), so only apps that import it need Qt Multimedia. See `.../media-player`.
- **text for people**: `Text.fixed(2.345, 1)` is `"2.3"`, `Text.rounded(2.50, 2)` is `"2.5"`,
  `Text.padded(7, 2)` is `"07"`, `Text.grouped(12000)` is `"12,000"` and `Text.bytes(1536)` is
  `"1.5 KiB"`. `Text.compare(a, b)` orders two texts, capital or not (ASCII letters only; the rest by
  its bytes), and `Text.compare_exact` by their bytes; both give `[Before, Same, After]`, as
  `List.sort_with` takes it. Roc 0.1.0 has neither number formatting nor an order for `Str`.
- **what a handler gets**: `{ state, me, objects, outbox, logger, id, key }`. `me` is the object's own
  address. `id` and `key` are an object of a kind's: its id, and the key QML gave it if QML made
  it (see below); a single object has `0` and `""`, one Roc made `""`. `objects` makes and removes objects (`objects.create!`, `objects.remove!`). `outbox`
  sends messages. `with_effects`, `handle_errors`, `on_bad_message` and `init!`'s `start!` get
  `me`, `objects` and `outbox` too; `init_with!` gets only `me` and `objects`. Only the platform
  makes an `objects` or an `outbox` (`Slots.Objects`, `Slots.Outbox`).
- **messages between objects**: `outbox.send!(todos, Remove(3))` sends to the object at that
  address, and Roc checks that it has the slot. `outbox.send!(me, Save)` sends to the object
  itself. Messages are queued. To send to an object this one holds, use
  `outbox.send!(owned.address(), msg)`.
- **at the start**: a first state that is a value: `.register(qt_board.init(QtSingleton(initial)))`.
  One that holds objects is made by a function, which gets `me` and `objects`, as a handler
  does, but no `outbox` (so a helper like `add!` that makes objects works in both):

  ```roc
  .register(qt_todos.init_with!(|{ objects, .. }| {
  	details = objects.create!(qt_details.new({ todo: None }))
  	{ entries: QtList.from_list([]), draft: "", details }
  }))
  ```

  It runs when the app starts, before the QML loads, and not after a hot reload that keeps the
  state. When a hot reload adds a field to the state, it runs on the new build and the new field
  takes its value from what it returns; the objects it made into the other fields are dropped at
  once, and never made. So it may only make objects: no messages (there is no `outbox`, so a
  `send!` there doesn't compile), no services (not checked: start them in `init!`). Services start in
  `init!` (until they are subscriptions): `.register(qt_clips.init!(QtSingleton(initial), start!))` runs `start!` once when the app
  starts, with what a handler gets and `initial` as the state, and it returns the state to start
  with (`Clipboard.watch_all!`, `Motion.watch!`). Not after a hot reload: only when the state starts
  fresh does it run again, and a new field takes its value from `initial`. See `examples/todos` and
  `examples/native-windows-apps-comparison/clipboard-history`.
- **many objects of a kind**: `qt_todo_item = QtObject.create_many(TodoItem, ...)`, from the
  tag: a kind has no name to send to, only each object's own address. A handler makes one with
  `objects.create!(qt_todo_item.new(state))`. The platform picks the object's id. The
  object whose handler makes them says so on its builder, `.creates(qt_todo_item)`:
  that is how the platform knows the kind before any of its objects exist and after a
  hot reload. `objects.remove!(address)` removes one at once. Each is a QObject:
  in QML, `TodoItem` is their type and `TodoItemModel` a list model of all. See
  `examples/todos`, `examples/owner-test` and `examples/owning-test`.
  A kind's builder takes what any object's does: `with_update`, `with_effects`,
  `with_setters_for` (QML then assigns an object's prop, `book.read = true`), `recover`. See
  `examples/object-props`.
- **objects QML makes itself**: a kind with `creatable_in_qml(first)` is a QML type QML may make
  objects of, each with its own state in Roc, made from `first`:

  ```roc
  qt_counter = QtObject.create_many(Counter, "/counter")
  	.creatable_in_qml({ count: 0.I64, step: 1.I64 })
  	.with_slots(|{ state, key, .. }, slot| ...)

  main = |{}| QApp.new({}).register(qt_counter.init_kind()).load_qml("qml/Main.qml").run()
  ```

  ```qml
  Counter { id: apples; key: "apples"; step: 2 }
  Repeater { model: 3; Row { required property int index; Counter { key: "row-" + index } } }
  ```

  - `key` is mandatory, and set once, in the declaration. `roc.qmltypes` marks it required, so
    qmllint (`roc-qt build`, and the check of `dev`) says where it is missing; at run time a missing key,
    or one another object of the same QML has, is a QML warning with the file and line, and that
    object is no Roc object. A later write to `key` is a warning too, and changes nothing.
  - The key is the platform's, not a field of the state: the state is any type, and the handlers
    get the key as `key` in their context.
  - The props it declares (`step: 2`) go through their setters (a slot `SetStep`, or
    `with_setters_for`) right after Roc has made the object, as later writes do. Until then QML
    reads what it wrote, and the first state for the rest.
  - `creatable_in_qml_with!(first, start!)` also runs `start!` when the object is made, with what
    a handler gets, and it returns the state to start with: there it can introduce itself,
    `outbox.send!(app, Joined(me))`. Roc reaches it by its address from then on.
  - `init_kind()` registers a kind that no object `.creates`; one that is also `.creates`d is
    there once.
  - The QML object owns it. When QML destroys it (a Loader switched off, a Repeater with fewer
    rows), the platform removes it in Roc, and a message to it after that is `Undelivered`. Roc
    holds no `Owned` of it.
  - A hot reload makes the QML again (a QML reload, or a Roc reload that changes the objects'
    shape): each new object takes the id and the state of the old one with its key, so an
    address kept of it still reaches it, and `start!` doesn't run again. What the new QML
    declares goes through the setters again.
  - It is in the kind's list model (`CounterModel`) with the objects Roc made.

  See `examples/qml-made`.
- **strong and weak handles**: `create!` returns a `Slots.Owned(msg, signal)`, the strong
  handle. The object lives as long as that value, or a copy of it, is kept in the
  state of the object that made it, in a `QtList` or `QtCache` row: those free a row
  they remove at once. Not in a plain `List` (nor a `Set`, a `Dict` value or a `Box`,
  at any depth): a row dropped from the start or the end of a `List` stays in its
  block of memory, and its object with it. `roc-qt build`, `run` and `dev` stop on
  that with `Todos.todos is a List(Owned(...)): keep handles in a QtList or QtCache`
  (from the types `roc docs` gives; `bash cli/checks/run.sh` checks the check; an app that
  shows the problem on purpose has the line `# roc-qt: handles in a List on purpose`). It can't go
  into a message, a signal or a prop: that does not compile (the type error names
  `StrongHandle`). So only the maker holds it, ownership is a tree, and two objects
  can't keep each other alive. Everything else uses a `Slots.Address(msg, signal)`, the weak
  handle: `owned.address()`, `QtObject.address(Todos)`, or
  `me` for the object's own. `address.only(...)` narrows one to some of its messages (see below). An address keeps nothing alive; put it in
  states, messages, props (see below), or use it as a `Dict` key or
  in a `Set` (equal by object and id). Give a child its owner's address, and children
  each other's addresses: when the owner drops the strong handles, they all go. A
  message to an object that is gone is dropped.
- **objects in props**: an address in a prop is the object in QML, like C++'s
  `Q_PROPERTY(Todo *selected ...)`. `selected : [None, Some(Slots.Address(...))]` (or a bare
  address, or any two tags with one empty, like `[None, Display(address)]`) is a prop of the
  object's QML type that is `null` for the empty tag, and becomes `null` when the object goes.
  Only `[None, Some(...)]` can be written from QML. A list of addresses is a list model of the objects: the
  delegate has `required property TodoItem modelData` and binds `modelData.title`, calls
  `modelData.toggle()`. As the strong handles are in a `QtList`'s rows, show their addresses
  with `QtObject.shown`: only the rows that changed are sent, and a move keeps its delegate.

  ```roc
  .with_public_props(|model| { todos: QtObject.shown(model.rows, |row| row.item.address()), selected: model.selected })
  ```

  An object QML passes to a slot (`Todos.select(modelData)`) arrives as its address. An
  object made in a call exists before that call's props reach QML, so a prop can name it
  at once. In a record row the object is that field's role. `roc.qmltypes` gives a prop its
  object's type when the address's slot union is that of one object. A field
  `[None, Some(address)]` of a `with_setters_for` record is an object prop QML may assign, like
  C++'s writable `Todo *selected`: `Shelf.chosen = book`, or `= null`. See
  `examples/object-props`.
- **talking to other objects**: send to an address (`outbox.send!(address, msg)`, a push), or listen to
  another object with `with_subscriptions` (a pull): see
  [Objects talking to each other](#objects-talking-to-each-other).
- **errors** (`recover`, `handle_errors`): per object, then app-wide. An
  object's `recover` gets the state from before the failed call and returns
  `Ok(new_state)` for what it handled, and `Err(e)` for what it leaves to the
  app's handler. `handle_errors` is the same with effects (log, send) instead of
  a new state: it returns `Ok({})`, and the state stays. `QApp.run` only compiles
  when no error is left over, so an error a slot can return is a compile error
  until a handler handles it. The app-wide handler's `match` without a wildcard
  keeps it so for every new error. An app whose slots return no errors, or whose
  objects handle all of theirs, needs no app-wide handler:

  ```roc
  qt_browser = QtObject.create(browser, "/database")
      .with_slots(...)
      .recover(
          |state, err|
              match err {
                  QueryFailed(message) | WriteFailed(message) => Ok({ ..state, problem: message })
              },
      )

  main = |{}| QApp.new({}).register(qt_browser.init(QtSingleton(initial))).load_qml("qml/Main.qml").run()
  ```

  What an object's handler returns as `Err` is the error type the app's
  handler sees, so it only has to match those: `WriteFailed(m) => Err(WriteFailed(m))`
  leaves just `WriteFailed`. `other => Err(other)` passes on the whole type.

  A message QML sends that isn't one of the slots is a bug in the QML, not an
  error of the app's: the platform logs `[Browser] bad message <the message>`
  through the object's logger, and the state stays as it is. To do more, give
  the object `.on_bad_message(|{ logger, me, outbox, .. }, text| ...)`.

  The objects of a kind (`.creates(qt_item)`) go the same way: what their own `recover` or
  `handle_errors` leaves goes to the app's handler, with the errors of the object that makes
  them. For that, `.creates` comes after the maker's own `recover` or
  `handle_errors`; before one, the app stops at start with
  `roc-qt: Todos: creates comes before recover, which drops the kinds: use creates after recover`.

The app's QML file comes from `.load_qml("qml/Main.qml")`, relative to the app
folder.

### Objects talking to each other

An object can't read another's state. There are two ways to hear from another object:

| | push: the sender sends | pull: the receiver listens |
| --- | --- | --- |
| Written as | `outbox.send!(parent, Changed({ id, done }))` in a slot or in `with_effects` | `.with_subscriptions(key_of, subscriptions_of)` on the receiver |
| Who knows whom | the sender holds the receiver's address | the receiver holds the sender's handle; the sender doesn't know who listens |
| Good for | many children and one parent: 10,000 todos each tell `Todos` | siblings, and many listeners of one object: each todo listens to the details |
| Costs | only the sender's own change | the receiver works out its list again when its key changes; the sender works out its `Changed` after each change, only while someone listens |

Push needs nothing new: give the child its parent's address (`me`) when you make it, or
use a top-level address. To let the child send only some of the parent's messages, narrow
the address with `only`:

```roc
owner = me.only(|msg| match msg { Changed(change) => Changed(change), Remove(id) => Remove(id) })
```

The function is never called. Its type turns each message of the narrow address into one of
the parent's, with the same payload, so Roc checks that the parent has those slots. At run
time it is the same address. It has no signals: nobody can listen through it. `examples/todos`
gives each todo such an `owner`; in `examples/todos-modules`, where each object is in a module
of its own, the todo's module then names only those two messages.

Pull is worked out from the state, like the props:

```roc
qt_todo_item = QtObject.create_many(TodoItem, "/todo-item")
    .with_subscriptions(
        |todo| todo.details,
        |details, me| [details.on(|shown| shown.state.todo, |todo| Send(Shown(todo == Display(me))), Skip)],
    )
```

- `with_subscriptions(key_of, subscriptions_of)`: the first function picks a key from the
  state; the second makes the list of subscriptions from the key and the object's own address
  (`me`). It runs again only when the key is another one (`==`), as for `with_computed`. A
  subscription lasts as long as the list has it.
- `address.on(key_of, messages_of, gone)` and `owned.on(key_of, messages_of)`: every object
  sends `Changed(props)` (its public props, what QML sees) to its subscribers after a call, or a
  write from QML, that changed its props. `key_of` picks a part of the props; only when that is
  another one than the last time does `messages_of` run, with `Send(msg)` or `Skip`. A new
  subscription gets the current `Changed` at once, so the receiver starts out right. An address
  keeps nothing alive, so its object can go: `gone` (`Send(msg)` or `Skip`) says what then. A
  strong handle (`Slots.Owned`) keeps its object, so `owned.on` has no `gone`.
- `address.on_signal(|signal| ...)`, `owned.on_signal(...)`: the object's own signals, the ones its
  handler returns, in order, after that call's `Changed`.
- `msg` is a slot of the receiver, so Roc checks that its handler has it, and the address's type
  has the sender's signals and props, so Roc checks the `match` and the fields too. The messages
  are queued like `outbox.send!`.
- `Changed`'s payload is the props' type: `Whole(state)` for an object that shows its whole state
  (`shown.state.todo`), the record for `with_public_props`, and a tuple of the parts after
  `with_computed` or `with_setters_for` (`|(shown, written)| ...`). QML doesn't see `Changed`: it
  has the NOTIFY signals.
- An object nobody listens to works out no `Changed`, and an object without `with_subscriptions`
  does nothing more per call.
- A hot reload keeps subscriptions: nothing about them is in a snapshot, the host works them out
  again from the restored states, and each gets the current `Changed` again (see
  [docs/hot-reload.md](docs/hot-reload.md)).
- One thing Roc can't do: if two objects' props (or one's props and the other's messages) hold
  each other's addresses, the type of an address would hold itself, and Roc refuses it
  ("anonymous recursion"). Leave the address out of one object's props (`with_public_props`):
  in `examples/todos` the todos don't show QML the details' address.

See `examples/signals-test` (all of it), `examples/todos` (a sibling, and a pane that closes when
its todo goes), `examples/object-props` (a maker listening to the objects it holds, QML's writes
included) and `examples/subscribe-test` (push).

### Long lists: `QtList`

A plain `List` in the props is fine for most apps. Roc finds the rows that changed by going
over the list, which takes about 0.1 ms for 1,000 rows with `with_rows` and more without. When
that is too much, make the list a `QtList`:

```roc
import pf.QtList

Model : { contacts : QtList(Contact), draft : Str }

initial = { contacts: QtList.from_list([]), draft: "" }

update = |model, slot|
	match slot {
		Rename(row, name) => Ok({ ..model, contacts: model.contacts.update(row, |c| { ..c, name })? })
		Add(contact) => Ok({ ..model, contacts: model.contacts.append(contact) })
		Remove(row) => Ok({ ..model, contacts: model.contacts.remove(row) })
		ToTop(row) => Ok({ ..model, contacts: model.contacts.move(row, 0)? })
	}

qt_contacts = QtObject.create(contacts, "/contacts")
	.with_public_props(|model| { items: model.contacts, draft: model.draft })
	.with_slots(|{ state, .. }, slot| Ok((update(state, slot)?, [])))
```

In QML `items` is a list model like any other list prop, with the same row type.

| | In QML |
| --- | --- |
| `set(row, value)`, `update(row, function)` | `dataChanged` for that row |
| `insert(row, value)`, `append`, `prepend` | `rowsInserted` |
| `remove(row)` | `rowsRemoved` |
| `move(from, to)` | `rowsMoved`: the row keeps its delegate, and a view can animate it |
| `replace(rows)`, `map(function)` | all rows are sent |
| `items`, `get`, `len`, `is_empty`, `find_first_index`, `fold` | reading |

As with `List`, a row that isn't there is `Err(OutOfBounds)` from `set`, `update`, `insert`
(the length itself appends) and `move`, so `?` works. `remove` changes nothing then, like
`List.drop_at`.

- **The functions are pure.** They work in any helper and in `roc test`, not only in a handler.
- **Nothing has to be cleared.** Each change gives the list a new version. The platform keeps the
  version it sent last, a number, and not the old list. The same version costs nothing; a newer
  one makes the list send its changes since then.
- **After more than 64 changes since the last time, all rows are sent** instead: a handler that
  changes a thousand rows one by one is better told as one new list. The number is yours to set:

  ```roc
  QtList.from_list(rows).change_threshold_for_full_reset(500)
  ```

  The list keeps that many changes, and up to twice as many before it drops the older half.
- **It must be a prop itself**: `{ items: model.contacts }` in `with_public_props`, or a field
  of the state when the state is the props. Inside another value (a record in a prop, a list of
  lists), and in `with_computed`, it still works, but as a plain list: all rows are encoded,
  at every change. Nothing in the window shows that, so the host says it once when the app
  starts: `roc-qt: Long.page: a QtList inside another value, or made in with_computed, sends
  all its rows on every change; make it a prop of its own in with_public_props`.
  The rows go to QML as they are in the state; there is no function for each row.
- **Change it only with its own functions.** To put other rows in its place use `replace`, not
  a new `QtList.from_list`: the platform tells two lists apart by their history, and two new
  lists of the same length have the same one.
- **Hot reload** keeps the rows and the threshold. A state can change from `List` to `QtList`
  across a reload.

**Changing the list where it is.** Roc changes a list in place when nothing else holds it, and
copies it otherwise. A `QtList` keeps its rows in blocks of at most 256, so when something does
hold it, a change copies one block and the list of blocks, not all rows:

- A `with_slots` handler that can return `Err` makes the platform keep the old state to go back
  to after an error. That costs one block per change: 9 µs instead of 112 at 10,000 rows, 20
  instead of 4,466 at 100,000. A handler that can't fail costs nothing extra.
- Read first, then change. `list.set(row, value).move(row, place(list.items()))` copies a
  block, because `list` is still needed after `set` began; `items` also makes a new list of all
  rows. Look the place up before, with `get`.
- `roc-qt dev` and `ui-test` build with `--opt=dev`, which copies at every change. `build`,
  `run` and `package` don't.
- A list that is a part of another (`rows.drop_first(1)`) is copied at the first row that comes or
  goes after `from_list` or `replace`. The list's own `remove` doesn't leave it that way, also
  for the first row.

A copy is slower but not wrong, so no test of what the app shows can find it.
[examples/long-list](examples/long-list) has a UI test that does, by the size of the blocks of
memory Roc asks for (`watch-allocations` and `expect-allocations-below`, with
`ui-test <app> <tests> --opt=speed`).

Numbers are in [docs/performance.md](docs/performance.md#lists). In short, for 10,000 rows a
change to one row is about as fast as for ten, and two to three times what C++ takes.

### Tables: `QtCache` and views

A `QtList` is for a list whose order the app decides. For a table that the user searches and
sorts, keep the rows in a `QtCache`, by key and in no order, and define once, with a `QtView`,
what QML sees:

```roc
import pf.QtCache
import pf.QtView

Model : { people : QtCache(U64, Person), search : Str, column : Str, descending : Bool }

initial = { people: QtCache.from_list(rows, |p| p.id), search: "", column: "name", descending: Bool.False }

update = |model, slot|
	match slot {
		Rename(id, name) => { ..model, people: model.people.update(id, |p| { ..p, name }) }
		Add(person) => { ..model, people: model.people.insert(person.id, person) }
		Remove(id) => { ..model, people: model.people.remove(id) }
		Loaded(rows) => { ..model, people: model.people.load(rows, |p| p.id) }
		SetSearch(text) => { ..model, search: text }
	}

people_view =
	QtView.of(|model| model.people)
		.filter(|model| model.search, |p, search| p.name.contains(search))
		.sort_by(|model| model.column, |p, column| if column == "age" { Nat(p.age) } else { Text(p.name) })
		.descending(|model| model.descending)
		.map(|p| { id: p.id, name: p.name, age: p.age })

qt_people = QtObject.create(people, "/people")
	.with_public_props(|model| { search: model.search, column: model.column })
	.with_view(people_view, |rows, info| { rows, total: info.total })
	.with_update(update)
```

In QML `People.rows` is a list model with all the rows that pass the filter, and `total` is a
prop like any other. A `ListView` makes delegates only for the rows on the screen, so it
scrolls through 100,000 rows without pages. For pages, add `.page(|model| { number: model.page,
size: 50 })`; `info` then also has `page` and `pages`.

**The cache.** All pure, like a `Dict` that remembers its changes:

| | |
| --- | --- |
| `empty()`, `from_list(rows, key_of)` | a new cache |
| `insert(key, row)` | a new row, or in the place of the one with that key |
| `update(key, function)`, `remove(key)` | a key that isn't there changes nothing |
| `insert_many(rows, key_of)`, `remove_many(keys)`, `clear()` | several at once |
| `load(rows, key_of)` | make it hold exactly these rows: compared by key, and only rows that came, went or differ are changes |
| `get`, `contains`, `len`, `is_empty`, `keys`, `rows`, `fold`, `version` | reading |
| `change_threshold_for_full_reset(n)` | after more than `n` changes since a view last looked, the view starts over; 64 unless set |

No function fails for a key that isn't there: a result that could be an error would not have
the cache in it, so the handler would have to hold on to its state for that case, and whether
the change is then still made in place is up to Roc's optimiser. Look with `get` or `contains`
first when it matters.

**The view** (`QtView`) is defined once, at the top level. Its steps work in this order,
however they are written:

| | |
| --- | --- |
| `QtView.of(\|model\| model.people)` | the cache it shows |
| `filter(key_of, keep)` | only the rows for which `keep(row, key)` is true |
| `sort_by(key_of, by)` | in the order of `by(row, key)`: `Text` (capital or not), `TextExact`, `Int`, `Nat`, `Dec` or `Float` |
| `descending(\|model\| ...)` | last to first |
| `page(\|model\| { number, size })` | only this page, counted from 0; one past the end shows the last |
| `map(function)` | what a row is for QML |

- **Each step that depends on the model says on what**, with a function from the model to a
  key: `.filter(|model| model.search, |p, search| ...)`, as `with_computed` does. The same key
  as at the last call: the step only follows the rows that changed. Another key: that step is
  done again for all rows, once. The functions get only the row and the key, so nothing from
  the model can be used without going through the key. A filter that depends on nothing:
  `.filter(|_| {}, |p, {}| p.active)`.
- **A call that changes rows moves just those rows.** The platform keeps the order of the rows
  between calls, as numbers, and QML hears of the rows it has: one that changed
  (`dataChanged`), came or went (`rowsInserted`, `rowsRemoved`), or moved (`rowsMoved`, and it
  keeps its delegate). A change to a row on another page, or one the filter leaves out, is
  nothing to tell.
- **With pages, QML gets its page anew** when the page, its size or the direction is another
  one. The model keeps the rows that are the same in front and at the end. Turning the order
  around sorts nothing.
- **`map` must depend on the row only.** It is asked when a row comes into the view or changes.
- **Selection belongs to a key**, not to a row number: keep the selected key in the state and
  let the delegate compare (`highlighted: id === People.selected`). It then stays with its row
  through sorting and filtering.
- **Hot reload** keeps the rows, their keys and the threshold. The view is worked out again.
- **In place**, as for a `QtList`: a handler that can't fail, and an
  optimised build. With a handler that can fail, the platform keeps the old state, and the
  cache's rows are in blocks of 256: changing a row copies one block. Adding or removing a key
  still copies the key index (160 to 320 KB at 10,000 rows), because Roc 0.1.0 has no hash
  that app or platform code can compute, so the index can't be split into blocks. Neither the cache nor the view's order is copied at a change;
  [examples/data-grid](examples/data-grid) has the test for it.

Not built: a step that fetches something for each row in the background. Numbers are in
[docs/performance.md](docs/performance.md#tables).

### Translations

An app's texts are in its folder `i18n`, one file per language: `en.txt`, `pl.txt`, `es.txt`.
English is the source: its keys and arguments are the ones the other files must have.

```
# i18n/en.txt                          # i18n/pl.txt
Add = Add one                          Add = Dodaj jeden
Greeting = Hello, %1! Clicks: %2.      Greeting = Cześć, %1! Kliknięcia: %2.
```

The format of a line:

- **The key** starts with a letter, then letters, digits and `_`.
- **The text** is UTF-8. Spaces around it go, `\n` is a new line and `\\` a backslash.
- **Arguments** are `%1` to `%9`, in any order in a translation.
- **Other lines** are empty, or comments starting with `#`.

`build`, `run`, `dev`, `test`, `ui-test` and `package` make three things from these files first (`translations` does
only that):

- **`Tr.roc`**, next to `main.roc`: a nominal tag union with one tag per text, `Greeting(Str, Str)` for the
  one above. It also has `Tr.languages` (`["en", "es", "pl"]`, English first) and `Tr.english(text)`, the
  English text with its arguments filled in, for `expect`s.
- **`qml/Tr.qml`**: a QML singleton with a property per text (`Tr.add`) and a function per text with
  arguments (`Tr.greeting(name, count)`), plus `Tr.of(value)` for a `Tr` that comes from Roc. The line
  `singleton Tr Tr.qml` is added to the qmldir.
- **`qml/i18n/app_<language>.qm`**: what Qt loads, through id-based `.ts` files in `build\i18n` and Qt's
  `lrelease`. These are build output; `.gitignore` has `*.qm`.

Each output is written only when it changes. Commit `Tr.roc` and `Tr.qml`, so editors and `roc check`
see them.

**Which side picks a text.** Roc picks the texts that depend on the state, and QML only shows them.
Texts that never change are written in QML directly.

```roc
status = |model| if model.name.is_empty() { Tr.NameMissing } else { Tr.Greeting(model.name, model.count.to_str()) }
.with_public_props(|model| { status: status(model) })
```

```qml
Label { text: Tr.of(Greeter.status) }   // a text Roc picked
Button { text: Tr.add }                 // a text QML shows
```

Roc never makes the final text. A prop holds which text it is and its arguments, and QML
translates it. So a language switch doesn't go through Roc at all, and no prop is sent again.

**What fails the build:**

- **A text missing from a language,** a key that isn't in `en.txt`, or arguments that differ from
  English. `roc-qt` lists each problem with its file and line, and stops.
- **A misspelled or wrong tag in Roc** (`Tr.NameMising`), or one with the wrong number of arguments:
  that is a type error.
- **A misspelled `Tr.` member in QML** (`Tr.addd`): `qmllint` reports it, with "Did you mean add?".

QML is not checked as strictly as Roc: a function in `Tr.qml` called with the wrong number of arguments
isn't reported.

**Choosing the language** is `Translations.set_language!(language)`, in a slot's effects or at the
start. It also translates Qt's own texts (dialog buttons) and sets the locale, so
`Qt.locale(Qt.uiLanguage)` formats numbers and dates the language's way. Every binding that shows a
text updates at once, through Qt's `QQmlEngine::retranslate()`.

Before the app picks a language, the host uses the system's language if the app has it, else
English. `Translations.system_language!({})` says what the system's is. `ROC_QT_LANGUAGE` replaces
it, and UI tests set it to `en`, so they read the same on every computer.

Hot reload keeps the language:

- A Roc reload keeps the state.
- A QML reload makes a fresh engine, and the host gives it the language again.
- After editing a file in `i18n`, restart `dev` with Ctrl+Shift+R; `dev` doesn't watch that folder.

**Under the hood:**

- **The app's translator.** The host installs a Qt `QTranslator` for `app_<language>.qm`.
- **Qt's own texts.** A second translator loads Qt's `qtbase` and `qtdeclarative` catalogs. It answers
  a text they lack with the English source text. Without that, a Polish computer would show "Anuluj"
  in an English app, because every Qt engine installs a translator for the system's language.
- **Why the host does this itself.** `QQmlApplicationEngine` loads `i18n/*.qm` only in `load()`, and
  the host creates the window through `QQmlComponent`.

See `host/src/Translations.cpp`, `platform/Translations.roc` and `cli/I18n.roc`, and
[examples/translations](examples/translations).

## Licence

roc-qt is under the Universal Permissive License, like Roc itself: see
[LICENSE](LICENSE). Some examples contain code and media from other projects,
which keep their own licences. Their READMEs and the `LICENSE-*` files next to
them say which.
