# What a Qt platform would gain from compile-time type info

For the Roc maintainers. roc-qt is a platform for Qt Quick (QML) apps. This page
compares the same feature built twice: on stock Roc 0.1.0, and with `Code.ty_of`
from the [`reify` fork][fork], written as if that were part of Roc.

[Issue #11594][issue] asks for something "compelling and currently impossible".
Here is our candidate:

> **A platform can't find out which tags are in a union the app defined.**

So it can't give QML a method per message, and QML, its editor and its linter
can't know which messages exist.

**Status:** both versions are built and tested on Windows (branches
`types-from-docs` and `types-from-reify`). They run the same app, file for file,
and for an earlier version of it we compared the generated QML types: identical.

## The feature

The app handles its messages as tags, as any Elm-style Roc app would. It doesn't
even have to declare the union; Roc infers it:

```roc
Todo := { todo_id : U64, title : Str, details : Str, done : Bool }

update = |model, slot|
	match slot {
		SetDraft(text) => ...
		Add => ...
		Toggle(id) => ...
		Remove(id) => ...
	}
```

We want to use them from QML like this, with completion and lint errors:

```qml
required property todo modelData
onClicked: Todos.toggle(row.modelData.todo_id)
```

Without the tag names, the best a platform can offer is a string, and a typo in
it is only found when someone clicks the button:

```qml
onClicked: Todos.send("Togle", row.modelData.todo_id)
```

With them, `Todos.togle(...)` fails `roc-qt build`:

```
TodoRow.qml:16:26: Member "togle" not found on type "RocTodos" [missing-property]
        onClicked: Todos.togle(row.modelData.todo_id)
                         ^^^^^
Info: Did you mean "toggle"?
```

The platform needs four things it can't get from inside Roc today:

| Needed | Stock Roc 0.1.0, inside the platform |
| --- | --- |
| Tags and payload types of the message union | No. `ParseTagUnionSpec.parse` takes a tag name; nothing lists them |
| The same for the signal union | No. The app has to pass one example value per tag |
| Row fields of a list that starts empty | Only with an example value. `FieldNames.iter` could probably help |
| The name `Todo` | No |

Examples are not a real answer for unions. Nothing tells the author that one is
missing, so the list silently falls behind the type.

## Version 1: stock Roc

`roc docs` is the only command we found that prints inferred types. So our tool:

1. Finds each `name = QtObject.create(Tag, ...)` in `main.roc` with a regex.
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
init = |builder, QtSingleton(initial)| {
	slots_proxy : Code.Proxy(msg)
	slots_proxy = Code.proxy()
	# ... the same for the signals, the props and the messages to other objects

	types = QtTypes.describe(builder.object, { slots: Code.ty_of(slots_proxy), ... })
	QtObject.registration({ ..builder, types }, initial)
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

The app doesn't change. There is no second compiler run, no file to ship, and
nothing to go out of date: the description is part of the program it describes.

It compiled the first time, and we hit no compiler bugs. One thing to know:
`ty_of` needs the whole type to be fixed. An object that never sends messages
leaves that type open, which is the error `type not fixed`. We solved it by
always including one unused tag, `[NoObject, ..objs]`.

## Side by side

The C++ that turns a description into QML methods and types is the same in both
versions and isn't counted.

| | Stock Roc | With `Code.ty_of` |
| --- | --- | --- |
| Code that gets the types | 354 lines of C++, plus hooks in the CLI and dev host | 51 lines of Roc, plus 31 to pass them to the host |
| Whole difference between the branches | | 314 fewer lines |
| Where it runs | a separate tool | the platform |
| Works with plain `roc build` | no | yes |
| Objects in other modules | not found | found |
| Can disagree with the running code | yes | no |
| Extra file to ship | yes | no |
| Extra compiler run per build | `roc docs`, about 0.3 s | none |
| Depends on | HTML meant for people | a language API |
| Needed by app authors | stock Roc | the fork |

Compile times for the todos example, uncached, three runs each, with each
version's own compiler:

| | Stock Roc | Fork |
| --- | --- | --- |
| `roc check` | 173-181 ms | 216-224 ms |
| `roc build --opt=speed` | 5.0-5.1 s | 5.1-5.2 s |

The line counts leave out blank lines and comments, except for the difference
between the branches, which leaves out the generated header. An object in its own
module needs an annotation for the objects it sends messages to, because Roc
settles a module's types before the app joins them.

Neither version makes QML check argument *types*: `qmllint` in Qt 6.8 doesn't
flag `Todos.toggle("abc")`. Roc's parser rejects that message at runtime.

## What we don't need

The fork is about `Code(f)`: describing function *bodies* to a library. We need
only its description of *types*. Two smaller changes would cover much of this:

1. **Let `ParseTagUnionSpec` list its tags**, as `FieldNames.iter` already does
   for record fields. A format could then probably learn payload types by
   parsing, as it can for a tag it knows. That should cover messages, signals
   and rows, but not the name `Todo`. We haven't tried it.
2. **`Code.ty_of` and `Code.Proxy` alone**, without `Code(f)`. That covers all four.

We would be happy with either.

## The case against

- **Names become an interface.** Renaming a tag changes the QML method. That is
  what we want here, and the linter reports the QML to fix, but a library could
  do it where the author doesn't expect it.
- **It can be overused.** Reflection invites libraries whose behaviour depends on
  type structure in ways a reader can't see. A description that is read-only
  limits that: the fork can't generate code or declare types.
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

- Stock version: branch `types-from-docs`. `roc cli/roc-qt.roc -- dev examples/todos`
  runs it; the reader is `host/src/DocsProbe.cpp`.
- Fork version: branch `types-from-reify`, `platform/QtTypes.roc`. Compiler:
  `Karakatiza666/roc`, branch `reify`, commit `f472cc13f0`, built from source with
  Zig 0.17.1 (`zig build build-release`, 40 minutes here). On Windows without
  Developer Mode, Zig can't unpack the zstd dependency because of two symlinks in
  its tests; we fetched the same commit with git. With that `roc` first on `PATH`,
  the same `roc-qt` command runs the app.
- Machine: Windows 11 x64, stock Roc 0.1.0.

[fork]: https://github.com/Karakatiza666/roc/tree/reify
[issue]: https://github.com/roc-lang/roc/issues/11594
