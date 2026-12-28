platform ""
	requires {
		main : {} -> { qml : Str, entities : List(Entity) }
	}
	exposes [Clipboard, Devices, Drawing, Entity, Files, Host, Http, Logger, Motion, Pty, QApp, QtBytes, QtCache, QtDateTime, QtList, QtObject, QtValue, QtView, QtWords, SQLite, Service, Slots, Taskbar, Tcp, Telemetry, Text, Token, Translations, WindowFrame]
	packages {}
	provides {
		"roc_qt_describe": describe_for_host,
		"roc_qt_init": init_for_host,
		"roc_qt_invoke": invoke_for_host!,
		"roc_qt_start": start_for_host!,
		"roc_qt_snapshot": snapshot_for_host,
		"roc_qt_restore": restore_for_host,
		"roc_qt_drop": drop_for_host,
	}
	hosted {
		"roc_qt_host_post": Host.post!,
		"roc_qt_host_wait": Host.wait!,
		"roc_qt_log_error": Logger.log_error!,
		"roc_qt_sqlite_execute": SQLite.execute_host!,
		"roc_qt_sqlite_query": SQLite.query_host!,
		"roc_qt_sqlite_start": SQLite.start_host!,
		"roc_qt_sqlite_cancel": SQLite.cancel!,
		"roc_qt_file_write": Files.write_host!,
		"roc_qt_service_call": Service.call!,
		"roc_qt_service_start": Service.start_host!,
		"roc_qt_service_tell": Service.tell!,
		"roc_qt_service_stop": Service.stop!,
		"roc_qt_host_token": Host.token!,
		"roc_qt_host_token_stat": Host.token_stat!,
	}
	## x64win only: `roc-qt host` builds `host.lib` with MSVC + Qt and
	## copies the import libraries below into `targets/x64win`. The host is
	## C++, so it links the real MSVC CRT (msvcrt/vcruntime/msvcprt/ucrt)
	## instead of Roc's minimal `msvc_runtime.lib`.
	targets: {
		inputs_dir: "targets/",
		x64win: {
			inputs: [
				"host.lib",
				app,
				"Qt6Core.lib",
				"Qt6Gui.lib",
				"Qt6Network.lib",
				"Qt6Qml.lib",
				"Qt6Quick.lib",
				"Qt6Sql.lib",
				"msvcrt.lib",
				"vcruntime.lib",
				"msvcprt.lib",
				"ucrt.lib",
				"oldnames.lib",
				"kernel32.lib",
				"user32.lib",
				"shell32.lib",
				"advapi32.lib",
				"ole32.lib",
				"dxgi.lib",
				"iphlpapi.lib",
				"pdh.lib",
				"cfgmgr32.lib",
				"hid.lib",
			],
		},
		## Linux with glibc. Roc's linker adds nothing by itself, so this is the
		## whole link line, in the order GCC uses: the C startup files, the host,
		## the app, the shared libraries. CMake copies them next to libhost.a.
		x64glibc: {
			inputs: [
				"Scrt1.o",
				"crti.o",
				"crtbeginS.o",
				"libhost.a",
				app,
				"libQt6Core.so",
				"libQt6Gui.so",
				"libQt6Network.so",
				"libQt6Qml.so",
				"libQt6Quick.so",
				"libQt6Sql.so",
				"libstdc++.so.6",
				"libm.so.6",
				"libgcc_s.so.1",
				"libc.so.6",
				"libc_nonshared.a",
				"crtendS.o",
				"crtn.o",
			],
		},
	}

import QtBytes
import QtCache
import QtDateTime
import QtList
import QtObject
import QtValue
import QtView
import QtWords
import QApp
import Entity
import Slots
import Logger
import Host
import Files
import Service
import Clipboard
import Http
import Tcp
import Telemetry
import Devices
import Pty
import Drawing
import WindowFrame
import Motion
import Taskbar
import Translations
import Token
import SQLite
import Text
import Bridge

# Everything provided lives in Bridge.roc, shared with the dev header (dev.roc).

init_for_host : {} -> Box(Bridge.App)
init_for_host = |{}| Box.box(main({}))

describe_for_host : Box(Bridge.App) -> { qml : Str, objects : List(Bridge.ObjectInfo) }
describe_for_host = |boxed| Bridge.describe(boxed)

invoke_for_host! : Box(Bridge.App), U64, List(QtValue.Node), Bool => Bridge.Invoked
invoke_for_host! = |boxed, index, message, told| Bridge.invoke!(boxed, index, message, told)

start_for_host! : Box(Bridge.App), Bool => Box(Bridge.App)
start_for_host! = |boxed, services| Bridge.start!(boxed, services)

snapshot_for_host : Box(Bridge.App) -> List(Bridge.Snapshot)
snapshot_for_host = |boxed| Bridge.snapshot(boxed)

restore_for_host : Box(Bridge.App), List(Bridge.Snapshot) -> { qapp : Box(Bridge.App), restored : Bool }
restore_for_host = |boxed, snapshots| Bridge.restore(boxed, snapshots)


drop_for_host : Box(Bridge.App) -> {}
drop_for_host = Bridge.drop