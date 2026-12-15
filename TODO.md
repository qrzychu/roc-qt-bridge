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

## Comparison apps

- [ ] Qt's Calculator, Contact List and Bindable Properties, next to their C++
      (notes: `..\..\spike-examples\EXAMPLES.md`)
- [ ] The rest of `examples/native-windows-apps-comparison`
