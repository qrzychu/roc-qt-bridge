; The original's specs. A step is changed or left out only where this app has
; nothing to test with it: the taskbar, the random reference, the wall clock,
; permissions and the launch URL. The answers come from a server inside the test
; runner (host/src/TestServer.h), over real connections, with TLS.

; cancel.scm
(test "replace a held HTTP request and cancel its replacement"
  (steps
    (expect-progress (progress-bar "Request progress") idle)
    (click (button "Fetch"))
    (expect-request 1 :method "GET")
    (expect-progress (progress-bar "Request progress") indeterminate)
    (fill (text-field "URL") "https://example.test/replacement")
    (expect-progress (progress-bar "Request progress") indeterminate)
    (click (button "Fetch"))
    (expect-cancelled 1)
    (expect-request 2 :method "GET" :url "https://example.test/replacement")
    (expect-pending-effects 1)
    (expect-progress (progress-bar "Request progress") indeterminate)
    (click (button "Cancel"))
    (expect-cancelled 2)
    (expect-progress (progress-bar "Request progress") idle)
    (expect-pending-effects 0)
    (expect-visible (text "Cancelled."))
    ; Added: the time limit of a cancelled request doesn't matter any more.
    (advance-time 15000)
    (wait 200)
    (expect-visible (text "Cancelled."))))

; response-preview.scm
(test "keep multiline and mixed-script response text at a narrow width"
  (setup (window-size 320 390))
  (steps
    (stub-http "plain" :url "https://example.test/plain" :status 200 :body "First response line with enough words to wrap.\n  Preserve the second line and its indentation.")
    (fill (text-field "URL") "https://example.test/plain")
    (press-enter (text-field "URL"))
    (run-effect 1)
    (expect-visible (text "First response line with enough words to wrap.\n  Preserve the second line and its indentation."))
    (stub-http "unicode" :url "https://example.test/unicode" :status 200 :body "Café\nこんにちは · שלום · ١٢٣")
    (fill (text-field "URL") "https://example.test/unicode")
    (press-enter (text-field "URL"))
    (run-effect 2)
    (expect-visible (text "Café\nこんにちは · שלום · ١٢٣"))))

; simulated.scm
(test "show a simulated HTTP reply and a virtual timeout"
  (steps
    (expect-progress (progress-bar "Request progress") idle)
    (fill (text-field "URL") " ")
    (press-enter (text-field "URL"))
    (expect-pending-effects 0)
    (fill (text-field "URL") "https://example.test/guide")
    (press-enter (text-field "URL"))
    (expect-pending-effects 1)
    (expect-progress (progress-bar "Request progress") indeterminate)
    (expect-visible (text "Fetching…"))
    (expect-request 1 :method "GET" :url "https://example.test/guide")
    (stub-http "guide" :url "https://example.test/guide" :status 200 :body "Read the guide.")
    (advance-time 215)
    (run-effect 1)
    (expect-progress (progress-bar "Request progress") idle)
    (expect-visible (text "HTTP 200 · 15 bytes · 215 ms"))
    (expect-visible (text "Read the guide."))
    (click (button "Copy request details"))
    (expect-clipboard 1 "HTTP 200 · 15 bytes\nElapsed: 215 ms")
    (click (button "Fetch"))
    (expect-request 2 :url "https://example.test/guide")
    (expect-progress (progress-bar "Request progress") indeterminate)
    (advance-time 15000)
    (expect-progress (progress-bar "Request progress") idle)
    (expect-visible (text "The request timed out."))
    (expect-cancelled 2)
    (click (button "Copy request details"))
    (expect-clipboard 2 "The request timed out.\nElapsed: 15000 ms")))

; skeleton-empty-state.scm
(test "show empty state initially, skeleton while fetching, and formatted metrics on reply"
  (setup (window-size 620 680))
  (steps
    (expect-visible (text "No response yet"))
    (expect-visible (button "Fetch example.com"))
    (stub-http "sample" :url "https://example.com" :status 200 :body "Hello from example.com.")
    (click (button "Fetch example.com"))
    (expect-visible (item "Loading HTTP response"))
    (expect-absent (text "No response yet"))
    (advance-time 180)
    (run-effect 1)
    (expect-absent (item "Loading HTTP response"))
    (expect-visible (text "Hello from example.com."))
    (expect-visible (text "Transfer: 23 B in 180ms"))
    (expect-visible (text "Response ready"))))

; demo.scm, with the answer in the test
(test "fetch a local response"
  (setup (window-size 520 544))
  (steps
    (stub-http "guide" :url "http://127.0.0.1:48393/guide.txt" :body "The local guide is ready.")
    (fill (text-field "URL") "http://127.0.0.1:48393/guide.txt")
    (click (button "Fetch"))
    (run-effect 1)
    (expect-visible (text "The local guide is ready."))))

; The rest is new.

(test "an error status is an answer, with its headers"
  (steps
    (stub-http "missing" :url "https://example.test/missing" :status 404 :body "Nothing here.")
    (fill (text-field "URL") "https://example.test/missing")
    (click (button "Fetch"))
    (run-effect 1)
    (expect-visible (text "HTTP 404"))
    (expect-visible (text "Nothing here."))
    (click (button "Show response headers"))
    (expect-visible (text "content-length: 13"))))

(test "each failure says why, and the next request works"
  (setup
    (tcp-fixture "refused.example.test" 443 "tests/fixtures/refused.tcp")
    (tcp-fixture "expired.example.test" 443 "tests/fixtures/expired.tcp"))
  (steps
    (fill (text-field "URL") "example.test")
    (click (button "Fetch"))
    (expect-visible (text "This isn't a URL that starts with http:// or https://."))
    (click (button "Dismiss"))
    (expect-absent (text "This isn't a URL that starts with http:// or https://."))
    (fill (text-field "URL") "https://refused.example.test")
    (click (button "Fetch"))
    (expect-visible (text "The server refused the connection."))
    (fill (text-field "URL") "https://expired.example.test")
    (click (button "Fetch"))
    (expect-visible (text "The server's certificate has expired, or is not valid yet."))
    (stub-http "guide" :url "http://example.test/guide" :body "Read the guide.")
    (fill (text-field "URL") "http://example.test/guide")
    (click (button "Fetch"))
    (run-effect 1)
    (expect-absent (button "Dismiss"))
    (expect-visible (text "Read the guide."))))

(test "the app can close during a request"
  (steps
    (click (button "Fetch"))
    (expect-request 1)))

; Last, because the tests after these would run the changed app.

(test "a request goes on through a hot reload that keeps the state"
  (steps
    (stub-http "guide" :url "https://example.test/guide" :body "Read the guide.")
    (fill (text-field "URL") "https://example.test/guide")
    (click (button "Fetch"))
    (expect-request 1)
    (edit-file "main.roc" "Fetching => \"Fetching\"" "Fetching => \"Still fetching\"")
    (expect-visible (text "Still fetching"))
    (run-effect 1)
    (expect-visible (text "Read the guide."))))

(test "a hot reload that loses the state stops the request"
  (steps
    (click (button "Fetch"))
    (expect-request 1)
    ; The old state has `badge: Fetching`, which the new code doesn't know.
    (edit-file "main.roc" "Fetching" "Loading")
    (expect-cancelled 1)
    (expect-visible (text "No response yet"))))
