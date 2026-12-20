import Service
import Slots

## Whether the user has turned off animations in Windows (Settings >
## Accessibility > Visual effects). Movement that isn't needed should stop then.
## Elsewhere the answer is always false.
Motion := [].{
	## Send the object at `address` a message `MotionChanged({ id, answer })` now,
	## and whenever the setting changes. `answer` is true if there should be
	## less motion.
	watch! : Slots.Address([MotionChanged({ id : U64, answer : Bool }), ..others], _), U64 => {}
	watch! = |address, id|
		Service.start!({ service: "motion", object: address.object, path: address.path, tag: "MotionChanged", id, request: [] })

	unwatch! : U64 => {}
	unwatch! = |id| Service.stop!("motion", id)
}
