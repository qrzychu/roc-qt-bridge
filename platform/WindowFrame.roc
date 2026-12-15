import QtValue
import Service

## The frame Windows 11 draws around the app's windows. Does nothing elsewhere.
WindowFrame := [].{
	## Colors are like "#0078D4", or "" for Windows' own; `border` can also be
	## "none". `corners` is "rounded", "small", "square" or "" for Windows' choice.
	set! : { title_bar : Str, title_text : Str, border : Str, corners : Str } => {}
	set! = |{ title_bar, title_text, border, corners }| {
		_ = Service.call!("window-frame", QtValue.encode([title_bar, title_text, border, corners]))
		{}
	}
}
