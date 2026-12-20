app [main] { pf: platform "../../../platform/main.roc" }

import pf.QtObject
import pf.QApp
import pf.QtList
import pf.Tcp
import Wire

# roc-native-windows' TCP example on Qt: HTTP/1.1 by hand. What happens on a
# connection arrives as a message, `TcpEvent`.

wire = QtObject.address(Connection)

# The page keeps one connection open between requests; a streamed response has
# one of its own.
page_connection = 1.U64

stream_connection = 2.U64

# How many lines of a long response to show.
shown_lines = 1000.U64

## `target` is where the page's connection goes. `bytes` and `lines` are what
## arrived on it for the request it is doing: an unfinished line, and the
## lines before.
# Model : {
# 	host : Str,
# 	port : Str,
# 	local : Bool,
# 	path : Str,
# 	session : [Disconnected, Opening, Connected, Asking],
# 	target : Wire.Target,
# 	requests : U64,
# 	bytes : List(U8),
# 	lines : List(Str),
# 	connection_status : Str,
# 	answer_status : Str,
# 	head : List(Str),
# 	streaming : Bool,
# 	stream_target : Wire.Target,
# 	stream_bytes : List(U8),
# 	stream_lines : QtList(Str),
# 	stream_count : U64,
# 	stream_status : Str,
# 	received : U64,
# 	title : Str,
# 	problem : Str,
# }
initial = {
	host: "example.com",
	port: "443",
	local: Bool.False,
	path: "/",
	session: Disconnected,
	target: local_server,
	requests: 0.U64,
	bytes: [],
	lines: [],
	connection_status: "Not connected.",
	answer_status: "Connect, then send a request on the connection.",
	head: [],
	streaming: Bool.False,
	stream_target: local_server,
	stream_bytes: [],
	stream_lines: QtList.from_list([]),
	stream_count: 0.U64,
	stream_status: "Streams a GET on a connection of its own.",
	received: 0.U64,
	title: "",
	problem: "",
}

## tools/local_server.py
local_server : Wire.Target
local_server = { host: "127.0.0.1", port: 47_700, security: Plain }

describe = |{ host, port, security }|
	match security {
		Tls => "${host}:${port.to_str()} over TLS"
		Plain => "${host}:${port.to_str()} without TLS"
	}

## `n` of a thing, as a person would write it.
count = |n, thing| if n == 1 { "1 ${thing}" } else { "${n.to_str()} ${thing}s" }

## Where the form points, or what is wrong with it.
form_target = |{ host, port, local, .. }| {
	name = host.trim()
	if local {
		Ok(local_server)
	} else if name.is_empty() {
		Err("Enter a host name.")
	} else if name.contains(":") {
		Err("Put the port in the Port field.")
	} else {
		match U16.from_str(port) {
			Ok(number) if number > 0 => Ok({ host: name, port: number, security: Tls })
			_ => Err("Enter a TCP port from 1 to 65535.")
		}
	}
}

problem_text = |problem|
	match problem {
		Tls(UnknownIssuer) => "The server's certificate does not lead to an authority Windows trusts."
		Tls(Expired) => "The server's certificate has expired, or is not valid yet."
		Tls(NameMismatch) => "The server's certificate is for another name."
		Tls(Handshake(message)) => "The TLS handshake failed: ${message}"
		NameNotFound => "No server has that name."
		Refused => "The server refused the connection: nothing listens on that port."
		Unreachable => "The network cannot reach that server."
		TimedOut => "The server did not answer in time."
		Truncated => "The server ended the TLS stream without close_notify, so the response may be cut short."
		Other(message) => "The connection failed: ${message}"
	}

line_problem = |problem|
	match problem {
		BadUtf8 => "The server sent a line that is not UTF-8."
		TooLong => "The server sent a line of more than 64 KiB."
	}

problem_title = |problem, otherwise|
	match problem {
		Tls(_) => "TLS handshake failed"
		Truncated => "TLS stream truncated"
		_ => otherwise
	}

bad_path = "A path starts with / and has no spaces."

no_problem = |model| { ..model, title: "", problem: "" }

tcp_target = |{ host, port, security }| { host, port, security, connect_timeout_ms: 15_000, answer_timeout_ms: 30_000 }

# ── The page's connection ──────────────────────────────────────────────

connect! = |model|
	match form_target(model) {
		Ok(target) => {
			Tcp.connect!(wire, page_connection, tcp_target(target))
			{ ..no_problem(model), session: Opening, target, requests: 0, connection_status: "Connecting to ${describe(target)}…" }
		}
		Err(_) => model
	}

ask! = |model|
	if Wire.valid_path(model.path) {
		Tcp.send!(page_connection, Wire.request("HEAD", model.target, model.path, "keep-alive"))
		{ ..no_problem(model), session: Asking, bytes: [], lines: [], answer_status: "Sending HEAD ${model.path}…" }
	} else {
		{ ..model, answer_status: bad_path }
	}

## The page's connection is gone.
lost = |model, title, problem| {
	..model,
	session: Disconnected,
	connection_status: "Not connected.",
	answer_status: if model.session == Asking { "Request failed." } else { model.answer_status },
	title,
	problem,
}

give_up! = |model, title, problem| {
	Tcp.close!(page_connection)
	lost(model, title, problem)
}

page_received! = |model, bytes|
	match Wire.lines(model.bytes.concat(bytes)) {
		Err(problem) => give_up!(model, "Request failed", line_problem(problem))
		Ok({ found, rest }) => {
			lines = model.lines.concat(found)
			match Wire.head(lines) {
				Incomplete => { ..model, bytes: rest, lines }
				HeadTooLong => give_up!(model, "Request failed", "The response's head ran past ${Wire.longest_head.to_str()} lines.")
				Complete(head) => {
					requests = model.requests + 1
					status = head.first() ?? "No status line"
					{ ..model, session: Connected, requests, head, bytes: [], lines: [], answer_status: "${status}: request ${requests.to_str()} on this connection." }
				}
			}
		}
	}

page_event! = |model, event|
	match event {
		Connected => { ..model, session: Connected, connection_status: "Connected to ${describe(model.target)}." }
		Received(bytes) => {
			counted = { ..model, received: model.received + bytes.len() }
			# Nobody asked for what comes between requests.
			if model.session == Asking { page_received!(counted, bytes) } else { counted }
		}
		Closed =>
			if model.session == Asking {
				lost(model, "Request failed", "The server closed the connection before the response's head ended. Connect again.")
			} else {
				{ ..lost(model, "", ""), connection_status: "The server closed the connection. Connect again." }
			}
		Failed(problem) => {
			doing = if model.session == Opening { "Connection failed" } else { "Request failed" }
			lost(model, problem_title(problem, doing), problem_text(problem))
		}
	}

# ── The streamed response ──────────────────────────────────────────────

stream! = |model|
	match form_target(model) {
		Ok(target) if Wire.valid_path(model.path) => {
			Tcp.connect!(wire, stream_connection, tcp_target(target))
			{
				..no_problem(model),
				streaming: Bool.True,
				stream_target: target,
				stream_bytes: [],
				stream_lines: model.stream_lines.replace([]),
				stream_count: 0,
				stream_status: "Streaming GET ${model.path} from ${describe(target)}…",
			}
		}
		Ok(_) => { ..model, stream_status: bad_path }
		Err(_) => model
	}

## The newest `shown_lines` lines. For each new line past that the oldest goes:
## QML hears of one line that came and one that went.
add_lines = |model, found| {
	..model,
	stream_lines: found.fold(model.stream_lines, |lines, line| if lines.len() < shown_lines { lines.append(line) } else { lines.remove(0).append(line) }),
	stream_count: model.stream_count + found.len(),
}

stream_failed = |model, title, problem| { ..model, streaming: Bool.False, stream_status: "Stream failed.", title, problem }

stream_event! = |model, event|
	match event {
		Connected => {
			Tcp.send!(stream_connection, Wire.request("GET", model.stream_target, model.path, "close"))
			model
		}
		Received(bytes) =>
			match Wire.lines(model.stream_bytes.concat(bytes)) {
				Ok({ found, rest }) => add_lines({ ..model, stream_bytes: rest, received: model.received + bytes.len() }, found)
				Err(problem) => {
					Tcp.close!(stream_connection)
					stream_failed(model, "Stream failed", line_problem(problem))
				}
			}
		Closed => {
			# The last line may have no line end.
			last = if model.stream_bytes.is_empty() { [] } else { [Str.from_utf8_lossy(model.stream_bytes)] }
			{ ..add_lines(model, last), streaming: Bool.False, stream_bytes: [], stream_status: "The server ended the response." }
		}
		Failed(problem) => stream_failed(model, problem_title(problem, "Stream failed"), problem_text(problem))
	}

# ── The object ─────────────────────────────────────────────────────────

session_label = |{ session, target, .. }|
	match session {
		Disconnected => "Disconnected"
		Opening => "Connecting"
		_ => if target.security == Tls { "Connected · TLS" } else { "Connected · Plain" }
	}

session_tone = |{ session, target, .. }|
	match session {
		Disconnected => "neutral"
		Opening => "accent"
		_ => if target.security == Tls { "good" } else { "warning" }
	}

is_open = |session| session == Connected or session == Asking

stream_badge = |{ streaming, stream_count, .. }|
	if streaming {
		"Streaming · ${count(stream_count, "line")}"
	} else if stream_count == 0 {
		"Idle"
	} else {
		count(stream_count, "line")
	}

bar = |model|
	if !model.title.is_empty() {
		model.title
	} else if model.streaming {
		model.stream_status
	} else {
		match model.session {
			Opening => model.connection_status
			Asking => model.answer_status
			Connected => "${describe(model.target)} · ${count(model.requests, "request")}"
			Disconnected => "Ready"
		}
	}

qt_wire = QtObject.create(wire, "/tcp")
	.with_public_props(
		|model| {
			{ endpoint, valid } = match form_target(model) {
				Ok(target) => { endpoint: describe(target), valid: Bool.True }
				Err(message) => { endpoint: message, valid: Bool.False }
			}
			{
				host: model.host,
				port: model.port,
				local: model.local,
				path: model.path,
				endpoint,
				valid,
				opening: model.session == Opening,
				asking: model.session == Asking,
				ready: model.session == Connected,
				linked: model.session != Disconnected,
				session: session_label(model),
				session_tone: session_tone(model),
				connection_status: model.connection_status,
				requests: count(if is_open(model.session) { model.requests } else { 0 }, "request"),
				answer_status: model.answer_status,
				head: model.head,
				streaming: model.streaming,
				stream_badge: stream_badge(model),
				stream_status: model.stream_status,
				stream_lines: model.stream_lines,
				received: "${model.received.to_str()} bytes received",
				title: model.title,
				problem: model.problem,
				bar: bar(model),
			}
		},
	)
	.with_slots(
		|{ state, .. }, slot|
			match slot {
				SetHost(host) => Ok(({ ..state, host }, []))
				SetPort(port) => Ok(({ ..state, port }, []))
				SetLocal(local) => Ok(({ ..state, local }, []))
				SetPath(path) => Ok(({ ..state, path }, []))

				Connect => Ok((connect!(state), []))
				Disconnect => {
					Tcp.close!(page_connection)
					Ok(({ ..no_problem(state), session: Disconnected, connection_status: "Disconnected. Dropping the connection closed it." }, []))
				}
				SendHead => Ok((if state.session == Connected { ask!(state) } else { state }, []))

				StreamGet => Ok((stream!(state), []))
				Stop => {
					Tcp.close!(stream_connection)
					Ok(({ ..state, streaming: Bool.False, stream_status: "Stopped after ${count(state.stream_count, "line")}." }, []))
				}

				TcpEvent({ id, answer }) => Ok((if id == page_connection { page_event!(state, answer) } else { stream_event!(state, answer) }, []))
				DismissProblem => Ok((no_problem(state), []))
			},
	)

main = |{}|
	QApp.new({})
		.register(qt_wire.init(QtSingleton(initial)))
		.load_qml("qml/Main.qml")
		.handle_errors(
			|{ logger, .. }, err|
				match err {
					BadMessage(text) => logger.log_error!("bad message ${text}")
					_ => {}
				},
		)
		.run()

expect form_target({ host: " example.com ", port: "443", local: Bool.False }) == Ok({ host: "example.com", port: 443, security: Tls })
expect form_target({ host: "example.com", port: "99999", local: Bool.False }) == Err("Enter a TCP port from 1 to 65535.")
expect form_target({ host: "example.com", port: "0", local: Bool.False }) == Err("Enter a TCP port from 1 to 65535.")
expect form_target({ host: "example.com:8443", port: "443", local: Bool.False }) == Err("Put the port in the Port field.")
expect form_target({ host: "", port: "", local: Bool.True }) == Ok(local_server)
expect count(1, "line") == "1 line"
expect count(0.U64, "request") == "0 requests"
expect problem_title(Truncated, "Request failed") == "TLS stream truncated"
expect problem_title(Refused, "Connection failed") == "Connection failed"

# The bar at the bottom: a problem first, then the stream, then the page's connection.
expect bar(initial) == "Ready"

expect {
	connected = { ..initial, session: Connected, target: { host: "example.com", port: 443, security: Tls }, requests: 2 }
	bar(connected) == "example.com:443 over TLS · 2 requests"
}

expect bar({ ..initial, streaming: Bool.True, stream_status: "Streaming…" }) == "Streaming…"
expect bar({ ..initial, streaming: Bool.True, title: "Stream failed" }) == "Stream failed"

expect stream_badge({ streaming: Bool.False, stream_count: 0.U64 }) == "Idle"
expect stream_badge({ streaming: Bool.True, stream_count: 1.U64 }) == "Streaming · 1 line"
expect stream_badge({ streaming: Bool.False, stream_count: 44.U64 }) == "44 lines"

# A connection lost in the middle of a request takes the request with it.
expect {
	model = lost({ ..initial, session: Asking, answer_status: "Sending HEAD /…" }, "Request failed", "Why.")
	(model.session, model.answer_status, model.problem) == (Disconnected, "Request failed.", "Why.")
}

expect {
	model = lost({ ..initial, session: Connected, answer_status: "HTTP/1.1 200 OK: request 1 on this connection." }, "", "")
	model.answer_status == "HTTP/1.1 200 OK: request 1 on this connection."
}

# Only the newest lines are shown, but all are counted.
expect {
	model = add_lines(add_lines(initial, List.repeat("old", 999)), ["b", "c"])
	model.stream_count == 1001 and model.stream_lines.len() == 1000 and model.stream_lines.get(998) == Ok("b")
}
