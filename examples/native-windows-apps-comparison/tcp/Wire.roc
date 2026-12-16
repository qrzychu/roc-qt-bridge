## What goes over the connection: the requests, and the lines that come back.
Wire := [].{
	Target : { host : Str, port : U16, security : [Tls, Plain] }

	## An HTTP/1.1 request with no body.
	request : Str, Wire.Target, Str, Str -> List(U8)
	request = |method, { host, port, security }, path, connection| {
		default_port = match security {
			Tls => 443
			Plain => 80
		}
		authority = if port == default_port { host } else { "${host}:${port.to_str()}" }
		"${method} ${path} HTTP/1.1\r\nHost: ${authority}\r\nUser-Agent: roc-native-windows-tcp-example\r\nAccept: */*\r\nConnection: ${connection}\r\n\r\n".to_utf8()
	}

	## A line may have this many bytes.
	longest_line : U64
	longest_line = 65_536

	## The complete lines in `bytes`, without their line ends, and what is left
	## for when more has arrived.
	lines : List(U8) -> Try({ found : List(Str), rest : List(U8) }, [BadUtf8, TooLong])
	lines = |bytes| {
		var $found = []
		var $line = []
		for byte in bytes {
			if byte == '\n' {
				whole = if $line.last() == Ok('\r') { $line.drop_last(1) } else { $line }
				$found = $found.append(Str.from_utf8(whole) ? |_| BadUtf8)
				$line = []
			} else {
				$line = $line.append(byte)
			}
		}
		if $line.len() > Wire.longest_line { Err(TooLong) } else { Ok({ found: $found, rest: $line }) }
	}

	## A response's head may have this many lines.
	longest_head : U64
	longest_head = 200

	## The status line and headers are all there once an empty line came.
	head : List(Str) -> [Complete(List(Str)), Incomplete, HeadTooLong]
	head = |so_far| {
		before = so_far.take_first(Wire.longest_head)
		match before.find_first_index(|line| line.is_empty()) {
			Ok(end) => Complete(before.take_first(end))
			Err(_) => if so_far.len() > Wire.longest_head { HeadTooLong } else { Incomplete }
		}
	}

	## A path a request line can carry.
	valid_path : Str -> Bool
	valid_path = |path| path.starts_with("/") and !path.to_utf8().any(|byte| byte <= ' ' or byte == 127)
}

expect Wire.request("HEAD", { host: "example.com", port: 443, security: Tls }, "/", "keep-alive") == "HEAD / HTTP/1.1\r\nHost: example.com\r\nUser-Agent: roc-native-windows-tcp-example\r\nAccept: */*\r\nConnection: keep-alive\r\n\r\n".to_utf8()
expect Str.from_utf8(Wire.request("GET", { host: "127.0.0.1", port: 47700, security: Plain }, "/long", "close")).map_ok(|text| text.contains("Host: 127.0.0.1:47700\r\n")) == Ok(Bool.True)
expect Wire.lines("a\r\n\r\nb".to_utf8()) == Ok({ found: ["a", ""], rest: ['b'] })
expect Wire.lines("a\r".to_utf8()) == Ok({ found: [], rest: ['a', '\r'] })
expect Wire.lines([255, '\n']) == Err(BadUtf8)
expect Wire.head(["HTTP/1.1 200 OK", "A: b", "", "rest"]) == Complete(["HTTP/1.1 200 OK", "A: b"])
expect Wire.head(["HTTP/1.1 200 OK"]) == Incomplete
expect Wire.head(List.repeat("a", 201)) == HeadTooLong
expect Wire.valid_path("/a?b=c")
expect !Wire.valid_path("/a b")
expect !Wire.valid_path("a")
