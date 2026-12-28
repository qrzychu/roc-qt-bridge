; EXPERIMENT (owning-research, ideas/owning.md).
;   roc cli/roc-qt.roc -- ui-test examples/owning-test
;   roc cli/roc-qt.roc -- ui-test examples/owning-test examples/owning-test/tests --opt=speed
; Also tests-reload (without --opt=speed).
;
; The ids of the items start at 1000000; the texts show them from 0.
; expect-tokens: the items something in Roc still holds. "objects": the items
; the host has. "poked": the items that reported a poke to the board.

(test "QtList: every way a row leaves takes its item along, and no other way does"
  (steps
    (click (button "Add left"))
    (click (button "Add left"))
    (click (button "Add left"))
    (expect-visible (text "left: 0 1 2"))
    (expect-visible (text "objects: 3"))
    (expect-tokens "1000000 1000001 1000002")
    ; remove
    (click (button "Remove left first"))
    (expect-visible (text "left: 1 2"))
    (expect-visible (text "objects: 2"))
    (expect-tokens "1000001 1000002")
    (expect-tokens-gone "1000000")
    ; update, move and map keep every row
    (click (button "Rename left first"))
    (click (button "Turn left"))
    (expect-visible (text "left: 2 1"))
    (click (button "Map left"))
    (wait 200)
    (expect-tokens-now "1000001 1000002")
    (expect-tokens-gone-now "1000000")
    (expect-visible (text "objects: 2"))
    ; insert
    (click (button "Insert left front"))
    (expect-visible (text "left: 3 2 1"))
    (expect-visible (text "objects: 3"))
    ; set: the row that was there goes
    (click (button "Set left first"))
    (expect-visible (text "left: 4 2 1"))
    (expect-visible (text "objects: 3"))
    (expect-tokens "1000001 1000002 1000004")
    ; replace: all rows go
    (click (button "Replace left"))
    (expect-visible (text "left: 5"))
    (expect-visible (text "objects: 1"))
    (expect-tokens "1000005")
    (click (button "Clear left"))
    (expect-visible (text "objects: 0"))
    (expect-tokens "")
    (expect-token-counts-now 0 6 0)))

(test "QtList: an item whose row goes gets no message that waited, and reports nothing"
  (steps
    (click (button "Add left"))
    (click (button "Add left"))
    (expect-visible (text "objects: 2"))
    ; An item that is there gets the poke and tells the board.
    (click (button "Poke left first"))
    (expect-visible (text "poked: 0"))
    ; The poke is sent and the row taken out in one call.
    (click (button "Poke and remove left first"))
    (expect-visible (text "left: 1"))
    (expect-visible (text "objects: 1"))
    (expect-tokens "1000001")
    (wait 300)
    (expect-visible (text "poked: 0"))
    ; The next one still works.
    (click (button "Poke left first"))
    (expect-visible (text "poked: 0 1"))))

(test "QtCache: every way a row leaves takes its item along, at once"
  (steps
    (click (button "Cache add"))
    (click (button "Cache add"))
    (click (button "Cache add"))
    (expect-visible (text "cached: 0 1 2"))
    (expect-visible (text "objects: 3"))
    ; remove, with a message to the item that waits
    (click (button "Cache poke and remove first"))
    (expect-visible (text "cached: 1 2"))
    (expect-visible (text "objects: 2"))
    (expect-tokens "1000001 1000002")
    (expect-tokens-gone "1000000")
    (wait 300)
    (expect-visible (text "poked: "))
    ; update keeps the row
    (click (button "Cache rename first"))
    (wait 200)
    (expect-tokens-now "1000001 1000002")
    ; insert under a key that is there: the row from before goes
    (click (button "Cache replace first"))
    (expect-visible (text "cached: 3 2"))
    (expect-visible (text "objects: 2"))
    (expect-tokens "1000002 1000003")
    ; load: the rows that are not in the new list go
    (click (button "Cache add"))
    (expect-visible (text "objects: 3"))
    (expect-tokens "1000002 1000003 1000004")
    (click (button "Cache load without first"))
    (expect-visible (text "objects: 2"))
    (expect-tokens "1000002 1000003")
    ; remove_many
    (click (button "Cache remove two"))
    (expect-visible (text "objects: 0"))
    (expect-tokens "")
    ; clear
    (click (button "Cache add"))
    (click (button "Cache add"))
    (expect-visible (text "objects: 2"))
    (click (button "Cache clear"))
    (expect-visible (text "objects: 0"))
    (expect-tokens "")
    (expect-token-counts-now 0 7 0)))

(test "a row that moves from one list to another in one call keeps its item"
  (steps
    (click (button "Add left"))
    (click (button "Add left"))
    (expect-visible (text "objects: 2"))
    (click (button "Move to right"))
    (expect-visible (text "left: 1"))
    (expect-visible (text "right: 0"))
    (wait 300)
    (expect-tokens-now "1000000 1000001")
    (expect-tokens-gone-now "")
    (expect-visible (text "objects: 2"))
    (click (button "Remove right first"))
    (expect-visible (text "objects: 1"))
    (expect-tokens "1000001")))

(test "a handler that fails removes nothing, and what it made is never there"
  (steps
    (click (button "Add left"))
    (click (button "Add left"))
    (expect-visible (text "objects: 2"))
    (click (button "Remove left and fail"))
    (wait 300)
    (expect-visible (text "left: 0 1"))
    (expect-visible (text "objects: 2"))
    (expect-tokens-now "1000000 1000001")
    (expect-tokens-gone-now "")
    (click (button "Add left and fail"))
    (expect-tokens-gone "1000002")
    (wait 300)
    (expect-visible (text "left: 0 1"))
    (expect-visible (text "objects: 2"))
    (expect-tokens-now "1000000 1000001")
    ; The item still gets messages.
    (click (button "Poke left first"))
    (expect-visible (text "poked: 0"))))

; Known, and why handles belong in a QtList: `drop_first` on a plain List
; leaves the row in the list's block until the list is next copied.
(test "a plain List: a row taken out with drop_first goes late, with drop_if at once"
  (steps
    (click (button "Plain add"))
    (click (button "Plain add"))
    (expect-visible (text "plain: 0 1"))
    (expect-visible (text "objects: 2"))
    (click (button "Plain slice first"))
    (expect-visible (text "plain: 1"))
    (wait 300)
    (expect-tokens-now "1000000 1000001")
    (expect-visible (text "objects: 2"))
    ; The next append copies the list.
    (click (button "Plain add"))
    (expect-visible (text "plain: 1 2"))
    (expect-visible (text "objects: 2"))
    (expect-tokens "1000001 1000002")
    (click (button "Plain drop first"))
    (expect-visible (text "objects: 1"))
    (expect-tokens "1000002")))

; Background work belongs to the object that starts it (host/src/Service.h).
(test "each object has its own ids for background work"
  (steps
    (click (button "Add left"))
    (click (button "Add left"))
    ; Both items watch with the id 1; the second doesn't replace the first's watch.
    (click (button "Watch left"))
    (expect-visible (text "measured: 0 1"))))

(test "an object's background work stops when the object goes"
  (steps
    (click (button "Add left"))
    (click (button "Watch left"))
    (expect-visible (text "measured: 0"))
    (click (button "Remove left first"))
    (expect-visible (text "objects: 0"))
    ; A watch that went on would answer every 250 ms, to nothing.
    (wait 1000)
    (expect-no-log "which is gone")))

(test "a message to an object that is gone reaches the app's error handler"
  (steps
    (click (button "Add left"))
    (click (button "Keep and remove left first"))
    (expect-visible (text "objects: 0"))
    (click (button "Poke kept"))
    (expect-log "a message to Item#1000000, which is gone, was dropped: \"Poke\"")))
