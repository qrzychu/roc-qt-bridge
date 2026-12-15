; These run a real cmd.exe, with `echo` and other commands that change nothing
; outside of it. Each starts with a prompt of its own, as the usual one is
; different on every computer.

(test "a shell shows what it is sent, and colours"
  (steps
    (expect-visible (text "Command Prompt  /  Running"))
    (type (item "Terminal") "prompt $e[92mtest$e[0m$g")
    (key-press "Return")
    (type (item "Terminal") "cls")
    (key-press "Return")
    (type (item "Terminal") "echo hellp")
    (key-press "Backspace")
    (type (item "Terminal") "o")
    (key-press "Return")
    (expect-visible (item "test>echo hello"))
    (expect-visible (item "hello"))
    ; The colour makes the prompt a piece of its own.
    (expect-visible (text "test"))
    (screenshot "build/echo.png")))

(test "long output scrolls"
  (steps
    (expect-visible (text "Command Prompt  /  Running"))
    (type (item "Terminal") "for /l %i in (1,1,2000) do @echo line %i")
    (key-press "Return")
    (expect-visible (item "line 2000"))
    (expect-visible (item "line 1990"))
    (expect-absent (item "line 1"))
    (screenshot "build/scrolled.png")))

(test "interrupt a command that waits"
  (steps
    (expect-visible (text "Command Prompt  /  Running"))
    (type (item "Terminal") "prompt test$g")
    (key-press "Return")
    (type (item "Terminal") "set /p answer=waiting")
    (key-press "Return")
    (expect-visible (item "waiting"))
    (click (button "Interrupt"))
    (type (item "Terminal") "echo done")
    (key-press "Return")
    (expect-visible (item "test>echo done"))
    (expect-visible (item "done"))))

(test "a tab in the background goes on"
  (steps
    (expect-visible (text "Command Prompt  /  Running"))
    (type (item "Terminal") "echo first& set /p answer=ask")
    (key-press "Return")
    (expect-visible (item "ask"))
    (click (button "New tab"))
    (expect-absent (item "first"))
    (type (item "Terminal") "echo second")
    (key-press "Return")
    (expect-visible (item "second"))
    (click (button "tab 1: Command Prompt"))
    (expect-visible (item "first"))
    (expect-absent (item "second"))
    (click (button "Close tab"))
    (expect-visible (item "second"))
    (expect-absent (button "tab 1: Command Prompt"))))

(test "a session ends by itself or is ended, and keeps its screen"
  (steps
    (expect-visible (text "Command Prompt  /  Running"))
    (type (item "Terminal") "echo bye& exit 3")
    (key-press "Return")
    (expect-visible (text "Command Prompt  /  Exited (3)"))
    (expect-visible (item "bye"))
    (expect-disabled (button "End session"))
    (expect-disabled (button "Paste"))
    (click (button "New tab"))
    (expect-visible (text "Command Prompt  /  Running"))
    (type (item "Terminal") "echo still here")
    (key-press "Return")
    (expect-visible (item "still here"))
    (click (button "End session"))
    (expect-visible (text "Command Prompt  /  Exited (1)"))
    (expect-visible (item "still here"))
    (click (button "Close tab"))
    (click (button "Close tab"))
    (expect-visible (text "No active session"))
    (expect-disabled (button "Close tab"))))
