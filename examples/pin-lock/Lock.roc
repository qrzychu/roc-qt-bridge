## A lock with a PIN. The rules live here and nowhere else: three wrong PINs
## in a row block it for good, and the PIN can only be changed while it is
## open.
##
## `::` makes the type opaque: outside this module nobody can read `pin` or
## build a `Lock` with any fields they like, so `main.roc` and QML can't get
## around the rules. (`:=` would make it a type of its own but leave the fields
## open to everyone.)
##
## The platform encodes an object's state for hot reload and parses it back,
## and compares states. Records and tag unions get these for free; a nominal
## type asks the compiler to derive them with `encoder_for : _`,
## `parser_for : _` and `is_eq : _`. They encode the fields, the PIN among
## them, so a snapshot holds it: they are for the platform, which never shows a
## state to QML. QML only sees the props.
Lock :: { pin : Str, tries_left : U8, open : Bool }.{
	encoder_for : _
	parser_for : _
	is_eq : _

	## Wrong PINs in a row before the lock is blocked.
	max_tries : U8
	max_tries = 3

	## A closed lock that opens with `pin`.
	new : Str -> Lock
	new = |pin| Lock.{ pin, tries_left: Lock.max_tries, open: Bool.False }

	## Try a PIN: the right one opens the lock and forgives the wrong ones before
	## it; a wrong one uses up a try. A blocked lock stays blocked.
	enter : Lock, Str -> Lock
	enter = |lock, pin|
		if lock.tries_left == 0 {
			lock
		} else if pin == lock.pin {
			Lock.{ pin: lock.pin, tries_left: Lock.max_tries, open: Bool.True }
		} else {
			Lock.{ pin: lock.pin, tries_left: lock.tries_left - 1, open: Bool.False }
		}

	close : Lock -> Lock
	close = |lock| Lock.{ pin: lock.pin, tries_left: lock.tries_left, open: Bool.False }

	## A new PIN, only while the lock is open, and only one of 4 to 8 digits.
	change_pin : Lock, Str -> Try(Lock, [Closed, BadPin])
	change_pin = |lock, pin|
		if !lock.open {
			Err(Closed)
		} else if !Lock.is_good_pin(pin) {
			Err(BadPin)
		} else {
			Ok(Lock.{ pin, tries_left: lock.tries_left, open: lock.open })
		}

	is_good_pin : Str -> Bool
	is_good_pin = |pin| {
		bytes = pin.to_utf8()
		bytes.len() >= 4 and bytes.len() <= 8 and bytes.all(|b| b >= '0' and b <= '9')
	}

	## All anyone outside learns about a lock.
	status : Lock -> [Open, Closed(U8), Blocked]
	status = |lock|
		if lock.open {
			Open
		} else if lock.tries_left == 0 {
			Blocked
		} else {
			Closed(lock.tries_left)
		}
}

expect Lock.new("1234").status() == Closed(3)
expect Lock.new("1234").enter("1234").status() == Open
expect Lock.new("1234").enter("0000").status() == Closed(2)

# The right PIN forgives the wrong ones before it.
expect Lock.new("1234").enter("0000").enter("1234").close().status() == Closed(3)

# Three wrong in a row block it, and then even the right PIN doesn't open it.
expect Lock.new("1234").enter("0").enter("0").enter("0").status() == Blocked
expect Lock.new("1234").enter("0").enter("0").enter("0").enter("1234").status() == Blocked

expect Lock.new("1234").change_pin("5678") == Err(Closed)
expect Lock.new("1234").enter("1234").change_pin("56") == Err(BadPin)
expect Lock.new("1234").enter("1234").change_pin("12ab") == Err(BadPin)
expect
	match Lock.new("1234").enter("1234").change_pin("5678") {
		Ok(changed) => changed.close().enter("1234").status() == Closed(2) and changed.close().enter("5678").status() == Open
		Err(_) => Bool.False
	}
