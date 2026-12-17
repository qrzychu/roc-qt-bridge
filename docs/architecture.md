# Architecture

```
 QML  ── Counter.count / Counter.send("Update", "Inc") / onSaved(payload) ──┐
                                                                           │
 C++ host (host.lib, Qt)                                                   │
   RocObject      QObject whose props and signals are made at run time, one per Roc object
   RocListModel   QAbstractListModel per List prop; takes the rows that changed
   Host           objects ↔ entity index, invoke, post queue, reload
   QtValue        nodes ↔ Qt values (in place, no JSON)
   runtime.cpp    roc_alloc & co, hosted functions (Host.post!, SQLite, ...)
                                                                           │
 Roc platform (platform/*.roc)                                             │
   main.roc       provides init/describe/invoke/snapshot/restore/drop      │
   QApp, Entity   type-erases each QtObject into an Entity                 │
   QtObject       builder: state, props projection, slots, signals, errors │
   QtValue        the value format + derived encoder/parser                │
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

Roc compares the rows after encoding them (`with_public_props`,
`with_computed`), which takes time for every row of the list, or before, with
`==` on the rows of the state (`with_rows`), and then encodes only the rows
that changed. See [performance.md](performance.md).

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
  values, and into `OwnedNode` snapshots across a reload.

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
