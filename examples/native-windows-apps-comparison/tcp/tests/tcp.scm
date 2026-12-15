; The original's specs, with its fixtures. Steps that are new or changed say so;
; `expect-disabled` and such are as they were. A server inside the test runner
; plays the fixtures back over real connections, with TLS
; (host/src/TestServer.h). Left out: not-permitted.scm, as there are no
; permissions here, and badssl.scm, which needs the internet.

; demo.scm
(test "connect over TLS, reuse the connection for HEAD requests, and stream a GET response"
  (setup
    (window-size 820 1060)
    (tcp-fixture "example.com" 443 "tests/fixtures/example-demo.tcp"))
  (steps
    (click (button "Connect"))
    (await-work)
    (expect-visible (text "Connected to example.com:443 over TLS."))
    (click (button "Send HEAD"))
    (await-work)
    (expect-visible (text "HTTP/1.1 200 OK: request 1 on this connection."))
    (expect-visible (text "Server: example-tls"))
    (fill (text-field "Path") "/status")
    (click (button "Send HEAD"))
    (await-work)
    (expect-visible (text "HTTP/1.1 200 OK: request 2 on this connection."))
    (expect-visible (text "X-Status: healthy"))
    (click (button "Stream GET"))
    (await-work)
    (expect-visible (text "tls: verified"))
    (expect-visible (text "The server ended the response."))
    (click (button "Disconnect"))
    (expect-visible (text "Disconnected. Dropping the connection closed it."))))

; tls.scm
(test "each failed connect says why"
  (setup
    (window-size 900 900)
    (tcp-fixture "example.com" 443 "tests/fixtures/example-failures.tcp"))
  (steps
    (click (button "Connect"))
    (await-work)
    (expect-visible (text "The server's certificate has expired, or is not valid yet."))
    (click (button "Connect"))
    (await-work)
    (expect-visible (text "The server's certificate does not lead to an authority Windows trusts."))
    (click (button "Connect"))
    (await-work)
    (expect-visible (text "The server's certificate is for another name."))
    (click (button "Connect"))
    (await-work)
    (expect-visible (text "The server refused the connection: nothing listens on that port."))
    (expect-disabled (button "Send HEAD") true)))

; truncated.scm
(test "a server that cuts a response short takes the connection with it"
  (setup
    (window-size 900 900)
    (tcp-fixture "example.com" 443 "tests/fixtures/example-truncated.tcp"))
  (steps
    (click (button "Connect"))
    (await-work)
    (expect-visible (text "Connected to example.com:443 over TLS."))
    (click (button "Send HEAD"))
    (await-work)
    (expect-visible (text "The server ended the TLS stream without close_notify, so the response may be cut short."))
    (expect-visible (text "Not connected."))))

; dev/reuse.scm. The switch is off at first here.
(test "one connection answers two requests, then disconnect drops it"
  (setup
    (window-size 900 900)
    (tcp-fixture "127.0.0.1" 47700 "tests/fixtures/reuse.tcp"))
  (steps
    (toggle (toggle-switch "Local test server (127.0.0.1:47700, no TLS)"))
    (expect-checked (toggle-switch "Local test server (127.0.0.1:47700, no TLS)") true)
    (click (button "Connect"))
    (await-work)
    (expect-visible (text "Connected to 127.0.0.1:47700 without TLS."))
    (click (button "Send HEAD"))
    (await-work)
    (expect-visible (text "HTTP/1.1 200 OK: request 1 on this connection."))
    (expect-visible (text "X-Path: /"))
    (fill (text-field "Path") "/second")
    (click (button "Send HEAD"))
    (await-work)
    (expect-visible (text "HTTP/1.1 200 OK: request 2 on this connection."))
    (expect-visible (text "X-Path: /second"))
    (click (button "Disconnect"))
    (expect-visible (text "Disconnected. Dropping the connection closed it."))
    (expect-disabled (button "Send HEAD") true)))

; dev/stream.scm. The list only makes the lines in view, so the first one is
; not looked for; the badge counts them all, and the head's four.
(test "a long response streams line by line on a connection of its own"
  (setup
    (window-size 900 1060)
    (tcp-fixture "127.0.0.1" 47700 "tests/fixtures/long.tcp"))
  (steps
    (toggle (toggle-switch "Local test server (127.0.0.1:47700, no TLS)"))
    (fill (text-field "Path") "/long")
    (click (button "Stream GET"))
    (await-work)
    (expect-visible (text "Line 40 of 40"))
    (expect-visible (text "The server ended the response."))
    (expect-visible (text "44 lines"))))

; The rest is new.

(test "the form says what is wrong with it"
  (steps
    (fill (text-field "Host") "example.com:8443")
    (expect-visible (text "Put the port in the Port field."))
    (expect-disabled (button "Connect"))
    (fill (text-field "Host") "example.com")
    (fill (text-field "Port") "99999")
    (expect-visible (text "Enter a TCP port from 1 to 65535."))
    (fill (text-field "Port") "8443")
    (expect-visible (text "example.com:8443 over TLS"))
    (expect-enabled (button "Connect"))))

(test "time limits: no connection, and no answer"
  (setup
    (window-size 820 1060)
    (tcp-fixture "example.com" 443 "tests/fixtures/silent.tcp"))
  (steps
    (click (button "Connect"))
    (expect-visible (text "Connecting to example.com:443 over TLS…"))
    (advance-time 14999)
    (expect-visible (text "Connecting to example.com:443 over TLS…"))
    (advance-time 1)
    (expect-visible (text "Connection failed"))
    (expect-visible (text "The server did not answer in time."))
    (click (button "Connect"))
    (expect-visible (text "Connected to example.com:443 over TLS."))
    ; Nothing to wait for, so no limit.
    (advance-time 60000)
    (wait 200)
    (expect-enabled (button "Send HEAD"))
    (click (button "Send HEAD"))
    (advance-time 30000)
    (expect-visible (text "Request failed"))
    (expect-visible (text "Not connected."))))

(test "stop a stream and start another: nothing of the first arrives"
  (setup
    (window-size 820 1060)
    (tcp-fixture "example.com" 443 "tests/fixtures/stop.tcp"))
  (steps
    (click (button "Stream GET"))
    (expect-visible (text "first 1"))
    (click (button "Stop"))
    (expect-visible (text "Stopped after 1 line."))
    (click (button "Stream GET"))
    (expect-visible (text "The server ended the response."))
    (expect-visible (text "second 1"))
    (expect-absent (text "first 1"))
    (expect-visible (text "1 line"))))

(test "the app can close with a connection open"
  (setup (tcp-fixture "example.com" 443 "tests/fixtures/example-demo.tcp"))
  (steps
    (click (button "Connect"))
    (expect-visible (text "Connected · TLS"))))

; Last, because the tests after it would run the changed app.
(test "a connection stays open through a hot reload that keeps the state"
  (setup
    (window-size 820 1060)
    (tcp-fixture "example.com" 443 "tests/fixtures/example-demo.tcp"))
  (steps
    (click (button "Connect"))
    (expect-visible (text "Connected · TLS"))
    (edit-file "main.roc" "\"Connected · TLS\"" "\"Still connected\"")
    (expect-visible (text "Still connected"))
    (click (button "Send HEAD"))
    (expect-visible (text "HTTP/1.1 200 OK: request 1 on this connection."))))
