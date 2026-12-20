import QtValue
import Service
import Slots

## TCP connections, with TLS or without. Nothing here waits: what happens on a
## connection arrives as messages.
Tcp := [].{
	## Time limits in milliseconds; 0 is no limit. `connect_timeout_ms` is until
	## the connection can be used, with TLS and all. `answer_timeout_ms` is how
	## long the server may stay silent after a `send!`.
	Target : { host : Str, port : U16, security : [Tls, Plain], connect_timeout_ms : U64, answer_timeout_ms : U64 }

	## `Received` has the bytes as they arrived: a message of the server can come
	## in pieces, or several together. This is for conversations, not for large
	## files: about 1 MB a second gets through. Nothing comes after `Closed` or `Failed`;
	## the connection is gone then.
	Event : [Connected, Received(List(U8)), Closed, Failed(Tcp.Problem)]

	## `Truncated`: a TLS connection ended without the server saying so, so
	## something may be missing. A connection without TLS can't tell, and is
	## `Closed`.
	Problem : [
		NameNotFound,
		Refused,
		Unreachable,
		TimedOut,
		Tls([Expired, NameMismatch, UnknownIssuer, Handshake(Str)]),
		Truncated,
		Other(Str),
	]

	## Open a connection. The object at `address` needs a slot
	## `TcpEvent({ id : U64, answer : Tcp.Event })`. A connection with an `id`
	## that is open already is closed first.
	connect! : Slots.Address([TcpEvent({ id : U64, answer : Tcp.Event }), ..others], _), U64, Tcp.Target => {}
	connect! = |address, id, target|
		Service.start!({ service: "tcp", object: address.object, path: address.path, tag: "TcpEvent", id, request: QtValue.encode(target) })

	## Send bytes. Does nothing if the connection is gone.
	send! : U64, List(U8) => {}
	send! = |id, bytes| Service.tell!("tcp", id, QtValue.encode(bytes))

	## Close a connection, after what is still being sent; no message comes.
	close! : U64 => {}
	close! = |id| Service.stop!("tcp", id)
}
