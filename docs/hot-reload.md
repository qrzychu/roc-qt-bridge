# Hot reload for Roc + Qt Quick

## In the platform today

```
roc cli\roc-qt.roc -- dev examples\counter          # --opt=dev by default
```

- `platform\dev.roc` has the same header as `platform\main.roc`, but its
  target is `output: Shared` with `inputs_dir: "targets-dev/"`. Both are thin
  wrappers over `platform\Bridge.roc` (describe, invoke!, snapshot, restore).
- App files are not rewritten. The CLI builds the DLL with
  `roc build --replace-dep <abs path of main.roc> <abs path of dev.roc>`.
- The host side lives in `host\src`:
  - `dev_main.cpp` is the dev exe `roc_qt_dev.exe`. It loads a copy of each
    DLL build, watches `*.roc`, `*.qml` and `*.js`, rebuilds and swaps.
  - `shim.cpp` is linked into the DLL. It forwards the Roc runtime and the
    hosted functions to the exe.
  - `dev_api.h` is the versioned ABI between the two.
- `Host::reload` takes a snapshot with the old code, inits the new code, and
  restores every object or none.
  - If every object keeps the same shape, only the props are re-emitted.
  - Otherwise the objects and the QML are rebuilt.
  - If the old state doesn't parse, the host adds the fields that only the new code has, with
    the values of the fresh object, and tries once more. An object of a group takes them from the
    fresh one with its id, or else from the first. This only goes for fields of the state
    itself, not for records in it.
- Keys: Ctrl+R rebuilds Roc, F5 reloads QML, and Ctrl+Shift+R exits with 82.
  On 82 the CLI rebuilds the host and the app and restarts with fresh state.
- Roc 0.1.0 with `--opt=dev` works. The nightly miscompile described below
  did not reproduce on 0.1.0.

Tested on the counter example:

| Change | Result |
|---|---|
| Step 1 → 2 | State kept; build about 1 s, swap about 42 ms |
| QML label edit | QML reloaded in about 90 ms, state kept |
| New public prop | Objects and QML rebuilt, state kept |
| New field in the state | Objects and QML rebuilt, state kept; the field has its initial value |
| State field type change (U32 → Bool) | Fresh state, logged as `FRESH STATE (...)` |
| Compile error | Last good build keeps running; after the fix, state kept |
| Ctrl+Shift+R | Host and app rebuilt, restarted with fresh state |

Limits in dev mode:

- Each reload of Roc code leaves the old DLL loaded, and the old app state in memory, until the dev session ends: about
  0.8 MB per reload for `todos`, nearly all of it the DLL. Built apps don't reload, so they aren't affected.
- C++ changes need Ctrl+Shift+R.
- QML-local state is lost on a QML reload.

A QML reload doesn't blink. The dev host keeps the old window on screen and
builds the new one in a fresh engine. The new window is shown directly under
the old one, without taking focus. On its first `frameSwapped` the old window
goes away and focus moves to the new one if the old window had it. If no frame
arrives within 1 s, the swap happens anyway. Measured with `WindowFromPoint`
sampling at the window centre: no gap between the two windows.

Qt 6 shares compiled QML between engines by URL, and the old window keeps the
old types alive. So each reload loads a copy of the QML directory from
`build/dev/qml-reload/<n>`, and error messages are mapped back to the real
files. The z-order placement is Windows-only. Elsewhere the new window may
briefly show on top before the old one closes.

The rest of this file is the original research. It used the prototype in
`research/hot-reload/` and the Roc nightly `2026-10-28-bad769b`.

## Summary

- **QML** reloads in place. A file watcher deletes the root window, calls
  `QQmlEngine::clearComponentCache()` and creates the root again at the same
  geometry. The Roc objects are context properties, so they and their state
  survive. Takes about 100 ms.
- **Roc logic** reloads in place too. The app is built as a **DLL**
  (`output: Shared` in the platform's target), and the dev host loads each new
  build next to the old one and swaps them. A full swap takes about 20 ms
  after a 2?5 s `roc build`.
- **State** crosses a reload through a serialization round trip. The old code
  encodes every object's *state* (not its public props) with the QtValue
  codecs, and the new code parses it into its own state types.
  - **Case 1, state survives:** all objects parse. Any change that keeps the
    data shape keeps the state: behaviour, values, props, QML, signals, and
    fields added with a default.
  - **Case 2, fresh state:** any object fails to parse, so *every* object
    starts again from the new `init`. The log says which object and why.
- **Tooling** is a Roc script (`cli/dev.roc` on basic-cli). It builds the host
  and the app and runs the session. On exit code 82 it rebuilds everything and
  restarts, like `roc run windows dev`.

## How roc-windows does it

`roc run windows dev` (`_ref/cli/windows.roc`, `dev_session!`) builds an exe
with `--opt=dev` and runs it in a loop.

- The host marks the dev build with an RCDATA resource
  (`roc-windows-development-1`).
- In that mode, Ctrl+R makes the app exit with code 82
  (`host/src/window/mod.rs`, `RELOAD_EXIT`).
- The CLI then rebuilds and relaunches. If the build fails, it relaunches the
  last good exe.

There is **no state handoff**: only what the app wrote to disk survives
(`docs/apps.adoc`, "Reload during development"). The prototype keeps that
loop as a fallback (Ctrl+Shift+R) and adds an in-process swap with state on
top.

## Findings

### 1. QML reload (verified)

- **Order matters.** Delete the old root *before* `clearComponentCache()`.
  Clearing the cache while the old objects are alive breaks their bindings.
- **Load through `QQmlComponent` rather than `engine.load`.** With
  `beginCreate`, the host can set the old window's geometry before
  `completeCreate` shows the window. Verified: same position and size after a
  reload.
- **Survives:** the Roc objects, all Roc state, and the window geometry.
- **Lost:** QML-local state, such as text typed into a field, scroll
  positions, `property var` values and focus.
- **Flicker:** the window is recreated, so there is a short flash. The way to
  avoid both the flash and the lost geometry is to make the root a persistent
  `Window` and reload only its content with a `Loader` (`source` reset after
  the cache is cleared). Not prototyped. The platform instead swaps two
  windows; see "In the platform today".
- **Watching:** editors save by replacing files, which drops them from
  `QFileSystemWatcher`. Re-add any missing path after each event, debounced by
  100 ms.
  - Do *not* remove and re-add paths that are still watched. On Windows that
    reports a spurious change; seen as a second build per Ctrl+R before it was
    fixed.
- **QML errors:** a broken file shows an error window with the messages. The
  next save recovers (verified). The session never dies on a QML typo.
- **Watched files:** `*.js` helpers and `roc_qt_meta.json` are watched as
  well. `roc_qt_meta.json` is re-read on each Roc reload, because the signal
  specs come from it.

### 2. Roc logic reload

**(a) DLL swap: chosen, and verified.**

- Neither Roc 0.1.0 nor the nightly has a `--lib` flag. The output kind is set
  per target in the platform header: `x64win: { inputs: [...], output: Shared }`
  makes lld-link produce a DLL (`/dll`).
- COFF has no auto-export, so the host-side static lib (`host/shim.cpp`)
  exports `roc_qt_dev_attach` with `__declspec(dllexport)`.
- The DLL contains no Qt, only Roc and the CRT. `dumpbin /dependents` shows
  `api-ms-win-crt-runtime`, `VCRUNTIME140` and `KERNEL32`.
- The exe↔DLL contract is two versioned function tables (`host/dev_api.h`):
  - The exe passes `roc_alloc`/`dealloc`/`realloc`/`dbg`/`expect_failed`/`crashed`
    and the hosted effects (`post`, `wait`, `log_error`, `sqlite_execute`).
  - The DLL returns `init`/`describe`/`invoke`/`snapshot`/`restore`.
  - Allocations therefore come from one allocator, and refcounted values can
    cross generations.
- Each build is copied to `build/loaded/app-<pid>-<n>.dll` before
  `LoadLibrary`, so the linker can overwrite `app.dll` while the session runs.
- Old DLLs are **never unloaded**. Values may still point into them: static
  strings, and closures in queued messages. A session leaks one DLL and one old
  app box per reload.
- Queued `post`s resolve their target **by name** when they run, because a
  reload can renumber the objects.

**(b) Restart the exe and hand state over.** This uses the same
snapshot/restore hooks, written to a file before exit 82 and read at startup.
It is the only way to also pick up C++ host changes. It is not built: the
prototype's Ctrl+Shift+R restarts with fresh state. It is worth adding with a
small node-list file format.

**Replaying the message log** was rejected. Effects (SQLite writes, `post`,
timers) would run again unless they were recorded and stubbed. A changed
`update` also turns the same log into a different state, which is surprising.

### 3. State across a reload (verified)

**State is not props.** `Counter`'s state is the nominal
`CounterModel := { count, unsaved }`; its props are `{ count, dirty }`.
Restoring from props loses hidden fields. An early bug did exactly that, and
`unsaved` silently became 0. So the object carries a state codec:

```roc
qt_counter = QtObject.create(Counter, "/counter")
    .with_public_props(|state| { count: state.count, dirty: state.unsaved > 0 })
    .with_reloadable_state()   # state must derive QtValue encode + parse
```

A nominal state type opts into derived codecs with `encoder_for : _` and
`parser_for : _` in its body.

| Change while running (counter at 3, unsaved) | Result |
|---|---|
| `step(state, 1)` → `step(state, 2)`, then `3` | Swapped in place, state kept, `+` now adds 2/3 |
| QML label text | QML reloaded (68?125 ms), state and geometry kept |
| Add `clicks : U32 ?? 0` to the model | State kept, new field defaulted |
| Add a public prop (`note`) + use it in QML | QObjects rebuilt, QML reloaded (121 ms), state kept |
| Add a required `note : Str` to the model | **Fresh state** for all objects: `Counter: its state doesn't parse into the new state type` |
| Compile error | `build failed`, the last good build keeps running |

Parsing *is* the compatibility check: there is no explicit schema version.
The derived parser skips unknown fields and fills missing defaulted fields.
So renaming a defaulted field still "survives", but the renamed field takes
its default. If that matters, add a fingerprint of the encoded type to the
snapshot.

### Compiler findings

- **Roc 0.1.0 can't compile this platform** (its QtValue codec API changed).
  The nightly can. `cli/dev.roc` runs on Roc 0.1.0 and basic-cli 0.28.1.
- **`--opt=dev` miscompiles the restore path.** An object created by
  `restore` (or by `invoke` after a restore) snapshots its *props* instead of
  its *state*. With the dev backend, `unsaved` was lost on the second reload.
  The interpreter (`roc test`, the new expect in `app.roc`) and `--opt=speed`
  are both correct. Hence the CLI defaults to `ROC_QT_OPT=speed`.
  - Speed: builds take 2?5 s (1.5?3.3 s of it in roc).
  - Dev: builds take about 1 s.
  - This is worth a minimal repro upstream.
- **The nightly crashes on missing codecs.** If a nominal type without
  `encoder_for`/`parser_for` is used with `with_reloadable_state`, the nightly
  crashes (access violation in monotype) instead of reporting an error.
  `roc/zig-out/bin/roc.exe` reports the missing method properly.
- **`roc build` exits with 2 for warnings only.** That counts as success,
  as roc-windows also does.

## Recommended design for the platform

**Roc platform**

- **Make state codecs part of every object.** Because the rule is
  all-or-nothing, one object without them forces fresh state for the whole
  app. Either require `state.QtValue.Encodable/Parseable` in `init`, or keep
  `with_reloadable_state()` but log non-reloadable objects at every reload.
  The prototype does the latter.
- **Two extra provides:**
  - `roc_qt_snapshot(app, index) -> List(Node)`
  - `roc_qt_restore(app, index, List(Node)) -> { qapp, restored, properties }`
- **Plumbing:** `Registration`/`Entity` gain `snapshot : {} -> List(Node)` and
  `restore : List(Node) -> Try(Entity, [CannotRestore])`. See
  `platform/QtObject.roc`, `Entity.roc`, `QApp.roc` and `main.roc`.
- **Later:**
  - Per-object fallback, which changes the rule to "restore what parses".
  - An optional migration hook: `migrate : List(Node) -> Try(state, _)`,
    tried when the plain parse fails.

**Host**

- **One exe target (`roc_qt_dev`) alongside the normal static host.**
  Release builds stay a single static exe. Dev builds link the app as a DLL
  against `shim.lib`, and the dev exe provides the runtime and the effects
  through the table.
  - Open question: the platform header has one `output` per target name.
    Shipping both needs either a second target name (if Roc allows custom
    names) or a dev variant of the platform. The prototype simply switched
    `x64win` to `Shared`.
- **Dev exe responsibilities:**
  - Watch QML and Roc sources.
  - Run the build command with `QProcess`, never blocking the UI.
  - Load the DLL from a copy.
  - Init, then snapshot all, restore all, and fall back to all fresh.
  - If object names, props and signals are unchanged, `setProps` on the
    existing QObjects. Otherwise rebuild them and reload QML.
  - Key bindings: Ctrl+R (rebuild Roc), F5 (QML only), and Ctrl+Shift+R
    (exit 82).
  - Show QML errors in a window.

**`dev` command (Roc)**

`cli/dev.roc` does the following:

1. Finds VS 2022 with vswhere, and reads `vcvars64` + `set` once into an
   environment for the build tools.
2. Builds the host with CMake/Ninja (`shim.lib` + CRT import libs into
   `platform/targets/x64win`, and `build/roc_qt_dev.exe`).
3. Builds `build/app.dll`.
4. Writes `qt.conf`.
5. Runs the dev exe with Qt on `PATH`, passing the app build command line so
   the exe can rebuild by itself.
6. On exit 82, rebuilds everything and restarts. A failed build restarts the
   last good one.

In the real platform this becomes the platform's `roc run <platform> dev`
equivalent.

## Running the prototype

From `research/hot-reload`, with `roc` 0.1.0 on `PATH`:

```
roc cli/dev.roc            # build host + app, run the session
roc cli/dev.roc -- build   # build only
```

Environment variables:

| Variable | What it sets |
|---|---|
| `ROC_QT_ROC` | Compiler for the app. Default: the nightly path above. |
| `ROC_QT_OPT` | `speed` (default) or `dev`. |
| `ROC_QT_PREFIX` | Qt location. |

While it runs, try these:

- Edit `qml/*.qml` or `app/app.roc` (`platform/*.roc` is watched too).
- Ctrl+R: rebuild the Roc app.
- F5: reload QML.
- Ctrl+Shift+R: rebuild everything and restart.

The log goes to the console. Each reload logs `state kept (N objects)` or
`FRESH STATE, because …`.

Tests: `<nightly roc> test app/app.roc` runs 26 expects, including the
snapshot → restore → snapshot round trip.

## Limitations

- The old DLL and the old app box stay in memory after each Roc reload. Fine for a dev session.
- QML-local state is lost on a QML reload, and the window is recreated (a
  flash). A persistent window with a content `Loader` would fix both.
- C++ host changes need a restart (Ctrl+Shift+R), which means fresh state
  until (b) is added.
- The whole app falls back to fresh state if one object can't restore.
  Removed defaulted fields and renames "survive" silently with defaults.
- Effects are not replayed or undone: a reload doesn't re-run `init` effects
  for restored objects.
- Pending queued `post`s run against the new code.
- `roc_crashed` still exits the process. A dev host could instead keep the
  old generation running.
- The dev backend bug (above) means speed builds for now.
