# Long list

A list of 10,000 rows in which a call that changes one row takes as long as in a list of five.

    roc cli/roc-qt.roc -- dev examples/long-list
    roc cli/roc-qt.roc -- ui-test examples/long-list

This one isn't based on an existing sample. It shows `QtList`, the list type for long lists
that QML shows ([README](../../README.md#long-lists-qtlist)).

The state has the rows as a `QtList`, and they are a prop like any other list:

```roc
Model : { rows : QtList(Row), made : U64 }

.with_public_props(|model| { items: model.rows, count: model.rows.len() })
```

The changes are pure functions on the list, in a pure `update`:

```roc
Bump(at) => Ok({ made, rows: rows.update(at, bump)? })
Add => Ok({ made: made + 1, rows: rows.prepend(row(made)) })
Remove(at) => Ok({ made, rows: rows.remove(at) })
Down(at) => Ok({ made, rows: rows.move(at, at + 1)? })
```

As with `List`, a row that isn't there is an error, which `?` passes on; the handler is a plain
`with_slots`, and after an error the object keeps the state it had.

**A list kept in order.** The rows start in the order of their titles. "Insert Row 25" puts a new
row where its title belongs, and "Rename first to Row 35" gives the first row a new title and
moves it there. The place is found by halving (`place`), 14 steps for 10,000 rows, reading
single rows with `get`, and looked up before the list is changed:

```roc
Rename(at, title) => {
    to = place(rows, title, at)
    Ok({ made, rows: rows.update(at, |old| { ..old, title })?.move(at, to)? })
}
```

Reading the list after a change to it has begun would make the change copy a block of rows. For a
table that the user sorts and searches, see [data-grid](../data-grid): a `QtCache` keeps the order itself.

Each row in the window is a button that can be pressed in. That is the delegate's own state, so
it shows what QML was told: after "First down" the pressed row is still pressed, because a move
is a move. After "Shift 9" it is not: the list's threshold is set to 8 here, nine changes in one
call are over it, and QML then gets all rows instead of the changes.

## The test that the list is not copied

A handler changes the list where it is only while nothing else holds the state. That can be
lost without any test of the app's behaviour failing, so there is a test for it:

    roc cli/roc-qt.roc -- ui-test examples/long-list examples/long-list/tests-in-place --opt=speed

It fills the list, makes one change of each kind, and fails if Roc asked for a block of memory
anywhere near the size of the list. It needs the optimised build: a build with `--opt=dev`,
which `dev` and plain `ui-test` use, copies the list at every change.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/long-list
    roc cli/roc-qt.roc -- dev examples/long-list
    roc cli/roc-qt.roc -- build examples/long-list
    roc cli/roc-qt.roc -- package examples/long-list

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\long-list.exe`.
It needs nothing beyond `qt6-main`.
