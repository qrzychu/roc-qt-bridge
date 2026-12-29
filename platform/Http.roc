import QtValue
import Service
import Slots

## HTTP and HTTPS requests. They run in the background, any number at a time,
## and answer with a message.
Http := [].{
	Header : { name : Str, value : Str }

	## `timeout_ms` is for the whole request, until the last byte; 0 is no limit.
	Request : { method : Str, url : Str, headers : List(Http.Header), body : Str, timeout_ms : U64 }

	## Any status is a `Response`, also 404 and 500. Redirects are followed,
	## except from https to http. `headers` have lower-case names. `body` is text,
	## so a picture, say, doesn't survive; `size` is its length in bytes. It comes
	## when all of it has arrived. `ms`: how long it took.
	Response : { status : U16, headers : List(Http.Header), body : Str, size : U64, ms : U64 }

	Problem : [
		BadUrl,
		NameNotFound,
		Refused,
		Timeout,
		Tls([Expired, NameMismatch, UnknownIssuer, Handshake(Str)]),
		Network(Str),
	]

	Answer : [Response(Http.Response), Failed({ problem : Http.Problem, ms : U64 })]

	## A GET request, with 15 seconds' time.
	get : Str -> Http.Request
	get = |url| { method: "GET", url, headers: [], body: "", timeout_ms: 15_000 }

	## Send a request. The answer is a message, so the object at `address` needs
	## a slot `HttpDone({ id : U64, answer : Http.Answer })`. A request with an
	## `id` that is still running replaces that one (of this object: see `Service`).
	start! : Slots.Address([HttpDone({ id : U64, answer : Http.Answer }), ..others], _), U64, Http.Request => {}
	start! = |address, id, request|
		Service.start!({ service: "http", object: address.object, path: address.path, tag: "HttpDone", id, request: QtValue.encode(request) })

	## Stop a request and close its connection; no answer comes.
	cancel! : U64 => {}
	cancel! = |id| Service.stop!("http", id)
}
