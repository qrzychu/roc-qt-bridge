# Hot reload for Roc + Qt Quick

    roc cli/roc-qt.roc -- dev examples/todos          # --opt=dev unless you say --opt=speed

`dev` builds the app as a DLL, starts the dev host `roc_qt_dev.exe`, and then reloads on every save:

- **A `.roc` file** (in the app's folder or in `platform/`) is rebuilt, and the new code replaces the old one while the
  app runs. The state is kept when it still parses into the new state types.
- **A `.qml` or `.js` file** reloads the QML only. The Roc objects, and so all state, stay.
- **A text in `i18n/`** (`*.txt`) makes the texts again (`roc-qt translations`, in the background) and loads them:
  the window shows them at once, in the language it has, and nothing else reloads. A new or renamed key changes
  `Tr.roc` and `Tr.qml` too, which then rebuild the Roc and reload the QML. A start after the texts changed (edited
  while `dev` didn't run) makes them first.
- **C++ changes** need Ctrl+Shift+R.

Keys, in the app's window:

| Key | |
| --- | --- |
| Ctrl+R | rebuild Roc now |
| F5 | reload the QML |
| Ctrl+Shift+R | the dev host exits with 82; the CLI rebuilds the C++ host and the app, and starts again with fresh state. A failed rebuild restarts the last good one |

## The parts

- `platform/dev.roc` has the same header as `platform/main.roc`, but its target is `output: Shared` with
  `inputs_dir: "targets-dev/"`. Both are thin wrappers over `platform/Bridge.roc` (describe, invoke!, snapshot, restore).
- App files are not rewritten. The CLI builds the DLL with
  `roc build --target=x64win --opt=dev --output=<app>\build\dev\app.dll --replace-dep <the app's platform> <abs path of platform\dev.roc> <main.roc>`.
- The host side is in `host/src`:
  - `dev_main.cpp` is `roc_qt_dev.exe`. It owns Qt, loads each build of the DLL, watches the files, runs the build
    command and the QML check, and swaps.
  - `shim.cpp` is linked into the DLL (`shim.lib`, no Qt). It forwards Roc's runtime and the hosted functions to the exe.
  - `dev_api.h` is the versioned contract between the two (`ROC_QT_DEV_API_VERSION`). The exe refuses a DLL built
    against another version, and says to restart with Ctrl+Shift+R, which rebuilds the dev host.
  - `Host::reload` does the swap; `RocApp.h` is the table of the six Roc entry points (`init`, `describe`, `invoke`,
    `snapshot`, `restore`, `drop`).
- The DLL has no Qt in it, only Roc and the C runtime. The exe passes the allocator (`roc_alloc` and friends), `dbg`,
  `expect_failed`, `crashed` and every hosted function (`post`, `wait`, `log_error`, SQLite, files, services). So all
  allocations come from one allocator, and values made by one build can be used and freed after the next one is loaded.
- Each build is copied to `build/loaded/app-<pid>-<n>.dll` before it is loaded, so that the linker can overwrite
  `app.dll` while the session runs. Copies from earlier sessions are deleted at the start.

## What happens at a Roc reload

1. A `.roc` file changed (watched: the app's folder and `platform/`; a stamp of names, sizes and times says whether a
   `.roc` file really changed, because the app's database is in the same folder). After 300 ms the build command runs in
   a process, never blocking the window. A save during a build makes one more build after it.
   `roc` exits with 2 when the build worked with warnings; that counts as success.
2. At the same time the app's Roc types are read again with `roc docs` (`host/src/DocsProbe.cpp`) and written to
   `build/roc.types.json`. The signals, row types and the shape of an empty group come from there, so an object without
   types is an error (see "Editor support" in the [README](../README.md#editor-support)).
3. `Host::reload` takes a **snapshot** of every object with the old code: its state, not its public props, encoded with
   the `QtValue` codecs, and copies it out of Roc's memory. A strong handle (`Slots.Owned`) in a state goes along: the
   host keeps the object while its token is only in the copy, and the new build gets a new token for the same id.
   Of an object of a kind, the snapshot has the address of the object that made it (as the text of its id).
   Of one QML made (`creatable_in_qml`), it has its key instead.
   Subscriptions (`with_subscriptions`) are not in it: they are functions of the builder, and what each object
   listens to is worked out from its state (step 7).
4. The messages that wait in the host's queue (`Host::keep`) are copied too, because their texts can be literals inside
   the old DLL. Then the old code frees its own app (`drop`) and the new code starts (`init`).
5. The new code **restores** all the snapshots, or none:
   - **State kept:** every object parses. Any change that keeps the data shape keeps the state: behaviour, values,
     props, QML, signals, and fields added with a default.
   - **New fields:** if some do not parse, the new build's `init_with!` functions run (not `init!`: no services), and
     the host adds the fields that only the new code has, with the values of the
     fresh object: its first state (an object of a kind takes them from the fresh one with the same id, or else from the first; a kind
     starts without objects, so a new field in the state of a kind can't get a value this way), and
     tries once more. This only goes for fields of the state itself, not for records in it. The objects the fresh
     first states made go with them, at once, and are never made, but for those in a new field, which the restored
     state keeps.
   - **Fresh state:** if it still fails, *every* object starts again from the new `init`, and services that need state
     are stopped. Then the `init!` functions run, as at the first start (the `init_with!` ones ran in the step
     before, and their objects are kept); neither runs when the state is kept. The log says `FRESH STATE (an object's state doesn't parse into its new state type)`.
6. The old DLL is **unloaded** and deleted. Nothing points into it any more: the state was copied out, the waiting
   messages were copied, and the old code freed its app. (Tested with 20 reloads while a message was always waiting:
   memory stayed the same.)
7. If every object kept its shape (name, props and their types, signals, writable props), only the props are
   emitted again, and the QObjects and the QML stay. Otherwise the objects and the QML are rebuilt, and the QML check
   runs again.
   Then the host forgets who listened to whom and asks every object what it listens to now (`describe` gives each
   object's list, worked out by the new build from the restored state), subscribes them again, and each
   subscription gets the current `Changed` at once, as a new one does. So subscriptions come back by themselves,
   and a change to `with_subscriptions` in the code takes effect at the reload.

Queued `post`s find their target **by name** when they run, because a reload can renumber the objects. A `QtList` and a
`QtCache` snapshot their rows and their threshold, not their changes; a state can change from `List` to `QtList` across a
reload.

The log says what happened: `Roc reloaded in 40 ms: state kept`, `state kept, new fields have their initial values`, or
`FRESH STATE ...`, and `objects changed shape so they and the QML were rebuilt`.

Parsing is the compatibility check: there is no schema version. The derived parser skips unknown fields and fills missing
fields that have a default (`field : U32 ?? 0`). So renaming such a field still "survives", with the default.

State is not props: a counter with the state `{ count, unsaved }` and the props `{ count, dirty }` snapshots both
fields of the state. A state type has to be encodable and parseable; a nominal type opts in with `encoder_for : _` and
`parser_for : _`.

What was measured on the counter example when this was built, not measured again since:

| Change | Result |
|---|---|
| Step 1 → 2 | State kept; build about 1 s, swap about 42 ms |
| QML label edit | QML reloaded in about 90 ms, state kept |
| New public prop | Objects and QML rebuilt, state kept |
| New field in the state | Objects and QML rebuilt, state kept; the field has its initial value |
| State field type change (U32 → Bool) | Fresh state, logged as `FRESH STATE (...)` |
| Compile error | Last good build keeps running; after the fix, state kept |
| A text changed in `i18n` | Texts made again and shown, a few seconds (the CLI runs); state and QML kept |
| A mistake in an `i18n` file | Reported; the app keeps the texts it had |
| Ctrl+Shift+R | Host and app rebuilt, restarted with fresh state |

## What happens at a QML reload

A save of a `.qml` or `.js` file (after 100 ms; editors save by replacing the file, which drops it from the watcher, so
each event adds back whatever isn't watched) or F5 reloads the QML. The Roc objects belong to the host, so they and
their state stay. The window geometry stays too.

Objects that QML makes itself (`Counter { key: "apples" }`, a kind with `creatable_in_qml`) are
made again by the new QML. Each new one takes the id and the state of the old one with the same
kind and key, in Roc, as a Roc reload keeps objects by their ids: an address kept of it still
reaches it, `start!` doesn't run again, and the props the new QML declares go through their
setters again. The old ones go with the old window, and that removes nothing. Two objects with one
key in the new QML are an error (a QML warning), and the second to complete is no Roc object. The
same goes for a Roc reload whose objects changed shape, which loads the QML again too; one that
keeps them keeps the QML objects as they are.

A QML reload doesn't blink. The dev host keeps the old window on screen and builds the new one in a fresh engine. The new
window is shown directly under the old one, without taking focus. On its first `frameSwapped` the old window goes away
and focus moves to the new one if the old window had it. If no frame arrives within 1 s, the swap happens anyway.
Measured with `WindowFromPoint` sampling at the window centre: no gap between the two windows. The z-order placement is
Windows-only. Elsewhere the new window may briefly show on top before the old one closes.

Qt 6 shares compiled QML between engines by URL, and the old window keeps the old types alive. So each reload loads a
copy of the QML directory from `build/dev/qml-reload/<n>`, and error messages are mapped back to the real files.

The root is created through `QQmlComponent` (`beginCreate`), so that the new window gets the old one's geometry before it
is shown. A broken file shows an error window with the messages; the next save recovers. The session never dies on a
QML typo.

With `--check` (`dev` always passes it), every QML file of the app goes through `qmllint` after each reload, against the
current Roc types, so mistakes the engine only notices when a binding runs are printed at once. `roc-qt build` uses the
same check to fail the build.

## Limits

- QML-local state (text typed into a field, scroll positions, `property var` values, focus) is lost on a QML reload.
- An object QML made that the new QML no longer makes, or makes with another key, goes with its state when the old window does.
- C++ host changes need Ctrl+Shift+R, which starts with fresh state. Handing the state over through a file is not built.
- The whole app starts fresh if one object can't restore. Renamed fields with a default "survive" with their default.
- Effects are not replayed or undone: a reload doesn't run `init` effects for the restored objects.
- Replaying the message log was rejected: effects (SQLite writes, `post`, timers) would run again, and a changed
  `update` turns the same log into a different state.
- `roc_crashed` still exits the process.
- `dev` and `ui-test` build with `--opt=dev`, which copies a `QtList` or `QtCache` at every change (see the
  [README](../README.md#long-lists-qtlist)); this is about speed, not about what the app shows.
- `roc-qt ui-test` runs the same dev host without a window, so a UI test can cover a hot reload too.
