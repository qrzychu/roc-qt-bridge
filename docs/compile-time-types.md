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

**Status:** `main` is the stock version, the branch `types-from-reify` the fork
version (from `main` as of `79190ab`). Both have the same 19 example apps on Windows.
With the fork, all 19 compile and pass their UI tests, but 5 of them only in an
optimized build;
[How the fork did](#how-the-fork-did) has the rest.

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
| Where it runs | a separate tool | the platform |
| Works with plain `roc build` | no | yes |
| Objects in other modules | not found | found |
| Can disagree with the running code | yes | no |
| Extra file to ship | yes | no |
| Extra compiler run per build | `roc docs`, about 0.3 s | none |
| Depends on | HTML meant for people | a language API |
| Needed by app authors | stock Roc | the fork |

The counts leave out blank lines, comments, tests and the generated header.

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

## How the fork did

The fork is one commit on the Roc nightly of 2026-11-30, a week after 0.1.0. Of
the 19 examples, with the dev builds that `roc-qt ui-test` uses:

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
- Fork version: branch `types-from-reify`, `platform/QtTypes.roc` and
  `platform/Reads.roc`. Compiler: `Karakatiza666/roc`, branch `reify`, commit
  `f472cc13f0`, built from source with Zig 0.17.1 (`zig build build-release`, 40
  minutes here). On Windows without Developer Mode, Zig can't unpack the zstd
  dependency because of two symlinks in its tests; we fetched the same commit
  with git. With that `roc` first on `PATH`, the same `roc-qt` commands work.
- Machine: Windows 11 x64, stock Roc 0.1.0.

[fork]: https://github.com/Karakatiza666/roc/tree/reify
[issue]: https://github.com/roc-lang/roc/issues/11594
