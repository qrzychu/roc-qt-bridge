# Architecture

```
 QML  ── Counter.count / Counter.send("Update", "Inc") / onSaved(payload) ──┐
                                                                           │
 C++ host (host.lib, Qt)                                                   │
   RocObject      QObject whose props and signals are made at run time, one per Roc object
   RocGroup       the objects of a kind (`create_many`), as a list model; the QML type of a
                  kind QML makes objects of too (`creatable_in_qml`)
   TypeInfo,      the app's Roc types (build/roc.types.json): slot methods, signals, row
   RowType        types, the shape of an empty group; DocsProbe reads them with `roc docs`
   RocListModel   QAbstractListModel per List prop; takes the rows that changed or moved,
                  and makes Qt values of the rows QML reads
   Host           objects ↔ entity index, invoke, post queue, reload
   QtValue        nodes ↔ Qt values (in place, no JSON)
   runtime.cpp    roc_alloc & co, hosted functions (Host.post!, SQLite, ...)
                                                                           │
 Roc platform (platform/*.roc)                                             │
   main.roc       provides init/describe/invoke/snapshot/restore/drop      │
   QApp, Entity   type-erases each QtObject into an Entity                 │
   QtObject       builder: state, props projection, slots, signals, errors │
   QtValue        the value format + derived encoder/parser                │
   QtList         a list that writes down its changes, for long lists      │
   QtCache        rows by key that write down their changes, and views     │
                  of them: filtered, sorted, maybe in pages                 │
                                                                           │
 Roc app (examples/*/main.roc) ────────────────────────────────────────────┘
```

## Startup

1. `roc_qt_init` runs the app's `main`, which builds the `QApp`: the objects it registers, then the
   kinds of objects they make (`.creates`), without objects. It returns a
   box with the entities and the QML path.
   Then `roc_qt_start` runs the functions given to `QtObject.init_with!` (they make the first
   state, with its objects) and `QtObject.init!` (they start services), once, in the order of the
   registrations; their states are the ones QML sees first. An `init_with!` function gets `me` and
   `objects`, which make objects, but no `outbox` to send with (handlers get all three), so
   it starts nothing that would happen again on a hot reload. An `init_with!` object has no state
   before that. Not after a hot reload, whose states come from the snapshots (see
   [hot reload](hot-reload.md) for new fields and a fresh state). The types-only run
   (`roc-qt types`) runs only the `init_with!` functions: the objects they ask for are never made,
   as it has no event loop to make them in.
2. `roc_qt_describe` lists each object's name, URI, whether it is a group, its initial props
   (as nodes) and its writable props.
3. The host reads the app's Roc types (`roc.types.json`, next to the exe or in the app's `build`
   folder; `roc-qt` writes it with `roc docs`, see `host/src/DocsProbe.h`). The signals, the
   row types of list props, the slot methods, the props of `with_setters_for` (marked
   `Writable` in the type) and the shape of a group without objects come from
   there, so an object without types is an error.
   So are two mistakes the compiler can't see: a prop that two builders define (the types say
   which part of the props each prop is in, `roc_qt_describe` which builder made each part) and
   `with_public_props` after a builder that adds props (Roc notes it as
   the builder is made). Noted the same way: `.creates` before the object's own `handle_errors`
   or `recover`, which set the type of the errors that are left and so can't keep the kinds.
   All of these stop the start (`Host::addTypes`); after a hot reload they are logged.
4. The host builds a `RocObject` per object (a `RocGroup` per group). Its metaobject is built at
   runtime with `QMetaObjectBuilder`. Each becomes a singleton type of the QML module `Roc`
   under its name (`qmlRegisterSingletonType`), and the app's `qmldir` has `import Roc`. The
   host also sets it as a context property, for QML in a folder whose `qmldir` doesn't import
   `Roc` (slower: QML looks that up by name each time). Then it loads the QML.

## A call from QML

`Counter.send("Update", "Inc")`

1. `RocObject::qt_metacall` turns the JS values straight into QtValue nodes:
   `Tag("Update", 1), Str("Inc")`. The overload is picked by argument count.
2. `Host::invoke` → `roc_qt_invoke(app, index, nodes)`.
3. In Roc, `Entity.invoke!` parses the nodes into the slot union and runs the
   slot. Effects run here: SQLite, logging, `outbox.send!`, which is queued
   and never re-enter Roc. Then the effects of `with_effects`, with the state before and after the
   slot, and after an error the slot's error handlers instead. A message that
   doesn't parse never reaches the slot: the object's `on_bad_message!` gets
   it as text (by default it logs `bad message <text>`), and the state stays.
4. Roc re-projects the props and diffs them against the old props
   (`QtValue.changed_fields`). It returns the new app box, only the changed
   fields as `PropAt(index)` + value, and the signals as tags. Of a list it
   returns only the rows that changed, as splices: "from row 7 on, 1 row goes
   and these 2 come". Of a kind (`create_many`) it returns only the object
   that changed, was created or was removed.
   Of an object with `with_subscriptions`, Roc also works out what it listens to again, when its key changed,
   and returns the list. If the host said the object has listeners, Roc returns its `Changed(props)` too, when
   the props changed.
5. The host stores each changed value. The rows of a list go to its model,
   which emits `dataChanged`, `rowsInserted` or `rowsRemoved` for just
   them, so the other delegates and the view's position stay. The host then
   emits `<field>Changed()` and the signals, in order.
   It keeps who listens to whom (`Host::listen`). To the listeners of the object it posts `~heard` with the
   object and the `Changed`, then one for each signal; the listener's Roc side maps them to its slots
   (`address.on`, `on_signal`) and queues those. A new subscription gets the current `Changed` at once (the
   host asks the object with `~changed`), and the listeners of an object that goes get `~gone`.

The model does not make Qt values of the rows it gets. It copies each row out
of the nodes into a few bytes of its own (`qtvalue::Packer`: the values
without the field names, texts as UTF-8) and converts when QML asks: one field
for a role, straight from the bytes; the whole row for `modelData`, `get(i)`
and `values`, once, kept until the row changes. A view asks for the rows it
shows, so when all 10,000 rows of a list change, about 20 become Qt values.
The bytes point nowhere, so they need nothing at a hot reload.

Roc compares the rows after encoding them (`with_public_props`,
`with_computed`), which takes time for every row of the list, or before, with
`==` on the rows of the state (`with_rows`), and then encodes only the rows
that changed. See [performance.md](performance.md).

### A `QtList` in the props

A `QtList` (`platform/QtList.roc`) is the rows, a version number, and the last changes made to
it: set, insert, remove, move or replace, each with the row it was about. Its functions are
pure; each returns the list with one more change and the next version.

The props are encoded in a format that makes such a list two nodes, whatever its length: its
version, and a stamp worked out from all its changes so far. That is all the platform keeps of
it, so step 4 compares two nodes for the list. Only when they differ are the props encoded once
more, in a format that carries the old version and stamp. The list then writes its changes
since that version, in the form the host takes:

    PropAt(index), Splice(row), Int(1), ListStart, the row, End      a row was set
    PropAt(index), Splice(row), Int(0), ListStart, the row, End      a row was inserted
    PropAt(index), Splice(row), Int(1), ListStart, End               a row was removed
    PropAt(index), Move(row), Int(the row it becomes)                a row was moved

`Move` is the one new node for the host, which answers it with `beginMoveRows`. A row
is sent as it is now, also for a change made before the last one. The list sends all its rows
instead, as a plain list, when the host's version is not among the versions it remembers: after
more changes than its threshold (64 unless set), after `replace`, or when the stamp says the
list in the state is not a later version of the one that was sent (an undo, or a new list).

What this is for:

- **Nothing in a call grows with the list.** No row is encoded or compared unless it changed.
- **The platform doesn't hold the list while the handler runs.** A part of the props that
  keeps the old list to compare with (`with_rows`, `with_computed`) is a second holder, and
  Roc then copies the list at the first change. With only a version kept, the handler has the
  one reference, and `List.set` writes into the list where it is.
- **An error needs no undo.** If a handler fails and the object keeps its old state, that
  state has the version that was sent last, so nothing is sent. The host was never told about
  the changes that were thrown away.

The whole list still travels at the start and after a hot reload, as for any list prop. The
snapshot for a hot reload has the rows and the threshold, not the changes.

Writing a writable prop (`Todos.draft = text`) takes the same path. The
WriteProperty metacall builds `Tag("SetDraft", 1), Str(text)` and calls
`Host::invoke`. If the prop then differs from the written value (Roc rejected
or changed it), `applyChanges` emits `draftChanged()` as well. QML still
shows what it wrote, and the bindings have to read Roc's value again.

A prop of `with_setters_for` has no slot: its write is `Tag("=baud", 1)` and the value, a
name no slot can have. `QtObject.call!` sees it before the slots: the setter encodes its record,
puts the value in the field (`QtValue.with_field`) and parses the record back, so a value of
the wrong type fails to parse and goes to `on_bad_message`.

A `QtList` that is not a prop itself (inside a record, a tuple or a list, or in what
`with_computed` made) is sent with all its rows at every change. It marks the list node it is
sent as, and the host warns once for the prop when the object is made.

### Objects in the props

An address (`Slots.Address`) is an `Object` node: the object's name, or its kind's, and its id
(-1 for an object of its own). A prop that is one, or `None`/`Some` of one, is a `QObject *`
Q_PROPERTY. The `RocObject` keeps the name and id, and finds the object when QML reads the
prop (`Host::objectFor`: the object, or the group's object with that id), so it is null for
`None` and while the object isn't there. When an object of a group comes or goes, the props
that name it emit their NOTIFY signal (`RocObject::objectChanged`). A list of addresses
(`QtObject.shown`, a view, a plain list) is a list model whose `modelData` is the object; a
record row with an address has the object as that field's role. Such a row is made again each
time QML asks for it, not kept, since the object may be gone. `roc docs` names the kind of an
address by its slot union, so `roc.qmltypes` types the prop (`RocTodoItem`).

The other way, a `RocObject` in what QML sends is the same `Object` node, which parses as the
address.

`objects.create!` posts `Create`, and the host makes the object right after the call that asked
for it, before that call's changes go to QML (`Host::makeObjects`). So a prop or a row that
names a new object finds it.

### A view of a `QtCache`

A `QtCache` (`platform/QtCache.roc`) is rows by key, in no order: a list of slots, each with a
key and a row or free, a `Dict` from key to slot, and the last changes, each with the slot and
the row from before. A row keeps its slot while it is in the cache. Like a `QtList` it has a
version and a stamp, and its functions are pure.

QML never gets the cache. `QtObject.with_view` takes a `QtView` (`platform/QtView.roc`), defined
once by the app: for each step a function from the state to the step's key, and the step. At each
call it gives a `QtCache.View` for the state: the cache, a filter, what to sort by, a direction,
maybe a page, and a function that makes a row what QML sees. That is a description, made anew at
every call, and costs nothing until it is used. What the view has worked out lives in its part of the props:

    shown     the slots of the rows that pass the filter, in the view's order
    number,   the version and stamp of the cache that is for
    stamp
    on        the keys of the filters and of the order, as the view's functions gave them
    first,    the rows of the page QML has, counted in the order QML shows them
    stop,
    reversed

For 100,000 rows that pass, `shown` is 800 KB. The part holds no row and not the cache, so the
handler still has the only reference to the cache.

At a call the part's `next` makes the description for the new state and follows it:

1. `on` is another value, or the cache can't say what happened since `number` (more changes
   than its threshold, `clear`, another cache): filter and sort all rows, and send the whole page.
2. Otherwise read the changes since `number`. Several to one slot count once, with the row from
   before the first. For each slot: was the old row in the view, is the new one? Its old place
   is found by halving with the old row, its new place with the new row, and the slots between
   shift in one go (`List.copy_range_within`). Slots that changed but were not gone into yet
   are compared by their old rows, so the order holds at every step.
3. Each of those is a row that goes, comes, moves or changes at a place of all rows. For the
   page that becomes: the row at a place of the page changes (`Splice`, one row for one), a row
   comes in and the last one drops out, a row goes and the next one comes in at the end, or a
   row moves (`Move`). The host gets them as it gets a `QtList`'s, so `RocListModel` needed no
   change.
4. If the page, its size or the direction is another one, or the page asked for is past the end
   now, the whole page is sent instead: a list, of which the model keeps the rows that are the
   same in front and at the end.

The direction is not in `shown`: a view that shows last to first reads it from the end. So
turning the order around sends a page and sorts nothing.

**The order is changed where it is.** A part is a record of functions that captured what it
remembers. `Part.advance` takes each part out of the list of parts, keeps only its `next`, and
calls that: the function dies at its call, and Roc hands it what it captured unshared. With
the part still in the list during its call, each call copies `shown`, and
`examples/data-grid/tests-in-place` fails ("the largest block Roc asked for had 120024 bytes",
for 10,000 rows). The part's `nodes` (for the start and a hot reload) doesn't capture `shown`
either; it works the view out from all rows.

## Ownership

- Roc and the host share one allocator: the host's `roc_alloc` uses
  `_aligned_malloc` (token blocks come from a range of its own: see Tokens). This
  matters for hot reload, where values outlive the code that made them.
- Provided functions consume their arguments. The host increfs the app box
  before `describe` and `snapshot`, and takes the new box from `invoke` and
  `restore`.
- Hosted functions own their arguments. `Host.post!` keeps the message list
  as is and hands it back to Roc later.
- The host reads Roc strings, node lists and the lists of `Bytes` and `Words` nodes
  in place. It copies only into Qt values, into the bytes a list model keeps of each
  row, and into `OwnedNode` snapshots across a reload (`qtvalue::copy` and `toRoc`,
  which own the strings and lists they copy).

### Tokens

A `Token` (`platform/Token.roc`, EXPERIMENT) is a value the host hears the end of: a
strong handle (`Slots.Owned`, from `Objects.create!`) holds one, and when Roc frees
the last copy the host removes the object. In nodes it is `Token(id, block)`.

- The block is a `List(U8)` of one element that the host makes (`roc::tokens::mint`,
  behind `Host.token!`). `[]` is no block: a token that came from QML as a number,
  which holds nothing. `Token`'s `is_eq` and `to_hash` look at the id only.
- The host makes the blocks in an address range of its own, the slab (`runtime.cpp`):
  one range reserved at start (4M slots of 32 bytes, committed 64 KB at a time), each
  slot Roc's refcount word, the element, and the kind and id it stands for.
  `roc_dealloc` asks `ptr - begin < size` before anything else; a hit gives the slot
  back and counts the id down, under a lock. Any other free goes to `_aligned_free`
  with no lock and no lookup. A `roc_realloc` of a block (nothing in `Token` makes Roc
  do it) moves it to the heap, logs a critical message, and counts as the block's free.
- A block may be freed on any thread: a worker of `Files`, `Devices` or the clipboard
  that drops a message does it on its own. The lock covers the free list and the
  counts; the flush is queued to the GUI thread. The host's refcounts are not atomic,
  so, as with any Roc value, one block must not be dropped on two threads at once.
- The Measure button of `examples/token-test` runs the host's checks:
  `roc::tokens::checkRealloc` and `roc::tokens::checkThreads` (four threads make and
  free 80 000 blocks, half of them on a thread other than the one that made them),
  and shows what a free costs.
- An id is gone when its last block and its last pin are; the host finds out after the
  call that freed them (`roc::tokens::flush`, queued, and at the end of `Host::invoke`),
  and calls the group with `Remove(id)` (`onGone`).
- Where the host copies nodes out of Roc's memory (`qtvalue::copy`: hot reload,
  waiting messages, a message to one of a group), a block becomes a `Pin`, which counts
  like a block; `toRoc` mints a new block for it. A list in a `Token` node that is not
  in the slab is no token's block and is copied as bytes.
- `qtvalue::release` must drop a `Token` node's list like any other: a missing case
  leaks the block, and the object then never goes, without an error. The UI steps
  `expect-token-counts`, `expect-tokens` and `expect-tokens-gone` (in
  `examples/token-test/tests` and `examples/owning-test/tests`) catch that.

### Background work, and messages to objects that are gone

- A service's work (`Service.start!`: `Http.start!`, `Telemetry.watch!`, ...) and
  a background SQLite query belong to the object whose handler starts them, and
  so do their ids: two objects of a kind can both start `1`. The host knows that
  object while Roc runs (`Host::caller`, `name#id` for an object of a kind) and
  keys the work by it and the id (`Services`, `sqlite::start`). `tell!` and
  `stop!` reach the calling object's work. At the start of the app no handler
  runs, and the work is the object's that the answers go to.
- When an object of a kind goes, `Host::forget` stops the work it started and
  the work that answers it. Answers already on their way are dropped by the
  `wanted` check of `Host::post`.
- A message that still reaches an object of a kind that is gone (an
  `outbox.send!` to an address kept after its object went) is `Undelivered` in
  the app's global error handler (`QApp.handle_errors`, which must match it);
  without a handler `QApp.run` logs it (`QApp.log_undelivered!`). It travels
  beside the object's errors (`undelivered` in a call's result), not among them,
  so an object's own `recover` and `handle_errors` never see it.
- owning-test's tests check all three; without the fix the first two fail.

### Objects QML makes

A kind with `creatable_in_qml` (`examples/qml-made`) is a QML type QML can make objects of,
`Counter { key: "apples"; step: 2 }`. `ObjectInfo.creatable` tells the host.

- **The type.** `RocGroup::registerType` gives the kind's QML type a factory (`create`,
  `objectSize`, `userdata`): QML makes a `QmlMadeObject` (`host/src/RocGroup.cpp`), a RocObject
  with the group's shape, in the memory it allocates, and deletes it as one of its own types
  (`qdeclarativeelement_destructor`, as `QQmlElement` does). The `userdata` holds the shape and
  the group weakly, as a type outlives its group (a hot reload). The metaobject has a prop `key`
  (`RocObject` with `keyed`); the objects Roc makes of the kind have it too, empty, and can't set
  it. `roc.qmltypes` marks it `isRequired`, which is what qmllint checks; Qt 6.8's
  `QMetaPropertyBuilder` can't mark a runtime prop required, so the engine itself doesn't.
- **Making it.** RocObject is a `QQmlParserStatus`. At `componentComplete` the key is set (a
  later write is a QML warning), and the group checks it: none, or one an object of the same QML
  engine has, is a `qmlWarning` with the file and line, and the object stays no Roc object. Else
  the group picks an id (`roc::tokens::freshId`) and sends the group `Made`, `Member(id, key)`.
  Roc makes the state (`creatable_in_qml_with!`'s `start!` runs here) and answers `Created`;
  for a key a member has already, `Kept` with that member's id instead (see Hot reload). The
  QObject takes the id it is given. What QML wrote or called before that waited in the object
  (the declared props, as `SetStep` messages): it goes now, as normal messages, and until then
  QML reads what it wrote.
- **Keys in Roc.** A member is `{ id, by, key, live }`; `key` is empty for one Roc made. The
  handlers' context has it. In the props and in a snapshot the id of a QML-made member is a
  `Member(id, "~key")` node, so the group knows not to make a QObject for it, and a snapshot
  keeps the key.
- **Lifetime.** The QML object owns it. It holds its id with a pin (`roc::tokens::hold`), as
  Roc holds a member it made with a token. When QML destroys it, it leaves the group's model at
  once, and the pin goes: after that call, `objectGone` sends `Remove`, as when an `Owned` goes,
  and `Removed` stops its work (`Host::forget`). The group never deletes it; a `Removed` that
  Roc sends on its own (`objects.remove!`) only takes it out of the model, and what it sends
  then is `Undelivered`. Before asking for a new object, the group flushes the ids that went,
  so that one made again with a key in the same turn (a Loader switched off and on) starts
  afresh.

## Regenerating the ABI

`host/src/generated/roc_platform_abi.h` comes from `roc glue` with Roc's
`CGlue.roc` spec. Run `roc-qt glue` after changing any type that crosses the
boundary: the provides in `platform/main.roc`, `Entity`, `QtValue.Node`, or a
hosted function's signature.

The command also patches `RocDec`, because cl.exe has no `__int128`, and renames the
payload member CGlue calls `bool` (of `Bool(Bool)`), which C++ can't have. CGlue names
anonymous records by hash and tag unions by their tags, and adds stable aliases
(`InvokeForHostArg2` = the node union). The host uses only the aliases, and reads a node
through `qtvalue::kind`, `number`, `text` and `list` (`host/src/QtValue.h`).

### The node union

`QtValue.Node` is a tag union with a variant for each kind of node, and only the payload
it needs: `Int(I64)`, `Str(Str)`, `Tag(Str, U64)` (the name and the number of payloads
that follow), `Object(Str, I64)`, `Bytes(List(U8))` and so on (the table is at the top
of `platform/QtValue.roc`). In C it is 40 bytes: a 32-byte payload, the largest being a
`Str` with a number, and the tag. Floats are their F64 bits, so that props compare with
`==`.

Adding a variant:

1. Add it to `Node` in `platform/QtValue.roc`, and wherever Roc reads nodes of that
   kind: an encoder and a parser (a nominal type of its own, as `QtDateTime`), `render`,
   and `skip_value` if it isn't one value.
2. `roc-qt glue`. The tag values are the tags in alphabetical order, and CGlue's names
   for them start with all the tags: change `QTVALUE_NODE_TAG` in `host/src/QtValue.h`
   to the new prefix, and add the kind to `qtvalue::Kind`.
3. In `QtValue.h` and `QtValue.cpp`: `number`, `text` or `list` for its payload, `make`
   (or `makeList`), `read` (its Qt value), `Builder::value` if QML sends it, `copy` and
   `toRoc` (hot reload) and `release` if its payload is refcounted, and the `Packer` if it
   can be in a list's rows. `RocObject::typeOf` and `RowType::fieldsAt` say which Qt type a
   prop or a role of it is (`QVariant` unless told).
4. `roc-qt host`, and a test: a Roc `expect` for the codec, a UI test for what QML sees
   (`examples/raw-values`).

## Hot reload

See [hot-reload.md](hot-reload.md). The host's side is `Host::reload`:

1. Snapshot every object with the old code and deep-copy the snapshots.
2. The old code frees its app, messages that wait are copied, and the new code starts. The old DLL can then go.
3. Restore all the snapshots or none.
4. Keep the QObjects (and the loaded QML) when every object kept its shape:
   same props, same types, same signals. Otherwise rebuild them and reload
   the QML.

Objects QML made are paired by kind and key. Their members are in the snapshot with their keys,
and a group keeps the QObjects of those it still has. When the QML is made again (a QML reload,
or a rebuilt group), each new object's `Made` finds the member with its key, and Roc answers
`Kept`: the new QObject takes that id and state, and holds the id with a pin of its own. The
old QML goes later (the dev host keeps the old window until the new one has drawn), and its
objects' pins with it, but the id stays held, so nothing is removed, an address kept of the
object still reaches it, and its work goes on. Two objects of the new QML with one key: the
second to complete is an error (QML completes the objects of a file last first). Where the old
QML is destroyed before the new one is made (`!m_dev`, which the dev host never is), the pins
it drops are kept until the new QML has loaded (`RocGroup::keepPins`). After a fresh state the
group asks again for the QML objects Roc no longer has.
