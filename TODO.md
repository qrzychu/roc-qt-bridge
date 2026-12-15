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

The apps have nothing Windows-specific in them; the platform does. Not tried yet.

- [ ] A Linux target in `platform/main.roc` and `dev.roc`
- [ ] `cli/roc-qt.roc`: finding the compiler and Qt, paths, file names
- [ ] `host/src/dev_main.cpp`: loading and reloading the app as a shared library
- [ ] `host/src/runtime.cpp`: memory allocation

## Comparison apps

- [ ] More Qt examples next to their C++: Hangman is the next best
      (notes: `..\..\spike-examples\EXAMPLES.md`)
- [ ] The rest of `examples/native-windows-apps-comparison`
