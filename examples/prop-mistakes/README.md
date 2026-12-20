# prop-mistakes

Two mistakes in the props that the compiler can't see: props are added as tuples
(`with_computed` makes `(props, more)`), so a prop that two builders define, or
`with_public_props` after a builder that adds props, type-checks. The host stops
the app at start and names each one:

```
roc-qt: Contacts: prop "items" is defined twice (with_public_props, with_computed)
roc-qt: Form: with_setters_for comes before with_public_props, which drops its props: use with_public_props first, once
```

The app never shows a window. Its UI test (`tests/start.scm`) expects both
messages, with `(setup (expect-start-error "..."))`:

```
roc cli/roc-qt.roc -- ui-test examples/prop-mistakes
```
