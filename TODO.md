# To do

## Rebase the reification branch (`types-from-reify`)

The branch gets the app's types from the compiler (`Code.ty_of`, in the `reify`
fork of Roc) instead of reading the HTML of `roc docs`. It is the demo of how much
simpler that code gets, and its `docs/compile-time-types.md` is the write-up for
the Roc maintainers. It was last in step with this branch at `433cce5`, before
objects got addresses and groups.

- [ ] Rebase or merge onto `main`. Expect conflicts in `platform/QtObject.roc`,
      `QApp.roc`, `Entity.roc`, `Bridge.roc`, and in the host's `Host.cpp`,
      `Host.h` and `dev_main.cpp`.
- [ ] Drop what addresses made unnecessary: the `objs` type parameter, the
      `NoObject` tag, `sends` in `QtTypes.describe`, and `host/src/Targets.*`.
- [ ] Describe groups too: `init_many` has to call `Code.ty_of` like `init`.
- [ ] Remove `host/src/DocsProbe.*` again; that difference is the demo.
- [ ] Run `roc-qt ui-test examples/todos` with the fork's compiler.
- [ ] Update the write-up: measure again, and remove the parts about
      `trigger_other!` and `NoObject`. Try the smaller idea in it as well
      (`ParseTagUnionSpec` listing its tags).

The compiler is built: `..\..\spike-reify\toolchain\roc-reify\bin\roc.exe`. Put that
folder first on `PATH` for the commands above. Keep `spike-reify` until this is done.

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
