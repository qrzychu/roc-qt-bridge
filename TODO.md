# To do

## The reification branch (`types-from-reify`)

The branch gets the app's types from the compiler (`Code.ty_of`, in the `reify` fork of Roc) instead
of reading the HTML of `roc docs`. It is the demo of how much simpler that code gets. Its
`docs/compile-time-types.md` is the write-up for the Roc maintainers, and says what works. It also has
`with_tracked`: computed props whose dependencies the compiler finds.

`reify-on-main` is the same on `main` as of `4b325a4` (tokens and owned objects). There the check for
strong handles in a plain `List` reads the state's type too; it skips the states of kinds, which the
fork can't describe in four of the apps. Left: hot reload that starts the state fresh keeps it instead
in todos, todos-modules and todos-elm (the fork's compiler; `main` fails the same with it), and the
dev builds of shaders, media-player, fluent and device-configurator crash.

The compiler is `..\..\spike-reify\toolchain\roc-reify\bin\roc.exe`. Keep `spike-reify` until the branch is
decided on.

## Report to Roc: the compiler crashes instead of showing an error

Roc 0.1.0 on Windows. In `examples/native-windows-apps-comparison/database-browser/main.roc`, rename
the slot in `QueryDone({ id, answer }) =>` to `QueryDon` and run `roc check --no-cache`:

    Access violation in the Roc compiler.
    Fault address: 0x98

The same mistake in a small app gives the right error ("This match expression doesn't cover all
possible cases", missing `QueryDone(_)`).

Also, with other fault addresses, for a correct `match` in `terminal-workspace/main.roc` as long as the type of a
field in another slot (`Resize({ columns, rows })`) stayed open. Two things got around it: moving the body of the
large slot to a function of its own, and an annotation for the open type.

- [ ] Make it smaller, check whether it is known, and report it

## Linux

The host, `build`, `test` and `ui-test` work in the dev container; see "Linux" in `README.md`.

- [ ] Port `cli/roc-qt.roc`, and drop `.devcontainer/roc-qt`. It already compiles and starts on
      Linux. What it takes:
      - Know which system it runs on. basic-cli has no function for it; `Env.var!("OS")` is
        `Windows_NT` on Windows.
      - Paths: use `/` inside the CLI everywhere and turn `\` into `/` where paths come in (arguments,
        `Env.cwd!`, environment variables). Windows takes `/` too. This is most of the lines.
      - One record per system: target (`x64win`, `x64glibc`), `host.lib` or `libhost.a`, `app.dll` or
        `app.so`, `.exe` or nothing, `;` or `:` in `PATH`.
      - Linux: no `msvc_env!` and no `qt.conf`; Qt in `ROC_QT_PREFIX`, and `LD_LIBRARY_PATH` to run an app; its own
        CMake folder (`host/build/x64glibc`), in case the folder is shared with Windows; and
        `QT_QPA_PLATFORM=offscreen` for `--types-only` and `--tests`, which otherwise need a display.
- [ ] Show an app in a window, and try `dev` with one
- [ ] `Pty` (with `forkpty`), `Devices` (termios, hidraw, udev) and `Telemetry` (`/proc`, `/sys`); see
      `host/src/NotAvailable.cpp` and the `#else` in `Telemetry.cpp`. Their messages have no place for "not available"
      in a list of devices or a sample, so those two only log a warning.
- [ ] Packaging for Linux. Roc's linker sets no rpath, so the package needs one added (`patchelf`) or a script that sets
      `LD_LIBRARY_PATH`. `PackageCheck.cpp` doesn't load every library there yet.
- [ ] When the host uses another Qt module, add its `.so` to `x64glibc` in `platform/main.roc`, next to the
      `.lib` for `x64win`, and its package to `.devcontainer/qt.lock` if it isn't there.

## Found while testing on Linux, the same on Windows

- [ ] `roc test examples/todos/main.roc` has a failing `expect`: it wants "Already on the list", the app says
      "Already on the".

## Translations

- [ ] `dev` doesn't watch `i18n`: after editing a text, Ctrl+Shift+R. Watching it would mean making
      the files again, `lrelease`, loading the translators again and `retranslate()`.
- [ ] Plurals: Qt has them (`%n`, three forms in Polish), the text files don't yet.
- [ ] Arguments are `Str`; a number given as a number would be formatted the language's way in QML.
- [ ] `qmllint` doesn't report a function of `Tr.qml` called with the wrong number of arguments. Its
      `--compiler` warnings would, but they report every binding Qt can't compile, in every app.
- [ ] Linux: the generator runs in the CLI, which is Windows-only for now.

## Comparison apps

- [ ] More Qt examples next to their C++: Hangman is the next best
      (notes: `..\..\spike-examples\EXAMPLES.md`)
- [ ] The rest of `examples/native-windows-apps-comparison`

## Report to Roc: a `where` clause on a method changes how its lambda argument is typed

Roc 0.1.0. If a builder method has a `where` clause on the result of its lambda, and a helper inside
the lambda uses the lambda's argument, the argument gets only the fields the helper uses:

```roc
.with_public_props(                              # where [props.QtValue.Encodable([])]
	|model| {
		line = |value| model.history.map(value)
		{ live: model.live, a: line(|s| s + 1) }  # "This record does not have a field named live."
	},
)
```

Without the `where` it compiles. So `with_public_props` has none, and `init` asks for it instead.

## Before updating Roc: messages would no longer be checked

Since the Roc nightly of 2026-11-30, a top-level constant is polymorphic if its type is still open.
`todos = QtObject.address(Todos)` is one: its message type is only known from how `todos` is used. With that
nightly, `outbox.send!(todos, Typo)` compiles and nothing warns about it. Examples whose handler doesn't use all
of a message stop compiling, because the type of the unused part stays open. Roc 0.1.0 doesn't have this.

- [ ] In `platform/QtObject.roc`, ask for something of the message type in `address` and `group`, which keeps
      the constant from becoming polymorphic:
      `where [tag.QtValue.Encodable([]), msg.QtValue.Encodable([])]`.
      All examples still pass `roc check` with Roc 0.1.0, so this can be done before the update.
- [ ] The state given to `objects.create!` has the same problem. Adding `state.QtValue.Encodable([])` to `group`
      should fix it, but with the `reify` fork that made the todos app mix up strings in dev builds. Try it
      again with the new Roc, and run `roc-qt ui-test examples/todos`.
- [ ] A constant like `initial` is also polymorphic then. With the fork, the compiler crashed on `files` and
      `terminal-workspace` until it was written as `initial : Model`, and a test in `http` needed number types
      (`200.U16`).
