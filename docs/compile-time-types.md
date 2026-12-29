# What a Qt platform would gain from compile-time type info

For the Roc maintainers. roc-qt is a platform for Qt Quick (QML) apps. This page
compares the same features built twice: on stock Roc 0.1.0, and with `Code` from
the [`reify` fork][fork], written as if that were part of Roc.

[Issue #11594][issue] asks for something "compelling and currently impossible".
Here is our candidate:

> **A platform can't find out which tags are in a union the app defined.**

So it can't give QML a method per message, and QML, its editor and its linter
can't know which messages exist.

There is a second argument, plainly weaker than the first:
[props whose dependencies the compiler finds](#second-argument-computed-props-without-a-key).
The app's author writes a calculation, and it is done again when something it
reads changed. Stock Roc can do this too, and with a slightly stricter API than
ours just as safely. But the author has to say what the calculation depends on.

There is a third, from the platform's newer work on objects that values own:
[a rule about strong handles](#third-use-strong-handles-in-a-plain-list),
checked from the state's type instead of from `roc docs`. It shows how far
this goes and where the fork stops it.

**Status:** `main` is the stock version, the branch `reify-on-main` the fork
version: `main` as of `4b325a4` merged into `types-from-reify` (which was on
`main` as of `79190ab`; see [On a newer main](#on-a-newer-main-branch-reify-on-main)).
Both have the same 35 example apps on Windows. With the fork, all 35 compile and
pass `roc test`; of the 238 UI tests in 41 suites, 234 pass (`main` with stock
Roc: 237), 45 of them only in an optimized build. With the fork's newer
nightly (`nightly-reify-2026-12-26`, branch `reify-e7d804c`) every UI test passes
in dev builds too; [How the fork did](#how-the-fork-did) has the rest.

## The feature

The app handles its messages as tags, as any Elm-style Roc app would. It doesn't
have to declare the union; Roc infers it:

```roc
update = |model, slot|
	match slot {
		SetDraft(text) => ...
		Add => ...
		ClearDone => ...
		Changed({ id, done }) => ...
	}
```

We want to use them from QML like this, with completion and lint errors:

```qml
onClicked: Todos.clearDone()
```

Without the tag names, the best a platform can offer is a string, and a typo in
it is only found when someone clicks the button:

```qml
onClicked: Todos.send("ClearDon")
```

With them, a misspelled method fails `roc-qt build`:

```
Main.qml:57:59: Member "clearDon" not found on type "RocTodos" [missing-property]
            Button { text: "Clear done"; onClicked: Todos.clearDon() }
                                                          ^^^^^^^^
Info: Did you mean "clearDone"?
```

The platform needs four things it can't get from inside Roc today:

| Needed | Stock Roc 0.1.0, inside the platform |
| --- | --- |
| Tags and payload types of the message union | No. `ParseTagUnionSpec.parse` takes a tag name; nothing lists them |
| The same for the signal union | No. The app has to pass one example value per tag |
| Row fields of a list that starts empty | Only with an example value. `FieldNames.iter` could probably help |
| The name `Todo` of a row's type | No |

Examples are not a real answer for unions. Nothing tells the author that one is
missing, so the list silently falls behind the type.

## Version 1: stock Roc

`roc docs` is the only command we found that prints inferred types. So our tool:

1. Finds each `name = QtObject.create(...)` in `main.roc`, and the address it
   belongs to, with regexes.
2. Writes a copy of `main.roc` with an unannotated alias for each, because an
   annotation like `QtObject(Model, _, ...)` would hide the inferred type.
3. Runs `roc docs` on the copy and deletes it.
4. Cuts the types out of the HTML with regexes, undoes the HTML escaping, and
   parses Roc's type syntax with a hand-written parser in C++.
5. Saves the result as JSON next to the executable for the app to load.

```cpp
static const QRegularExpression code(
    "<code class=\"entry-(?:signature|type-def)-code\">(.*?)</code>", dotAll);
```

It works, including for empty lists and undeclared signals. Its problems come
from where it sits, outside the compiler:

- A change to the HTML of `roc docs` breaks it.
- Objects in other modules, or made inside a function, are not found.
- Plain `roc build` doesn't run it, so the JSON can be out of date. The program
  has to handle types that don't match its own code.
- Every other platform that wants this would have to write it again.

## Version 2: `Code.ty_of`

The platform asks the compiler, where the types are already type variables of
`QtObject`:

```roc
with_types = |builder| {
	slots_proxy : Code.Proxy(msg)
	slots_proxy = Code.proxy()
	# ... the same for the signals and the props

	types = QtTypes.describe(builder.object, { slots: Code.ty_of(slots_proxy), ... })
	{ ..builder, types }
}
```

`QtTypes.describe` is an ordinary function over `Code.Ty`:

```roc
match ty {
	Str => "{\"k\":\"str\"}"
	ListOf(item) => ...
	Record(fields) => ...
	TagUnion(tags) => ...
	Named(name, _, backing) => ...
	...
}
```

The apps don't change for this. There is no second compiler run, no file to
ship, and nothing to go out of date: the description is part of the program it
describes.

`ty_of` needs the whole type to be fixed, or it gives the error `type not fixed`.
That is right, but it found message types nothing had fixed; see
[below](#how-the-fork-did).

## Side by side

The C++ that turns a description into QML methods and types is the same in both
versions and isn't counted.

| | Stock Roc | With `Code.ty_of` |
| --- | --- | --- |
| Code that gets the types | 372 lines of C++, plus 63 in the host, the CLI and the platform | 46 lines of Roc, plus 41 to pass them to the host |
| Whole difference | | 348 fewer lines |
| The same on `main` at `4b325a4` (more types, handles) | 511 lines of C++ | 114 lines of Roc, plus 37 of C++ for the kinds of addresses |
| Where it runs | a separate tool | the platform |
| Works with plain `roc build` | no | yes |
| Objects in other modules | not found | found |
| Can disagree with the running code | yes | no |
| Extra file to ship | yes | no |
| Extra compiler run per build | `roc docs`, about 0.3 s | none |
| Depends on | HTML meant for people | a language API |
| Needed by app authors | stock Roc | the fork |

The counts leave out blank lines, comments, tests and the generated header. The
first two rows are for `main` as of `79190ab`.

Compile times for the todos example, uncached, five runs each, with each
version's own compiler:

| | Stock Roc | Fork |
| --- | --- | --- |
| `roc check` | 252 ms (249-327) | 347 ms (340-582) |
| `roc build --opt=speed` | 5.9 s (5.8-7.1) | 5.5 s (5.5-6.5) |

The first number is the middle one, then the range.

Neither version makes QML check argument *types*: `qmllint` in Qt 6.8 doesn't
flag `Todos.remove("abc")`. Roc's parser rejects that message at runtime.

## Second argument: computed props without a key

Some props take long to work out, or are long lists. They should only be
calculated again when what they depend on changed. If that is forgotten
somewhere, the window shows an old value and nothing says so.

Stock Roc, on `main`. The author says what the props depend on:

```roc
.with_computed(
	|{ country, duration, .. }| (country, duration),
	|_, (country, duration)| { price_per_month: price_per_month({ country, duration }) },
)
```

The fork, unmodified. The author only writes the calculation:

```roc
Costs := [Calc].{
	props : Model -> { price_per_month : Dec }
	props = |model| { price_per_month: price_per_month(model) }
}

.with_tracked(Costs.Calc)
```

What the author gains:

- **Only the calculation is written.** The fields it depends on are not listed,
  neither as a key nor as the parameters that take the key apart.
- **Nothing has to be kept in sync.** When the price starts to depend on the age,
  only the calculation changes. With a key, the key has to change too.
- **Helpers that take the whole model work.** `price_per_month(model)` calls
  `price(model)`, and only what they read counts. With a key, a helper has to take
  the smaller record, as these two do, or the key is the whole model and it is
  calculated for every message.

This is a gain in comfort, not in safety: see
[what stock Roc can do instead](#what-stock-roc-can-do-instead).

How it works: the compiler gives the platform the body of `props` with the
functions it calls written out (`Code.Inlined`). `platform/Reads.roc` walks it and
finds that it reads `country` and `duration`, inside `price_per_month` and
`price`, and never `age`. This happens at compile time. At runtime, `with_tracked`
compares only those two fields with their last values. `examples/qt-comparison/subscription` uses it.

### Can it go stale?

Not by forgetting something, because nobody lists anything. The model can be used
in two ways in a description: a field is taken from it, which `Reads` follows, or
anything else, which counts as reading all of it. So what `Reads` doesn't
understand costs time, never correctness. The tests are in `Reads.roc` and
`QtObject.roc`:

| What the calculation does | What counts as read |
| --- | --- |
| `\|{ country, .. }\|`, `model.filter.text` | those fields |
| calls a helper that takes the whole, annotated `Model` | only what the helper reads |
| reads a field in one branch only | that field, always |
| `match` on a tag union | the union, with all payloads |
| takes something from a list or a tuple | all of it |
| the whole model is a tag union | all of it: `with_tracked` is useless there |
| gives the model to a recursive function, or returns or shows it | all of it |
| reads a field that isn't in the model | compile error |
| doesn't have its whole type written down | compile error |

Two things are left:

- It relies on the description being right. A bug in the fork there could hide a
  read.
- Fields are compared as the platform's encoder writes them. If a type has a
  hand-written `encoder_for` that leaves something out, a change in that part
  isn't seen. Hot reload loses the same part. A key compared with `==` has this
  problem with a hand-written `is_eq`.

### What stock Roc can do instead

**Be just as safe.** The only danger in `with_computed` is that the second
function also gets the whole state. If it only got the key, a forgotten field
would be a name that doesn't exist: a compile error. That is an API choice we can
make today. What remains is that the names are written twice, and that a helper
that takes the whole `Model` has to be split up or makes everything the key.

**Find the fields from a lambda's own type.** In `(deps -> more)`, Roc infers
`{ country : c, duration : d, .. }` for `deps`, exactly the fields that are used.
The platform can encode the state and parse it as that smaller record. We tried
it, and it works on stock Roc, but:

- `|{ contry, .. }|` passes `roc check`, and crashes when the app runs.
- The type only says what the lambda needs. `|{ items, .. }| items.len()` leaves
  the type of `items` open, which is a compile error, so most lambdas need an
  annotation after all. For rows that are passed on, it would have to list every
  field the QML uses.
- The whole state is encoded and parsed for every message.

If the platform says `(state -> more)` instead, the lambda's parameter is the
whole state and the smaller type is gone. That is why the fork version reads the
body and not the type.

### What it costs

A list of 10,000 rows, of which another prop counts some. Milliseconds per
message, including Qt; the middle of six runs, and the range:

| | Another field changes | A row changes |
| --- | --- | --- |
| Stock, no computed props | 4.2 (4.0-4.5) | 7.8 (7.5-8.0) |
| Stock, `with_computed` and a key | 0.1 (0.1-0.1) | 7.7 (7.4-8.2) |
| Stock, encode and parse the smaller record | 3.7 (3.4-3.9) | 11.3 (10.9-11.4) |
| Fork, no computed props | 3.8 (3.7-4.2) | 7.4 (7.3-8.1) |
| Fork, `with_computed` and a key | 0.1 (0.1-0.1) | 7.5 (7.0-8.1) |
| Fork, `with_tracked` | 1.8 (1.7-2.1) | 11.4 (11.2-12.5) |

`with_tracked` is slower than a key here because the list is one of the things it
reads. It has to encode the fields to compare them, while `==` on a key compares
the lists directly. A changed row costs more too, because the new list is encoded
again to compare with later. So for long lists, the key is better. The fields of
subscription are a text and two small values; we didn't measure those.

The code is not small: `Reads.roc` is 177 lines, of which 103 find and compare and
74 are an encoder. The app's saving is one line of key.

### Why not a lambda?

This is what we want to write:

```roc
.with_tracked(|{ country, duration, .. }| { price_per_month: ... })
```

The fork can describe that lambda, with no annotation at all. But a description
can't be called ("There is no way to call a `Code`"), and the platform needs to
do both. Passing the same lambda twice works, and is unsafe in a new way: the
author can change one of them. A method of a type gets around it, because the
platform can name `Calc.props` twice and know it is one function. The price is a
type with a name, and an annotation: without one the fork says `cannot reify a
polymorphic function`, even if the state fixes everything later.

It takes little to fix. In a copy of the fork we added `Code.both`, 49 lines
(`docs/code-both.patch`):

```roc
.with_tracked(Code.both(|{ country, duration, .. }| { price_per_month: ... }))
```

The compiler passes the function twice, to a `Code` parameter and to an ordinary
one, and adds a third argument of a type only this is meant to give. That works
without annotations, passes the same tests and is as fast. It is a trick to show
what is missing, not a design: mistakes in the lambda are reported twice, and an
app that wants to can still write the third argument itself. The branch
`types-from-reify-lambda` has the platform for it.

### What the fork would need

1. A parameter that takes one function both as a description and as something to
   call.
2. A way to compare one field of two values with `==`, for a field known from a
   description. Then this would be as fast as a key, and wouldn't depend on
   encoders.
3. Fewer crashes. The fork can also hand over the values a function reads as a
   list (`Code.Bound`). That would replace most of `Reads.roc` with one line, and
   works in small tests. In the platform it crashes the compiler, in some apps in
   `roc check`, in others only with `--opt=speed`.

## Third use: strong handles in a plain `List`

`main` added objects that live as long as a value holds them: `objects.create!`
gives a strong handle (`Slots.Owned`), which holds a `Token`, a block the host
made. When Roc frees the last copy of the block, the host removes the object
(`docs/architecture.md`, "Tokens"). One rule comes with it: keep handles in a
`QtList` or `QtCache`, not in a plain `List`. A row dropped from the start or
the end of a `List` can stay in the list's block of memory ("seamless slice"),
and its object with it. `QtList` and `QtCache` free a removed row at once.

Roc's types can't say this, so on `main` `roc-qt` checks it, and stops
`build`, `run` and `dev` with:

```
roc-qt: Board.items is a List(Owned(...)): keep handles in a QtList or QtCache, where removing frees them at once
```

This is the place in the token and owning work where the platform has to
guess at a type it can't see, so it is the one we moved to `Code.ty_of`. We
looked at three others and left them:

- **The host learning which fields hold tokens.** It doesn't guess: tokens are
  `Token` nodes in the flat list of nodes it copies and frees anyway
  (`qtvalue::copy`, `qtvalue::release`). Knowing the fields would save nothing.
- **QML types for owned objects.** A prop that is an address is already typed
  as its object (`RocTodoItem`) from the types, in both versions; that part was
  only ported (`resolveObjectKinds`).
- **The annotations in `examples/owning-test`** (`ItemSignal`, `Row`) are there
  for Roc's type checker. Describing types doesn't remove them.

### Before and after

On `main` (`host/src/DocsProbe.cpp`, `findHandles`): 46 lines of C++ over the
types the probe cut out of the HTML of `roc docs`, for the objects its regexes
found in `main.roc` and the modules beside it. An app that keeps handles in a
`List` on purpose has a comment in `main.roc`, for the whole app:

```roc
	# Shows why handles belong in a QtList (tests/owning.scm), so roc-qt lets it be:
	# roc-qt: handles in a List on purpose
	plain : List(Row),
```

On this branch (`platform/QtTypes.roc`, `handles_in_lists`): 26 lines of Roc
over `Code.ty_of` of the state, done where `init` describes the object's other
types. The problems join the other mistakes of an object's builders, which stop
the app when it starts (so `roc-qt build`, `run` and `dev` stop as before, and
`bash cli/checks/run.sh` passes unchanged). The exception is said on the object:

```roc
qt_board = QtObject.create(board, "/board")
	.creates(qt_item)
	.allows_handles_in_lists()
```

```roc
match ty {
	Named("Slots.Owned", _, _) => if holder == "" { [] } else { [message] }
	# Their rows are freed when removed: what is in them, as if it were not.
	Named("QtList", args, _) | Named("QtCache", args, _) => args.join_map(...)
	ListOf(item) => inside(item, if holder == "" { "List" } else { holder }, ...)
	Opaque(name, _, args) if name == "Dict" or name == "Set" or name == "Box" => ...
	Record(fields) => ...
	...
}
```

What is better:

- It is the platform's own Roc, next to `QtList` and `Slots`, not a second
  parser of Roc's types in C++.
- It checks every object `init` describes, wherever it is defined: in a
  function, a module, a package. The probe only finds `name = QtObject.create(...)`
  at the top of a file.
- The type is exact. The probe takes any type whose last name part is `Owned` for
  a handle, and stops at a depth of 12 for recursive types; `Code.Ty` has the
  full name and `Recursive` for that.
- The exception is per object and checked by the compiler; a misspelt comment
  is silently not one.
- A plain `roc build` of the app checks it too, and no `roc docs` runs.

### It can be a compile error, but isn't

The fork evaluates top-level constants at compile time, and a `crash` there is
an error of `roc check`. We tried it: with a `crash` in `with_types` and the
registration as a top-level constant,

```roc
board_registration = qt_board.init(QtSingleton(initial))
```

`roc check` on `cli/checks/handles-in-list` says:

```
── ✗ compile time crash ───────────────────────────── main.roc:44:22

This definition crashed during compile-time evaluation.

board_registration = qt_board.init(QtSingleton(initial))
                     ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

The crash happened in the module QtObject (line 1234, column 4), with this
message:

    Board.items is a List(Owned(...)): keep handles in a QtList or QtCache,
    where removing frees them at once; Board.pairs is a List(... Owned(...)
    ...): keep handles in a QtList or QtCache, where removing frees them at once
```

That is what stock Roc can't do at all: a library's rule about the app's types,
reported by the compiler. We didn't keep it, because every app calls `init`
inside `main`, a function. There the same `crash` happens when the app
starts, and a crash ends the dev host, where a problem lets the last good build
run on. A platform that wanted this would ask apps to register their objects at
the top level.

### The weaker points

- **Kinds are not checked.** On `main` the states of kinds (`create_many`)
  are checked too. Here only single objects: describing a kind's state broke
  four apps on the fork. In `subscribe-test` and `owner-test` the state holds
  addresses of other objects, and their signal unions are open until something
  closes them: `type not fixed`. In `todos` and `todos-modules` the compiler
  crashed (`boxy_lowering`, an access violation). None of the examples has
  handles in a kind's state, but an app could.
- **It isn't earlier.** Both versions find the mistake before the window opens;
  neither when the code is written.
- **Names are guessed again elsewhere.** `Code.Ty` gives a type of the
  platform's `Token` and a type `Todo` of `main.roc` the same way, without a
  module, so `QtTypes` has a list of the platform's module names to tell them
  apart (for rows, not for this check).
- **It is the same message.** For an app that follows the rule, nothing changes.

## On a newer `main` (branch `reify-on-main`)

`types-from-reify` was 6 commits on `main` as of `79190ab`. `main` then got 164
more: `QtValue.Node` as a tag union, groups made with `creates`, `Whole` and
`Writable` props, subscriptions, translations, a new package layout, and
tokens with the objects they own. `reify-on-main` is `main` at `4b325a4`
merged into the fork branch: one merge commit, not a rebase, because the 6
commits each touch `QtObject.roc`, which `main` rewrote; a rebase would have
resolved the same files six times against code that no longer exists.

Of the 15 files in conflict, the work was in two places:

- **`main`'s probe had grown.** `DocsProbe.cpp` went from 372 to 511 lines: a
  `QtList` and `QtObject.shown` are lists to QML, an address is an object of
  the kind whose slots it takes, `Whole` and `Writable` props, the parts of the
  props, objects in the app's other modules, and the check for handles below.
  All of it moved to `QtTypes.roc`, which is now 114 lines. The kind of an
  address is matched to an object by its slots in the host
  (`resolveObjectKinds`, 37 lines), as the probe did, because a type doesn't
  say which object an address is for. `DocsProbe` stays deleted: the host gets
  the types with each object from `describe`, so `roc.types.json`, its search
  and its error messages went too.
- **The fork can't describe types inside a lambda** (`cannot reify in a local
  generic function`). `main`'s registrations call themselves from lambdas
  (`invoke!`, `start!`, `restore`), so the types are described once, in `init`,
  `init_with!`, `init!` and `creates`, and the builder carries them.

Three things needed changes because of the fork, not the merge:

- The fork's top-level constants are polymorphic while their type is open
  (see [below](#how-the-fork-did)). `address` now asks for the signal type too,
  or `signals-test`'s subscriptions don't see the object's props.
- `prop-mistakes` has no slots, so nothing fixes their type, and `Code.ty_of`
  says `type not fixed`. The app now writes `Slots.Address([NoSlots], _)`.
- `Code.Ty` names nominal types only. `roc docs` also gave the names of
  aliases, and `device-configurator`'s QML uses one (`traffic`). Its
  `Traffic` is now a nominal type.

## How the fork did

### With the fork's `nightly-reify-2026-12-26-e7d804c` (branch `reify-e7d804c`)

On 2026-12-29, `reify-on-main` with the fork's newer prebuilt nightly (from
`Karakatiza666/roc-reify-nightlies`, on the Roc nightly of 2026-12-26; the
Windows zip's SHA-256 matched the release's):

| | `reify-on-main`, fork of 2026-11-30 | `reify-e7d804c`, fork of 2026-12-26 |
| --- | --- | --- |
| apps that compile | 35 of 35 | 35 of 35 |
| apps that pass `roc test` | 35 | 35 |
| UI tests, dev builds | 189 of 238 | all: 257 in the 42 runs of the full suite, none failing |
| `roc-qt build` | 30 | 34 (prop-mistakes fails by design) |

What it took, all small:

- `Code.Ty`'s `Opaque` is now `Abstract`: two lines in `QtTypes.roc`.
- **The four dev-build crashes are gone** (shaders, media-player, fluent,
  device-configurator), with no change of ours.
- **todos-modules crashed this compiler** (access violation) while it worked
  out a kind's slots from the handler's `match`. Writing out the builder's type
  (`qt : QtObject(TodoItem.State, _, TodoItem.Msg, TodoItem.Signal, _, _)`)
  avoids it; the `match` still has to cover every slot.
- **"Hot reload that starts the state fresh" passes now.** The cause was the
  rule above: `qt_todo_item`, a top-level value with an open type, got one state
  type in `.creates(qt_todo_item)` and another in `qt_todo_item.new(...)`, so a
  field added only in `new` never reached the restoring registration, the old
  snapshot fit, and the state was kept. todos' item now has its state type
  written out, and the test adds the field to both. todos-elm and todos-modules
  pass it as they are.
- The newer nightly warns when a name hides a top-level one, and `roc test`
  then exits with 2, which fails `roc-qt test`: renames in four apps (mostly
  test helpers to `test_*`). Every command still exits with 2 because of the
  same warning inside basic-cli, which the CLI uses; that changes no result.
- todos-elm's `change` needs an annotation: the nightly no longer works out the
  type of an id it compares with `==`.
- Still not done: the states of kinds are not checked for handles. The compiler
  no longer crashes on it, but todos, subscribe-test and owner-test keep
  addresses with open signal types in a kind's state, and `Code.ty_of` says
  `type not fixed`.

### With the fork of 2026-11-30

The fork is one commit on the Roc nightly of 2026-11-30, a week after 0.1.0.

On `reify-on-main`, with the dev builds that `roc-qt ui-test` uses, against
`main` with stock Roc 0.1.0, both run here the same day:

| | `main`, stock Roc | `reify-on-main`, fork |
| --- | --- | --- |
| apps that compile | 35 of 35 | 35 of 35 |
| apps that pass `roc test` | 35 | 35 |
| UI tests that pass, dev builds | 237 of 238 | 189 of 238 |
| the same, the 4 apps that crash in dev builds built with `--opt=speed` | | 234 of 238 |
| `roc-qt build` | 34 (prop-mistakes fails by design) | 30 (also the 4 below) |

- The UI test that fails in both is `data-grid`'s `tests-in-place`: a call
  that changes rows asks Roc for a block of 320 KB, so something is copied.
- **Dev builds of four examples crash**: shaders, media-player, fluent and
  device-configurator, as before (contactlist passes now). All four pass all
  their tests with `--opt=speed`. `roc-qt build` checks the QML with a dev
  build, so it fails for these four.
- **Hot reload that starts the state fresh** fails in `todos`, `todos-modules`
  and `todos-elm`: a new field in a todo's state should make the old snapshot
  not fit, and the state is kept instead. `main`'s own platform with the fork's
  compiler fails the same tests (and one more in `todos-elm`), so it is the
  compiler, not the merge.
- Token and owning tests: token-test 11, tests-reload 2, tests-reload-speed 2,
  tests-slices 2; owning-test 6, 1, 1; the same as `main`.

On `types-from-reify`, of the 19 examples then:

| | |
| --- | --- |
| compile | 19 |
| pass `roc test` | 18. The other, todos, has the same failing `expect` on `main` with stock Roc |
| pass their UI tests | 14 |
| of the other five, pass them in an optimized build | 5 |

- **Dev builds of five examples crash**: shaders, media-player, fluent,
  device-configurator and contactlist. They fail in the same way with `main`'s
  platform and the fork's compiler, and pass with `main`'s platform and stock
  Roc. So it isn't this branch but the code for dev builds. For four of them
  `roc-qt build` fails too, as it checks the QML with a dev build. Three of the
  five worked until their Roc code was tidied up, so any change to an app can
  start or stop this. We didn't find out whether the nightly has the same bug.
- **Messages were no longer checked.** Since that nightly, a top-level constant is
  polymorphic if its type is open. `todos = QtObject.address(Todos)` is one, and
  its message type is open until `todos` is used. So `slots.send!(todos, Typo)`
  compiled, and five apps failed because a message type stayed open. A `where`
  clause on `address` that asks for something of the message type fixes both.
  This comes from Roc, not the fork, so `main` will need it with the next
  version of Roc.
- **The same for groups only works in part.** Asking it of a group's state too
  makes the todos app mix up strings in dev builds. So with the fork, the state
  given to `slots.create!` is not checked.
- **files and terminal-workspace crashed the compiler** until their model got the
  type that was there as a comment. Stock Roc 0.1.0 also crashes on some open
  types.
- **One input hangs the compiler.** `roc check` on the files example without its
  `CloseOther` slot, the last one, and with the inferred message types described
  above, was still running after 21 hours.
- **http** needed number types in one test, for the same reason as the messages.

Stock Roc rejects `line = |value| model.history.map(value)` in a lambda for a
method with a `where` clause (the end of `TODO.md`). The fork
gives the same wrong error. In a smaller form that 0.1.0 accepts, the fork exits
with code 3 and no message.

## What we don't need

The fork is about `Code(f)`: describing function *bodies* to a library. For the
first feature, the one that matters, we need only its description of *types*. Two
smaller changes would cover much of that:

1. **Let `ParseTagUnionSpec` list its tags**, as `FieldNames.iter` already does
   for record fields. A format could then probably learn payload types by
   parsing, as it can for a tag it knows. That should cover messages, signals
   and rows, but not the name `Todo`. We haven't tried it.
2. **`Code.ty_of` and `Code.Proxy` alone**, without `Code(f)`. That covers all four.

We would be happy with either. The second argument does need function bodies.
By itself it would not be enough to ask for those.

## The case against

- **Names become an interface.** Renaming a tag changes the QML method. That is
  what we want here, and the linter reports the QML to fix, but a library could
  do it where the author doesn't expect it.
- **It can be overused.** Reflection invites libraries whose behaviour depends on
  type structure in ways a reader can't see. `with_tracked` goes further: when it
  calculates depends on the body of a function, and of those it calls. Adding
  `Str.inspect(model)` to a helper makes it calculate for every message, and
  nothing says so.
- **Private types must stay private.** The fork describes an opaque type by name
  only, without its contents. We would want that kept.
- **There is a workaround.** Version 1 exists and works. Our argument is that the
  information already is in the compiler, and that scraping its documentation is
  a poor way to get it.

## Would others use it?

The same question, "what are the types the app gave me?", comes up for an HTTP
platform writing an OpenAPI description, or generating a client for a Roc server.
We haven't built either. Routes are usually values rather than types, so types
would be only part of the answer there.

## Reproducing this

- Stock version: `main`. `roc cli/roc-qt.roc -- dev examples/todos` runs it; the
  reader is `host/src/DocsProbe.cpp`.
- Fork version: branch `reify-on-main` (the older platform: `types-from-reify`),
  `platform/QtTypes.roc` and `platform/Reads.roc`. The glue header is made with
  the fork's `src\glue\src\CGlue.roc` (`ROC_QT_GLUE_SPEC`). Compiler: `Karakatiza666/roc`, branch `reify`, commit
  `f472cc13f0`, built from source with Zig 0.17.1 (`zig build build-release`, 40
  minutes here). On Windows without Developer Mode, Zig can't unpack the zstd
  dependency because of two symlinks in its tests; we fetched the same commit
  with git. With that `roc` first on `PATH`, the same `roc-qt` commands work.
- Machine: Windows 11 x64, stock Roc 0.1.0.

[fork]: https://github.com/Karakatiza666/roc/tree/reify
[issue]: https://github.com/roc-lang/roc/issues/11594
