# Architecture

```
 QML  ── Counter.count / Counter.send("Update", "Inc") / onSaved(payload) ──┐
                                                                           │
 C++ host (host.lib, Qt)                                                   │
   RocObject      QObject whose props and signals are made at run time, one per Roc object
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
                                                                           │
 Roc app (examples/*/main.roc) ────────────────────────────────────────────┘
```

## Startup

1. `roc_qt_init` runs the app's `main`, which builds the `QApp`. It returns a
   box with the entities and the QML path.
2. `roc_qt_describe` lists each object's name, URI, initial props (as nodes)
   and declared signals (tag and payload count).
3. The host builds a `RocObject` per object. Its metaobject is built at
   runtime with `QMetaObjectBuilder`. The host sets the object as a context
   property under its name, then loads the QML.

## A call from QML

`Counter.send("Update", "Inc")`

1. `RocObject::qt_metacall` turns the JS values straight into QtValue nodes:
   `Tag("Update", 1), Str("Inc")`. The overload is picked by argument count.
2. `Host::invoke` → `roc_qt_invoke(app, index, nodes)`.
3. In Roc, `Entity.invoke!` parses the nodes into the slot union and runs the
   slot. Effects run here: SQLite, logging, `trigger!`, which is queued and
   never re-enters Roc. The slot's error handlers run too.
4. Roc re-projects the props and diffs them against the old props
   (`QtValue.changed_fields`). It returns the new app box, only the changed
   fields as `Field(index)` + value, and the signals as tags. Of a list it
   returns only the rows that changed, as splices: "from row 7 on, 1 row goes
   and these 2 come". Of a group (`create_many`) it returns only the object
   that changed, was created or was removed.
5. The host stores each changed value. The rows of a list go to its model,
   which emits `dataChanged`, `rowsInserted` or `rowsRemoved` for just
   them, so the other delegates and the view's position stay. The host then
   emits `<field>Changed()` and the signals, in order.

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

    Field(index), Splice(row), Int(1), List, the row, End      a row was set
    Field(index), Splice(row), Int(0), List, the row, End      a row was inserted
    Field(index), Splice(row), Int(1), List, End               a row was removed
    Field(index), Move(row), Int(the row it becomes)           a row was moved

`Move` is the one new node kind for the host, which answers it with `beginMoveRows`. A row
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

## Ownership

- Roc and the host share one allocator: the host's `roc_alloc` uses
  `_aligned_malloc`. This matters for hot reload, where values outlive the
  code that made them.
- Provided functions consume their arguments. The host increfs the app box
  before `describe` and `snapshot`, and takes the new box from `invoke` and
  `restore`.
- Hosted functions own their arguments. `Host.post!` keeps the message list
  as is and hands it back to Roc later.
- The host reads Roc strings and node lists in place. It copies only into Qt
  values, into the bytes a list model keeps of each row, and into `OwnedNode`
  snapshots across a reload.

## Regenerating the ABI

`host/src/generated/roc_platform_abi.h` comes from `roc glue` with Roc's
`CGlue.roc` spec. Run `roc-qt glue` after changing any type that crosses the
boundary: the provides in `platform/main.roc`, `Entity`, `QtValue.Node`, or a
hosted function's signature.

The command also patches `RocDec`, because cl.exe has no `__int128`. CGlue
names anonymous records by hash and adds stable aliases
(`InvokeForHostArg2` = the node record). The host uses only the aliases.

## Hot reload

See [hot-reload.md](hot-reload.md). The host's side is `Host::reload`:

1. Snapshot every object with the old code and deep-copy the snapshots.
2. The old code frees its app, messages that wait are copied, and the new code starts. The old DLL can then go.
3. Restore all the snapshots or none.
4. Keep the QObjects (and the loaded QML) when every object kept its shape:
   same props, same types, same signals. Otherwise rebuild them and reload
   the QML.
