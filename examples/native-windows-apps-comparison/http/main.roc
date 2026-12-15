app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.Http
import pf.Clipboard
import Show

# roc-native-windows' HTTP client on Qt. A request runs in the background and
# answers with a message, `HttpDone`.

client = QtObject.address(HttpClient)

# There is one request at a time: starting it again stops the one before.
request_id = 1.U64

# How much of a response to show.
preview_bytes = 20_000.U64

## `copied` is what to say next to the copy button. `details` is what it copies;
## empty until a request is done.
# Model : {
# 	url : Str,
# 	fetching : Bool,
# 	status : Str,
# 	metrics : Str,
# 	problem : Str,
# 	badge : [Ready, Fetching, Cancelled, Status(U16), Error],
# 	body : Str,
# 	headers : List(Http.Header),
# 	details : Str,
# 	copied : Str,
# }
initial = {
	url: "https://example.com",
	fetching: Bool.False,
	status: "Enter a URL and press Fetch.",
	metrics: "",
	problem: "",
	badge: Ready,
	body: "",
	headers: [],
	details: "",
	copied: "",
}

badge_label = |badge|
	match badge {
		Ready => "Ready"
		Fetching => "Fetching"
		Cancelled => "Cancelled"
		Status(code) => "HTTP ${code.to_str()}"
		Error => "Failed"
	}

## How the badge looks: a name that QML has a colour for.
badge_tone = |badge|
	match badge {
		Ready => "neutral"
		Fetching => "accent"
		Cancelled => "warning"
		Status(code) => if code >= 200 and code < 300 { "good" } else if code < 500 { "warning" } else { "bad" }
		Error => "bad"
	}

problem_text = |problem|
	match problem {
		BadUrl => "This isn't a URL that starts with http:// or https://."
		NameNotFound => "No server has that name."
		Refused => "The server refused the connection."
		Timeout => "The request timed out."
		Tls(Expired) => "The server's certificate has expired, or is not valid yet."
		Tls(UnknownIssuer) => "The server's certificate does not lead to an authority Windows trusts."
		Tls(NameMismatch) => "The server's certificate is for another name."
		Tls(Handshake(message)) => "No secure connection: ${message}"
		Network(message) => "Network error: ${message}"
	}

## Send the request for the URL in the model; the model shows that it is running.
fetch! = |model| {
	url = model.url.trim()
	if url.is_empty() {
		model
	} else {
		Http.start!(client, request_id, Http.get(url))
		{ ..initial, url: model.url, fetching: Bool.True, status: "Fetching…", badge: Fetching }
	}
}

show_response = |model, { status, headers, body, size, ms }| {
	summary = "HTTP ${status.to_str()} · ${size.to_str()} bytes"
	{
		..model,
		fetching: Bool.False,
		status: "${summary} · ${ms.to_str()} ms",
		metrics: "Transfer: ${Show.bytes(size)} in ${Show.duration(ms)}",
		badge: Status(status),
		body: Show.start(body, preview_bytes),
		headers,
		details: "${summary}\nElapsed: ${ms.to_str()} ms",
	}
}

show_problem = |model, problem, ms| {
	text = problem_text(problem)
	{
		..model,
		fetching: Bool.False,
		status: "Request failed · ${ms.to_str()} ms",
		metrics: "Elapsed: ${Show.duration(ms)}",
		problem: text,
		badge: Error,
		details: "${text}\nElapsed: ${ms.to_str()} ms",
	}
}

qt_client = QtObject.create(client, "/http")
	.with_public_props(
		|model| {
			url: model.url,
			can_fetch: !model.url.trim().is_empty(),
			fetching: model.fetching,
			status: model.status,
			metrics: model.metrics,
			problem: model.problem,
			badge: badge_label(model.badge),
			tone: badge_tone(model.badge),
			body: model.body,
			headers: model.headers.map(|{ name, value }| "${name}: ${value}"),
			empty: !model.fetching and model.body.is_empty(),
			details: model.details,
			copied: model.copied,
		},
	)
	.with_signals([ResponseReady("")])
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				SetUrl(url) => Ok(({ ..state, url }, []))
				Fetch => Ok((fetch!(state), []))
				FetchExample => Ok((fetch!({ ..state, url: initial.url }), []))
				Cancel => {
					Http.cancel!(request_id)
					Ok(({ ..state, fetching: Bool.False, status: "Cancelled.", problem: "", badge: Cancelled }, []))
				}

				HttpDone({ answer, .. }) =>
					match answer {
						Response(response) => {
							shown = show_response(state, response)
							Ok((shown, [ResponseReady(shown.metrics)]))
						}
						Failed({ problem, ms }) => Ok((show_problem(state, problem, ms), []))
					}

				DismissProblem => Ok(({ ..state, problem: "" }, []))
				CopyDetails => {
					Clipboard.write!(state.details)
					Ok(({ ..state, copied: "Request details copied." }, []))
				}
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_client.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
					_ => {}
				},
		)
		.run()

expect badge_tone(Status(200)) == "good"
expect badge_tone(Status(404)) == "warning"
expect badge_tone(Status(503)) == "bad"
expect show_response(initial, { status: 200, headers: [], body: "Read the guide.", size: 15, ms: 215 }).status == "HTTP 200 · 15 bytes · 215 ms"
expect show_problem(initial, Timeout, 15_000).details == "The request timed out.\nElapsed: 15000 ms"
