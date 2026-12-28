import QtValue
import Service

## Progress on the app's button in the taskbar, for all its windows. Only on
## Windows; does nothing elsewhere.
Taskbar := [].{
	## From 0 to 1. `Paused` is yellow and `Failed` red; `Busy` is for work that
	## doesn't know how far it is.
	Progress : [None, Normal(F64), Paused(F64), Failed(F64), Busy]

	## Cheap to call often: nothing happens if it is what is there already.
	show! : Progress => {}
	show! = |progress| {
		request = match progress {
			None => [Tag("none", 0)]
			Normal(part) => [Tag("normal", 1), QtValue.float(part)]
			Paused(part) => [Tag("paused", 1), QtValue.float(part)]
			Failed(part) => [Tag("error", 1), QtValue.float(part)]
			Busy => [Tag("busy", 0)]
		}
		_ = Service.call!("taskbar", request)
		{}
	}
}
