# The native boundary: how native can Roc ↔ QML get?

Short answer: what crosses the boundary is tightly limited (only changed
props, row-level list updates, no text formats). The values themselves still
cross in a small platform-defined node format. They can't be Roc's own
memory, because a platform can't see an app's types. The rest of this page
explains why, what was done about it, and what could go further.

## The limit: a platform can't see the app's types

The platform's `provides` are written in terms of the platform's types. An app
type that flows through the platform, like `CounterModel` or
`{ count, dirty }`, is a type variable on the platform side. `roc glue`
generates C for the platform's types, so the host never learns the layout of
the app's records. In the generated header, the entity is
`RocErasedCallable`s plus node lists. There is nothing the host could
`reinterpret_cast` a `Counter` into.

Roc also has no runtime reflection. You can't ask a value for its fields or a
tag union for its tags.

What Roc does have is **derived encoders and parsers**: `encoder_for` /
`parser_for`, generated per type at compile time. They are compile-time
reflection. The platform defines one format, `QtValue.Format`. The compiler
derives, for every app type, a function that walks the value and emits
platform-typed nodes, and one that parses nodes back. That is the whole
"serialization", and it is the minimal form it can take without the compiler
knowing about Qt.

## What crosses, and how little

| Direction | What | Form |
| --- | --- | --- |
| Roc → Qt, startup | each object's props | one node list, read in place |
| Roc → Qt, per call | **only the changed fields** | `PropAt(index)` + value. Roc diffs the projected props itself (`QtValue.changed_fields`) |
| Roc → Qt, lists | **only the changed rows** | splices: the first row, how many rows go, and the new rows. Roc finds them (`QtValue.splices`), or, for a `QtList` and a view of a `QtCache`, the list writes down its own changes, with moves; `RocListModel` keeps just those rows as bytes and converts them when QML reads them. Views get `dataChanged`/insert/remove/move, not a reset |
| Roc → Qt, groups | **only the changed object** | its id, and its changed fields as above; or that it was created or removed |
| Roc → Qt, signals | the slot's signals | tags, emitted as real Qt signals with typed arity |
| Qt → Roc, per call | the message | `QJSValue` walked **directly** into nodes: no `QVariant` detour, no JSON |

There is no JSON or other text format on any path; `QtValue.render` exists
only for tests and logs. Nodes are a flat pre-order list of a tag union,
`QtValue.Node`: `Int(I64)`, `Str(Str)`, `Tag(Str, U64)`, `Bytes(List(U8))` and so
on, each with only the payload it needs (floats are stored as their F64 bits),
40 bytes in C. The host reads them from Roc's memory with no copy. Strings stay Roc
strings until a Qt value needs them. Small strings are inline, so they don't
allocate. Raw data is one node however long it is: a `QtBytes` is a `Bytes` node
and a `QtWords` (ARGB32 pixels, say) a `Words` node, whose list the host can read
where it is (`qtvalue::rawBytes`). For QML it copies the bytes into a `QByteArray`
(an `ArrayBuffer`); a view that draws the pixels needn't. A `QtDateTime` is a
`DateTime` node, a `QDateTime` for Qt and a `Date` in QML.

## What QML sees is native Qt

- **Typed properties.** `Counter.count` is a `qlonglong` property with a
  `countChanged()` NOTIFY, and `Counter.dirty` is a `bool`. QML bindings,
  the type checks in `qmllint`/the QML compiler, and property-change
  notifications all behave as for a C++ `Q_PROPERTY`.
- **Real signals.** The signal tag `Saved({ count : U64 })` creates a
  `saved(QVariant payload)` signal on the metaobject. `onSaved` handlers and
  `Connections` work as usual, and nothing dispatches on strings.
- **Real models.** A `List` prop is a `QAbstractListModel`. Record fields
  become roles (`model.title`). Delegates survive updates.
- **Slots are calls.** `Counter.send("Update", "Inc")` is a method call on the
  QObject with no JS helper layer. Roc's parser validates the message against
  the slot union. Unknown tags or payloads are logged by the platform
  (`bad message ...`, or what the object's `on_bad_message` does), so they are
  never silently ignored.
- **Writable properties.** Props with a setter slot (`SetDraft`) get a WRITE
  accessor. `Todos.draft = text` (or a `Binding` to it) runs the slot
  `SetDraft(text)` before the assignment returns. Qt 6's `QBindable` isn't
  needed: QML bindings work through the NOTIFY signals, and Roc stays the
  only source of the value.

## Measured cost

One counter click is one `qt_metacall`, a few nodes built, and one Roc call.
Roc's work is one parse, the slot, one projection, a diff of two small node
lists, and the change list. The host then sets one property and emits one
signal. Nothing is proportional to the size of the state except the
projection and diff of the *public* props. Hidden state (`unsaved`) costs
nothing on the Qt side.

## Going further

In order of payoff:

1. **Typed signal payloads and slot helpers via codegen.** `roc-qt types`
   already writes `qmltypes` for props, signals and `send`. The signals' names
   and arity come from the Roc types, but payloads are `QVariant`. It could
   also use the payload types, so QML tooling would know their shapes too.
2. **Per-app glue for zero-copy props.** Glue output is per *platform*,
   which is the root of the limit above. A custom glue spec run against an
   *app* (each app's props record as a concrete type) could generate C++
   structs that read the projected props record straight out of Roc memory,
   with typed getters and no nodes. Roc would have to return the props as a
   concrete type, which needs one generated platform per app (Roc's
   "platform per app" pattern) or compiler support. This is the step from
   "minimal serialization" to "none".
3. **Keyed diffs for plain lists.** A `QtList` (`move`) and a view of a `QtCache` (rows by key)
   already send a move as `beginMoveRows`, so the delegate stays. A plain `List` prop still matches
   rows by position and content: a row that moves far is removed and inserted, so its delegate is
   made again.
4. **Batching.** Several messages an object sends itself could be applied before one
   notification pass.

What can't be removed: Roc values are immutable and refcounted, while Qt
properties are mutable and change-notified. Something must turn "new value"
into "these properties changed". Here that is the Roc-side diff, the
cheapest place for it, because Roc has both versions in hand.
