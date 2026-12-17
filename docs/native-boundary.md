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
| Roc → Qt, per call | **only the changed fields** | `Field(index)` + value. Roc diffs the projected props itself (`QtValue.changed_fields`) |
| Roc → Qt, lists | **only the changed rows** | splices: the first row, how many rows go, and the new rows. Roc finds them (`QtValue.splices`); `RocListModel` converts just those rows. Views get `dataChanged`/insert/remove, not a reset |
| Roc → Qt, groups | **only the changed object** | its id, and its changed fields as above; or that it was created or removed |
| Roc → Qt, signals | the slot's signals | tags, emitted as real Qt signals with typed arity |
| Qt → Roc, per call | the message | `QJSValue` walked **directly** into nodes: no `QVariant` detour, no JSON |

There is no JSON or other text format on any path; `QtValue.render` exists
only for tests and logs. Nodes are a flat pre-order list of
`{ kind : U8, int : I64, text : Str }` (floats are stored as their F64 bits),
and the host reads them from Roc's memory with no copy. Strings stay Roc
strings until a Qt value needs them. Small strings are inline, so they don't
allocate.

## What QML sees is native Qt

- **Typed properties.** `Counter.count` is a `qlonglong` property with a
  `countChanged()` NOTIFY, and `Counter.dirty` is a `bool`. QML bindings,
  the type checks in `qmllint`/the QML compiler, and property-change
  notifications all behave as for a C++ `Q_PROPERTY`.
- **Real signals.** `with_signals([Saved({ count: 0 })])` creates a
  `saved(QVariant payload)` signal on the metaobject. `onSaved` handlers and
  `Connections` work as usual, and nothing dispatches on strings.
- **Real models.** A `List` prop is a `QAbstractListModel`. Record fields
  become roles (`model.title`). Delegates survive updates.
- **Slots are calls.** `Counter.send("Update", "Inc")` is a method call on the
  QObject with no JS helper layer. Roc's parser validates the message against
  the slot union. Unknown tags or payloads become typed `BadMessage` errors
  in Roc, so they are never silently ignored.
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
   already writes `qmltypes` for props, signals and `send`. Signals declared
   with examples give names and arity, but payloads are `QVariant`. It could
   also use the encoded examples (see `with_signals`), so QML tooling would
   know the payload shapes too.
2. **Per-app glue for zero-copy props.** Glue output is per *platform*,
   which is the root of the limit above. A custom glue spec run against an
   *app* (each app's props record as a concrete type) could generate C++
   structs that read the projected props record straight out of Roc memory,
   with typed getters and no nodes. Roc would have to return the props as a
   concrete type, which needs one generated platform per app (Roc's
   "platform per app" pattern) or compiler support. This is the step from
   "minimal serialization" to "none".
3. **Keyed list diffs.** Rows are matched by position and content. A row that
   moves is removed and inserted, so its delegate is made again. An optional key
   field (`id`) would let moves become `beginMoveRows` and keep delegate state
   across reorders.
4. **Batching.** Several `trigger!`ed messages could be applied before one
   notification pass.

What can't be removed: Roc values are immutable and refcounted, while Qt
properties are mutable and change-notified. Something must turn "new value"
into "these properties changed". Here that is the Roc-side diff, the
cheapest place for it, because Roc has both versions in hand.
