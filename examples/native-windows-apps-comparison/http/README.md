# HTTP

Fetch a URL, and see the status, the time it took, the headers and the body.

**Original:** the HTTP client of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/http)).

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/http
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/http

## A request

Both versions say what to fetch, and get told when it is done. Here a handler starts the request,
and the answer is a message to the object:

```roc
Http.start!(client, request_id, Http.get(url))
...
HttpDone({ answer, .. }) =>
	match answer {
		Response({ status, headers, body, size, ms }) => ...
		Failed({ problem, ms }) => ...
	}
```

The original puts the request in a cell. A watcher of that cell sends it, and setting the cell to
something else cancels it:

```roc
Engine.watch_latest(request, |r| match r.phase {
	Fetching(_) => [Engine.http({ url: r.url, timeout: Ms(15_000), cache: NoStore })]
	_ => []
}, Engine.react(answered))
```

There, a request can't outlive the reason for it. Here that takes a `Http.cancel!`, or a new request
with the same number, which replaces the one that runs. On the other hand, the original asks for the
time before and after the request to show how long it took, in three steps; here the answer says it.

## Tests

`tests/http.scm` has the original's specs. Its runner simulates HTTP; here the requests really go out,
to a server inside the test runner, over TLS. So a test can see that cancelling closes the connection.
The time limit is tested with a clock that the test moves.

## What differs

| | Here | Original |
| --- | --- | --- |
| Where it may connect | anywhere | only the hosts the app lists, checked by the platform |
| Response headers | shown | not shown |
| Body | the first 20,000 bytes | the first 200 |
| Why it failed | a tag for each reason | a timeout, a refusal, or a text |
| Redirects | followed, except from https to http | followed on the same host |

**What the original has and this doesn't:**

- the list of allowed hosts: roc-qt has no permissions
- a random reference for each request, which it shows and copies: there is nothing for random numbers
  in roc-qt yet
- progress on the taskbar button
- opening from a link (`roc-http://inspect?url=...`), and remembering where the window was
- icons, tooltips and the bundled font

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/http
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/http
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/http
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/http

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\http.exe`.

Nothing more. The UI tests answer the requests with a server inside the test runner, so they need no network; for the real
requests the app needs one.
