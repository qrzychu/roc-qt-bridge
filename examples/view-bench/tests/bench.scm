; EXPERIMENT (owning-research): roc cli/roc-qt.roc -- ui-test examples/view-bench examples/view-bench/tests --opt=speed
(test "the costs of following a view, in the log"
  (steps
    (click (button "Run 10000"))
    (expect-visible (text "done: 1"))
    (click (button "Run 100000"))
    (expect-visible (text "done: 2"))))
