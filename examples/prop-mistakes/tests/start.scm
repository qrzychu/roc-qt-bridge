; The app doesn't start: the host names each mistake.
(test "prop mistakes stop the app at start"
  (setup
    (expect-start-error "roc-qt: Contacts: prop \"items\" is defined twice (with_public_props, with_computed)")
    (expect-start-error "roc-qt: Form: with_setters_for comes before with_public_props, which drops its props: use with_public_props first, once"))
  (steps))
