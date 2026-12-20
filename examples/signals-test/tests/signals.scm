; roc cli/roc-qt.roc -- ui-test examples/signals-test
; The watcher listens to the clock from the start: its log begins with ticks=0.
(test "a sibling hears Changed at once when it subscribes, and after each change of its key"
  (steps
    (expect-visible (text "log: ticks=0"))
    (click (button "Add"))
    (click (button "Watch first"))
    (expect-visible (text "log: ticks=0 a:off:0"))
    (click (button "Toggle first"))
    (expect-visible (text "log: ticks=0 a:off:0 a:on:0"))))

(test "a write from QML sends Changed too"
  (steps
    (click (button "Add"))
    (click (button "Watch first"))
    (expect-visible (text "log: ticks=0 a:off:0"))
    (click (button "Level first"))
    (expect-visible (text "log: ticks=0 a:off:0 a:off:7"))))

(test "Changed comes before the call's own signals"
  (steps
    (click (button "Add"))
    (click (button "Watch first"))
    (click (button "Toggle and flash first"))
    (expect-visible (text "log: ticks=0 a:off:0 a:on:0 flash"))))

(test "another key: the old lamp is heard no more, the new one at once"
  (steps
    (click (button "Add"))
    (click (button "Add"))
    (click (button "Watch first"))
    (expect-visible (text "log: ticks=0 a:off:0"))
    (click (button "Watch second"))
    (expect-visible (text "log: ticks=0 a:off:0 b:off:0"))
    (click (button "Toggle first"))
    (click (button "Toggle second"))
    (expect-visible (text "log: ticks=0 a:off:0 b:off:0 b:on:0"))))

(test "two kinds with their own signals; a change outside the key sends nothing"
  (steps
    (click (button "Add"))
    (click (button "Watch first"))
    (expect-visible (text "log: ticks=0 a:off:0"))
    ; the lamp hears Ticked and blinks: its props change, but not the watcher's key
    (click (button "Tick"))
    (expect-visible (text "blinks: 1"))
    (click (button "Toggle first"))
    (expect-visible (text "log: ticks=0 a:off:0 ticks=1 tick1 a:on:0"))))

(test "the lamp listened to goes: gone, and nothing more"
  (steps
    (click (button "Add"))
    (click (button "Watch first"))
    (expect-visible (text "log: ticks=0 a:off:0"))
    (click (button "Remove first"))
    (expect-visible (text "lamps: 0"))
    (expect-visible (text "log: ticks=0 a:off:0 gone"))
    (click (button "Add"))
    (click (button "Toggle first"))
    (click (button "Tick"))
    (expect-visible (text "log: ticks=0 a:off:0 gone ticks=1 tick1"))))

(test "an object nobody listens to works out no Changed"
  (steps
    (click (button "Bump lonely"))
    (click (button "Bump lonely"))
    (expect-visible (text "lonely: 2"))
    (expect-changed-count "Lonely" 0)
    ; the clock: once for the watcher at the start, once for the tick
    (click (button "Tick"))
    (expect-visible (text "log: ticks=0 ticks=1 tick1"))
    (expect-changed-count "Clock" 2)))

(test "after a hot reload the subscriptions work, and each gets the current Changed again"
  (steps
    (click (button "Add"))
    (click (button "Watch first"))
    (click (button "Toggle first"))
    (expect-visible (text "log: ticks=0 a:off:0 a:on:0"))
    (edit-file "main.roc" "count: model.rows.len()," "count: model.rows.len() + 100,")
    ; an optimised build (--opt=speed) takes longer than an expectation waits
    (wait 9000)
    (expect-visible (text "lamps: 101"))
    (expect-visible (text "log: ticks=0 a:off:0 a:on:0 ticks=0 a:on:0"))
    (click (button "Toggle first"))
    (click (button "Tick"))
    (expect-visible (text "blinks: 1"))
    (expect-visible (text "log: ticks=0 a:off:0 a:on:0 ticks=0 a:on:0 a:off:0 ticks=1 tick1"))))

(test "a maker listens to the lamps it holds"
  (steps
    (click (button "Add"))
    (expect-visible (text "board heard: a=off"))
    (click (button "Toggle first"))
    (click (button "Level first"))
    (click (button "Add"))
    (click (button "Toggle second"))
    (expect-visible (text "board heard: a=off a=on b=off b=on"))))
