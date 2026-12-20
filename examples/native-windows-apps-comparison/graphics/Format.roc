import pf.Drawing
import pf.Text

## Numbers as the page shows them. `Text` has the rest (`fixed`, `grouped`).
Format := [].{
	## "Zoom 1.49x, pan -177, 0"
	view : Drawing.View -> Str
	view = |{ x, y, scale_x, .. }| "Zoom ${Text.fixed(scale_x, 2)}x, pan ${Format.whole(x)}, ${Format.whole(y)}"

	whole : F64 -> Str
	whole = |x| (x.round_to_i64_try() ?? 0).to_str()
}

expect Format.whole(-0.2) == "0" and Format.whole(-119.6) == "-120"
expect Format.view(Drawing.at_rest) == "Zoom 1.00x, pan 0, 0"
