app [main!] { cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst" }

## roc-qt: build, run and develop Qt apps on the roc-qt platform.
##
##     roc cli/roc-qt.roc -- <command> [args]
##     roc build cli/roc-qt.roc --output=roc-qt.exe   (then: roc-qt <command>)
##
## Run it anywhere inside the roc-qt-bridge folder (or set ROC_QT_HOME).
## Needs MSVC 2022 (VS 17.x) with CMake and Ninja, Qt 6 (ROC_QT_PREFIX,
## default: ..\tools\qtenv\Library next to the bridge) and `roc` on PATH.

import cli.Cmd
import cli.Env
import cli.OsStr
import cli.Path
import cli.Stderr
import cli.Stdout

usage =
	\\Usage: roc-qt <command> [args]
	\\
	\\  new <dir>             Create an app: <dir>/main.roc and <dir>/qml/Main.qml
	\\  build <app> [--opt=dev|speed|size]
	\\                        Check the QML, then build <app>/build/<name>.exe
	\\                        (and host.lib if missing)
	\\  run <app> [--opt=..]  Build and run
	\\  dev <app> [--opt=dev] Run with hot reload (Roc and QML)
	\\  types <app>           Describe the Roc objects to QML editors (run and dev do too)
	\\  test <app>            roc test the app
	\\  ui-test <app> [tests] Run its UI tests (<app>/tests/*.scm) without a window
	\\  host [--clean]        Build the C++ hosts into platform/targets*/x64win
	\\  glue                  Regenerate host/src/generated/roc_platform_abi.h
	\\
	\\<app> is an app's folder (with main.roc) or its .roc file.
	\\

Settings : { root : Str, qt : Str }

main! : List(OsStr.OsStr) => Try({}, [Exit(I32)])
main! = |raw_args| {
	args = raw_args.map(|arg| arg.display()).keep_if(|arg| arg != "--")
	match run_command!(args) {
		Ok({}) => Ok({})
		Err(Usage) => {
			Stderr.line!(usage) ?? {}
			Err(Exit(2))
		}
		Err(ExitedWith(code)) => Err(Exit(code))
		Err(problem) => {
			Stderr.line!("roc-qt: ${describe(problem)}") ?? {}
			Err(Exit(1))
		}
	}
}

describe = |problem|
	match problem {
		NotInBridge => "run inside the roc-qt-bridge folder, or set ROC_QT_HOME"
		QtNotFound(path) => "Qt 6 not found at ${path}; set ROC_QT_PREFIX to a Qt 6 prefix (with lib\\cmake\\Qt6)"
		Msvc2022NotFound => "MSVC 2022 (VS 17.x with the C++ tools) not found"
		Problems => "the app has problems (see above)"
		GlueSpecNotFound(path) => "no glue spec at ${path}; clone roc-lang/roc at the tag of your `roc version` there, or set ROC_QT_GLUE_SPEC to its src\\glue\\src\\CGlue.roc"
		OtherDrive(root) => "Roc needs a relative path to the platform, so the app must be on the same drive as ${root}"
		AppNotFound(path) => "no Roc app at ${path}"
		AlreadyExists(path) => "${path} already exists"
		ChildFailed(step, status) => "${step} failed (${status})"
		other => Str.inspect(other)
	}

run_command! = |args|
	match args {
		["new", dir] => new_app!(dir)
		["build", app_arg, .. as rest] => {
			settings = settings!()?
			target = resolve_app!(app_arg)?
			check_qml!(settings, target)?
			build!(settings, target, opt_of(rest))
		}
		["run", app_arg, .. as rest] => {
			settings = settings!()?
			target = resolve_app!(app_arg)?
			match check_qml!(settings, target) {
				Err(Problems) => Stderr.line!("roc-qt: the app has problems (see above); running anyway")?
				other => other?
			}
			build!(settings, target, opt_of(rest))?
			run_app!(settings, target)
		}
		["dev", app_arg, .. as rest] => {
			settings = settings!()?
			dev!(settings, resolve_app!(app_arg)?, opt_of_or(rest, "dev"))
		}
		["types", app_arg] => {
			settings = settings!()?
			types!(settings, resolve_app!(app_arg)?)
		}
		["ui-test", app_arg] => {
			target = resolve_app!(app_arg)?
			ui_test!(settings!()?, target, "${target.dir}\\tests")
		}
		["ui-test", app_arg, tests] => ui_test!(settings!()?, resolve_app!(app_arg)?, Path.absolute!(Path.utf8(tests))?.display())
		["test", app_arg] => {
			target = resolve_app!(app_arg)?
			ran = Cmd.new("roc").args(["test", OsStr.from_str(target.main)]).inherit_stdio().run!()?
			check_exit(ran.status, "roc test")
		}
		["host"] => build_host!(settings!()?, Bool.False)
		["host", "--clean"] => build_host!(settings!()?, Bool.True)
		["glue"] => glue!(settings!()?)
		_ => Err(Usage)
	}

opt_of = |rest| opt_of_or(rest, "speed")

opt_of_or = |rest, default|
	match rest {
		[flag] if flag.starts_with("--opt=") => flag.drop_prefix("--opt=")
		_ => default
	}

## Path.parent doesn't split Windows paths, so this does.
parent_dir = |dir| (dir.split_last("\\") ?? { before: dir, after: "" }).before

expect parent_dir("C:\\a\\b") == "C:\\a"

env_or! = |name, default| Env.var_str!(OsStr.from_str(name)) ?? default

exists! = |path| Path.exists!(Path.utf8(path)) ?? Bool.False

## The bridge root: ROC_QT_HOME, or the nearest folder up from the working
## directory with platform/main.roc and host/CMakeLists.txt.
settings! = || {
	root = match Env.var_str!("ROC_QT_HOME") {
		Ok(home) => home
		Err(_) => find_root!(Env.cwd!()?.display())?

	}
	parent = parent_dir(root)
	qt = env_or!("ROC_QT_PREFIX", "${parent}\\tools\\qtenv\\Library")
	if !exists!("${qt}\\lib\\cmake\\Qt6") return Err(QtNotFound(qt))
	Ok({ root, qt })
}

find_root! = |dir| {
	if exists!("${dir}\\platform\\main.roc") and exists!("${dir}\\host\\CMakeLists.txt") return Ok(dir)
	up = parent_dir(dir)
	if up == dir or up.is_empty() Err(NotInBridge) else find_root!(up)
}

## `<dir>` (with main.roc) or `<file>.roc`; the exe is named after the folder
## for main.roc, else after the file.
resolve_app! = |arg| {
	given = Path.absolute!(Path.utf8(arg))?.display()
	main = if given.ends_with(".roc") given else "${given}\\main.roc"
	if !exists!(main) return Err(AppNotFound(main))
	{ before: dir, after: file } = main.split_last("\\") ?? { before: ".", after: main }
	name = if file == "main.roc" (dir.split_last("\\") ?? { before: "", after: "app" }).after else file.drop_suffix(".roc")
	Ok({ dir, main, name, exe: "${dir}\\build\\${name}.exe" })
}

## The environment of a VS 2022 developer prompt: `vcvars64.bat` then `set`.
## (VS 18's vcvars doesn't work here, so the lookup is pinned to 17.x.)
msvc_env! = || {
	program_files = Env.var_str!("ProgramFiles(x86)")?
	vswhere = "${program_files}\\Microsoft Visual Studio\\Installer\\vswhere.exe"
	found = Cmd.new(OsStr.from_str(vswhere))
		.args(["-latest", "-version", "[17.0,18.0)", "-products", "*", "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"])
		.capture!()?
	vs = found.trim()
	if vs.is_empty() return Err(Msvc2022NotFound)
	vcvars = "${vs}\\VC\\Auxiliary\\Build\\vcvars64.bat"
	dump = Cmd.new("cmd").args(["/d", "/c", "call", OsStr.from_str(vcvars), ">nul", "&&", "set"]).capture!()?
	Ok(
		dump.split_on("\n").keep_oks(
			|line|
				match line.trim().split_first("=") {
					Ok({ before, after }) => Ok((before, after))
					Err(NotFound) => Err(NotAVariable)
				},
		),
	)
}

## `env` with `dir` put first on PATH.
with_path = |env, dir|
	env.map(
		|(name, value)|
			if name.caseless_ascii_equals("PATH") (name, "${dir};${value}") else (name, value),
	)

to_os = |env| env.map(|(name, value)| (OsStr.from_str(name), OsStr.from_str(value)))

## host.lib and the import libraries it needs, into platform/targets/x64win.
build_host! = |{ root, qt }, clean| {
	build_dir = "${root}\\host\\build"
	if clean and exists!(build_dir) Path.delete_all!(Path.utf8(build_dir))?
	# moc runs while configuring, and needs Qt's DLLs.
	env = to_os(with_path(msvc_env!()?, "${qt}\\bin"))
	configure = Cmd.new("cmake")
		.args(["-S", OsStr.from_str("${root}\\host"), "-B", OsStr.from_str(build_dir), "-G", "Ninja", "-DCMAKE_BUILD_TYPE=Release", OsStr.from_str("-DCMAKE_PREFIX_PATH=${qt}")])
		.envs(env)
		.inherit_stdio()
		.run!()?
	check_exit(configure.status, "cmake configure")?
	built = Cmd.new("cmake").args(["--build", OsStr.from_str(build_dir)]).envs(env).inherit_stdio().run!()?
	check_exit(built.status, "cmake build")
}

host_lib = |root| "${root}\\platform\\targets\\x64win\\host.lib"

build! = |settings, target, opt| {
	if !exists!(host_lib(settings.root)) build_host!(settings, Bool.False)?
	Path.create_all!(Path.utf8("${target.dir}\\build"))?
	built = Cmd.new("roc")
		.args(["build", "--target=x64win", OsStr.from_str("--opt=${opt}"), OsStr.from_str("--output=${target.exe}"), OsStr.from_str(target.main)])
		.inherit_stdio()
		.run!()?
	# roc exits with 2 when the build succeeded with warnings.
	if built.status != Exited(2) check_exit(built.status, "roc build")?
	write_qt_conf!(settings, "${target.dir}\\build")
}

## Qt finds its plugins and QML modules through qt.conf next to the exe.
write_qt_conf! = |{ qt, .. }, dir| {
	forward = qt.replace_each("\\", "/")
	Path.write_utf8!(
		Path.utf8("${dir}\\qt.conf"),
		"[Paths]\nPrefix = ${forward}\nPlugins = ${forward}/lib/qt6/plugins\nQmlImports = ${forward}/lib/qt6/qml\n",
	)
}

## Qt's DLLs come from its prefix; the app finds its QML from the app folder.
run_app! = |{ qt, .. }, target| {
	path = env_or!("PATH", "")
	ran = Cmd.new(OsStr.from_str(target.exe))
		.env("PATH", OsStr.from_str("${qt}\\bin;${path}"))
		.env("ROC_QT_PROJECT", OsStr.from_str(target.dir))
		.env("ROC_QT_TYPES", OsStr.from_str(types_file(target)))
		.env("QT_FORCE_STDERR_LOGGING", "1")
		.cwd(Path.utf8(target.dir))
		.inherit_stdio()
		.run!()?
	match ran.status {
		Exited(0) => Ok({})
		Exited(code) => Err(ExitedWith(code))
		other => Err(ChildFailed(target.name, Str.inspect(other)))
	}
}

## Hot reload: the app is built as a DLL against platform/dev.roc (swapped in
## for the app's platform with `--replace-dep`) and run by roc_qt_dev.exe,
## which rebuilds and swaps it on every .roc save and reloads the QML on every
## .qml save; see docs/hot-reload.md. On Ctrl+Shift+R the dev host exits with
## `restart_exit`: then the C++ host and the app are rebuilt and started again
## with fresh state. A failed rebuild restarts the last good one.
dev! = |settings, target, opt| {
	build_command = build_dev!(settings, target, opt)?
	Stdout.line!("Save a .roc or .qml file to reload. Ctrl+R: rebuild Roc, F5: reload QML, Ctrl+Shift+R: rebuild everything and restart.")?
	dev_loop!(settings, target, build_command)
}

## The dev host (if missing) and the app's DLL; returns the command that built
## the DLL.
build_dev! = |settings, target, opt| {
	if !exists!(dev_exe(settings.root)) build_host!(settings, Bool.False)?
	write_qt_conf!(settings, dev_dir(settings.root))?
	build_command = dev_build_command(settings, target, opt, declared_platform(target.dir, Path.read_utf8!(Path.utf8(target.main))?))
	Path.create_all!(Path.utf8("${target.dir}\\build\\dev"))?
	run_build!(build_command)?
	Ok(build_command)
}

## What QML editors read to complete and check the app's Roc objects; the host
## writes it (host/src/QmlTypes.h).
types_file = |target| "${target.dir}\\build\\roc.qmltypes"

types! = |settings, target| {
	_ = build_dev!(settings, target, "dev")?
	status = launch_dev!(settings, target, ["--app", dev_dll(target), "--docs", target.main, "--types-only"])?
	check_exit(status, "writing the QML types")?
	Stdout.line!("Wrote ${types_file(target)}")?
	Ok({})
}

## Check the QML against the app's current Roc types, and the messages objects
## send each other. The dev host does it: it
## can describe the Roc objects and knows which QML the app loads.
check_qml! = |settings, target| {
	_ = build_dev!(settings, target, "dev")?
	status = launch_dev!(settings, target, ["--app", dev_dll(target), "--docs", target.main, "--types-only", "--check", check_command(settings)])?
	if status == Exited(problems_exit) Err(Problems) else check_exit(status, "checking the QML")
}

problems_exit : I32
problems_exit = 3

## `--unqualified disable`: `model` in a delegate always counts as unqualified.
## `-W 0`: any warning is a failure.
check_command = |{ qt, .. }|
	quoted_line(["${qt}\\lib\\qt6\\bin\\qmllint.exe", "-W", "0", "--unqualified", "disable", "-I", "${qt}\\lib\\qt6\\qml"])

dev_args = |settings, target, build_command| ["--app", dev_dll(target), "--docs", target.main, "--build", quoted_line(build_command), "--watch-roc", target.dir, "--watch-roc", "${settings.root}\\platform", "--check", check_command(settings)]

## Run UI tests (host/src/UiScript.h) in the dev host, which then shows no
## window. Hot reload works in it, so a test can cover that too.
ui_test! = |settings, target, tests| {
	build_command = build_dev!(settings, target, "dev")?
	status = launch_dev!(settings, target, dev_args(settings, target, build_command).concat(["--tests", tests]))?
	check_exit(status, "ui-test")
}

dev_loop! = |settings, target, build_command| {
	status = launch_dev!(settings, target, dev_args(settings, target, build_command))?
	if status != Exited(restart_exit) {
		return match status {
			Exited(0) => Ok({})
			Exited(code) => Err(ExitedWith(code))
			other => Err(ChildFailed("roc_qt_dev", Str.inspect(other)))
		}
	}
	rebuilt = match build_host!(settings, Bool.False) {
		Ok({}) => run_build!(build_command)
		Err(problem) => Err(problem)
	}
	match rebuilt {
		Ok({}) => {}
		Err(problem) => Stderr.line!("roc-qt: ${describe(problem)}; restarting the last good build")?
	}
	dev_loop!(settings, target, build_command)
}

restart_exit : I32
restart_exit = 82

dev_dir = |root| "${root}\\platform\\targets-dev\\x64win"

dev_exe = |root| "${dev_dir(root)}\\roc_qt_dev.exe"

dev_dll = |target| "${target.dir}\\build\\dev\\app.dll"

## The platform the app's header names (`pf: platform "../../platform/main.roc"`).
platform_of = |source|
	match source.split_first("platform \"") {
		Ok({ after, .. }) => (after.split_first("\"") ?? { before: "", after: "" }).before
		Err(NotFound) => ""
	}

expect platform_of("app [main] { pf: platform \"../../platform/main.roc\" }\n") == "../../platform/main.roc"

## `--replace-dep` resolves a path against the working directory, so a
## relative platform path is made absolute from the app's folder.
declared_platform = |app_dir, source| {
	declared = platform_of(source)
	if declared.starts_with("http") declared else "${app_dir}\\${declared.replace_each("/", "\\")}"
}

expect declared_platform("C:\\a\\app", "{ pf: platform \"../p/main.roc\" }") == "C:\\a\\app\\..\\p\\main.roc"

dev_build_command = |{ root, .. }, target, opt, declared| [
	"roc",
	"build",
	"--target=x64win",
	"--opt=${opt}",
	"--output=${dev_dll(target)}",
	"--replace-dep",
	declared,
	"${root}\\platform\\dev.roc",
	target.main,
]

run_build! = |command| {
	(program, args) = match command {
		[first, .. as rest] => (first, rest)
		[] => ("roc", [])
	}
	built = Cmd.new(OsStr.from_str(program)).args(args.map(OsStr.from_str)).inherit_stdio().run!()?
	# roc exits with 2 when the build succeeded with warnings.
	if built.status == Exited(2) Ok({}) else check_exit(built.status, "roc build")
}

## One command line for the dev host's --build (QProcess splits it again).
quoted_line = |command| Str.join_with(command.map(|arg| "\"${arg}\""), " ")

expect quoted_line(["roc", "a b"]) == "\"roc\" \"a b\""

launch_dev! = |{ root, qt }, target, args| {
	path = env_or!("PATH", "")
	ran = Cmd.new(OsStr.from_str(dev_exe(root)))
		.args(args.map(OsStr.from_str))
		.env("PATH", OsStr.from_str("${qt}\\bin;${path}"))
		.env("ROC_QT_PROJECT", OsStr.from_str(target.dir))
		.env("ROC_QT_TYPES", OsStr.from_str(types_file(target)))
		.env("QT_FORCE_STDERR_LOGGING", "1")
		.cwd(Path.utf8(target.dir))
		.inherit_stdio()
		.run!()?
	Ok(ran.status)
}

## Regenerates the host's view of the platform's types with Roc's C glue
## spec, then patches what cl.exe can't compile (`__int128` in RocDec).
glue! = |{ root, .. }| {
	parent = parent_dir(root)
	spec = env_or!("ROC_QT_GLUE_SPEC", "${parent_dir(parent)}\\roc\\src\\glue\\src\\CGlue.roc")
	if !exists!(spec) return Err(GlueSpecNotFound(spec))
	out_dir = "${root}\\host\\src\\generated"
	ran = Cmd.new("roc")
		.args(["glue", OsStr.from_str(spec), OsStr.from_str(out_dir), OsStr.from_str("${root}\\platform\\main.roc")])
		.inherit_stdio()
		.run!()?
	check_exit(ran.status, "roc glue")?
	header = Path.utf8("${out_dir}\\roc_platform_abi.h")
	text = Path.read_utf8!(header)?
	patched = patch_roc_dec(text)
	Path.write_utf8!(header, patched)?
	if patched == text Stdout.line!("glue: RocDec already patched or changed shape; check ${header.display()}")? else Stdout.line!("glue: wrote ${header.display()} (RocDec patched for cl.exe)")?
	Ok({})
}

roc_dec_original = "typedef struct {\n    __int128 num;\n} RocDec;\n"

roc_dec_patched =
	\\/* PATCHED by roc-qt glue: cl.exe has no __int128; same size and alignment. */
	\\#if defined(_MSC_VER) && !defined(__clang__)
	\\typedef struct {
	\\    ROC_ALIGNAS(16) uint64_t num_lo;
	\\    int64_t num_hi;
	\\} RocDec;
	\\#else
	\\typedef struct {
	\\    __int128 num;
	\\} RocDec;
	\\#endif
	\\

patch_roc_dec = |text|
	if text.contains("PATCHED by roc-qt glue") text else text.replace_each(roc_dec_original, roc_dec_patched)

expect patch_roc_dec("a\n${roc_dec_original}b") == "a\n${roc_dec_patched}b"
expect patch_roc_dec(patch_roc_dec(roc_dec_original)) == roc_dec_patched

## A new app next to the platform: main.roc, qml/Main.qml.
new_app! = |dir| {
	settings = settings!()?
	target = Path.absolute!(Path.utf8(dir))?.display()
	if exists!(target) return Err(AlreadyExists(target))
	name = (target.split_last("\\") ?? { before: "", after: "app" }).after
	platform_file = platform_path(settings.root, target)?
	Path.create_all!(Path.utf8("${target}\\qml"))?
	Path.write_utf8!(Path.utf8("${target}\\main.roc"), app_template(platform_file))?
	Path.write_utf8!(Path.utf8("${target}\\qml\\Main.qml"), qml_template(name))?
	Stdout.line!("Created ${target}. Next: roc-qt run ${dir}")?
	Ok({})
}

## The platform as the app header names it. Roc only takes relative paths, so
## the app has to be on the same drive.
platform_path = |root, app_dir| {
	{ up, down } = relative(app_dir.split_on("\\"), root.split_on("\\"))
	if up == app_dir.split_on("\\").len() {
		Err(OtherDrive(root))
	} else {
		Ok(Str.join_with(List.repeat("..", up).concat(down).concat(["platform", "main.roc"]), "/"))
	}
}

## From one folder to another: how many levels up, then which folders down.
relative = |from, to|
	match (from, to) {
		([a, .. as from_rest], [b, .. as to_rest]) if a.caseless_ascii_equals(b) => relative(from_rest, to_rest)
		_ => { up: from.len(), down: to }
	}

expect platform_path("C:\\b", "c:\\b\\examples\\x") == Ok("../../platform/main.roc")
expect platform_path("C:\\p\\b", "C:\\p\\apps\\x") == Ok("../../b/platform/main.roc")
expect platform_path("C:\\b", "D:\\x") == Err(OtherDrive("C:\\b"))

app_template = |platform_file|
	\\app [main] { pf: platform "PLATFORM" }
	\\
	\\import pf.QtObject
	\\import pf.QApp
	\\
	\\## Where `Counter` gets its messages: `slots.send!(counter, Reset)` from any
	\\## other object.
	\\counter = QtObject.address(Counter)
	\\
	\\## The state; the record a QML `Counter` sees (count) unless
	\\## `with_public_props` projects it.
	\\Model : { count : I64 }
	\\
	\\initial : Model
	\\initial = { count: 0 }
	\\
	\\## Each tag in the `match` is a method in QML (`Counter.add(1)`), and each
	\\## tag in a returned list is a signal.
	\\qt_counter = QtObject.create(counter, "/counter")
	\\	.with_slots(
	\\		|{ state, .. }, slot|
	\\			match slot {
	\\				Add(n) => Ok(({ count: state.count + n }, []))
	\\				Reset => Ok(({ count: 0 }, [BackToZero]))
	\\			},
	\\	)
	\\
	\\main = |{}|
	\\	QApp.new({})
	\\		.register(qt_counter.init(QtSingleton(initial)))
	\\		.load_qml("qml/Main.qml")
	\\		.handle_errors(
	\\			|{ object, message, logger, .. }, err|
	\\				match err {
	\\					BadMessage(text) => logger.log_error!("%{object} %{message}: bad message %{text}")
	\\				},
	\\		)
	\\		.run()
	\\
		.replace_each("PLATFORM", platform_file)
		# Templates write %{x} for what Roc would interpolate in a multiline string.
		.replace_each("%{", "$".concat("{"))

qml_template = |name|
	\\import QtQuick
	\\import QtQuick.Controls
	\\import QtQuick.Layouts
	\\
	\\ApplicationWindow {
	\\    width: 320
	\\    height: 200
	\\    visible: true
	\\    title: "NAME"
	\\
	\\    ColumnLayout {
	\\        anchors.centerIn: parent
	\\        Label { text: "Count: " + Counter.count; Accessible.name: text }
	\\        RowLayout {
	\\            Button { text: "+1"; onClicked: Counter.add(1) }
	\\            Button { text: "Reset"; onClicked: Counter.reset() }
	\\        }
	\\    }
	\\
	\\    Connections {
	\\        target: Counter
	\\        function onBackToZero() { console.log("back to zero") }
	\\    }
	\\}
	\\
		.replace_each("NAME", name)

check_exit = |status, step|
	if status == Exited(0) Ok({}) else Err(ChildFailed(step, Str.inspect(status)))
