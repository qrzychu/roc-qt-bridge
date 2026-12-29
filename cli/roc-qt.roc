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
import cli.Duration
import cli.Env
import cli.OsStr
import cli.Path
import cli.Stderr
import cli.Stdout
import I18n

usage =
	\\Usage: roc-qt <command> [args]
	\\
	\\  new <dir>             Create an app: <dir>/main.roc and <dir>/qml/Main.qml
	\\  build <app> [--opt=dev|speed|size]
	\\                        Check the QML, then build <app>/build/<name>.exe
	\\                        (and host.lib if missing)
	\\                        with the Qt DLLs it needs next to it, so the exe also
	\\                        starts from Explorer on this computer
	\\  run <app> [--opt=..]  Build and run
	\\  dev <app> [--opt=dev] Run with hot reload (Roc and QML)
	\\  package <app> [--console] [--no-ffmpeg] [--name=<name>]
	\\                        Make <app>/build/package/<name>: the app with the part of Qt
	\\                        it needs, to zip and run on another Windows x64 computer.
	\\                        --console keeps the console window (to see the log),
	\\                        --no-ffmpeg leaves out Qt Multimedia's ffmpeg (GPL)
	\\                        --name=<name> names the exe <name>.exe (default: the app's)
	\\  types <app>           Describe the Roc objects to QML editors (run and dev do too)
	\\  translations <app>    Make Tr.roc, qml/Tr.qml and the translations Qt loads from
	\\                        <app>/i18n/*.txt (build, run, dev and ui-test do too)
	\\  test <app>            roc test the app
	\\  ui-test <app> [tests] Run its UI tests (<app>/tests/*.scm) without a window
	\\  ui-test <app> <tests> --opt=speed   The same with an optimised build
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
		NotFound(what, folder) => "${what} not found in ${folder}"
		DllsNotFound(names, folders) => "these DLLs are not in Windows (System32) and not in ${Str.join_with(folders, ", ")}:\n  ${Str.join_with(names, "\n  ")}"
		QmlNotInFolder(main) => "${main}: the QML file of `load_qml` has to be in a folder, like qml/Main.qml, to be packaged"
		PathsOfThisComputer(files) => "these files of the package name folders of this computer: ${Str.join_with(files, ", ")}"
		BadPackageName(name) => "--name=${name}: the exe's name can't be empty, have \\ / : * ? \" < > | in it, or end in a dot or a space"
		SameFileTwice(path) => "two QML modules have a file ${path}: the package can't hold both"
		PackageCheckFailed(status) => "the package does not pass its check (see PROBLEM above; ${status}). It is left in place to look at."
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
			ui_test!(settings!()?, target, "${target.dir}\\tests", "dev")
		}
		["ui-test", app_arg, tests, .. as rest] => ui_test!(settings!()?, resolve_app!(app_arg)?, Path.absolute!(Path.utf8(tests))?.display(), opt_of_or(rest, "dev"))
		["translations", app_arg] => translate!(settings!()?, resolve_app!(app_arg)?)
		["test", app_arg] => {
			target = resolve_app!(app_arg)?
			translate!(settings!()?, target)?
			ran = Cmd.new("roc").args(["test", OsStr.from_str(target.main)]).inherit_stdio().run!()?
			check_exit(ran.status, "roc test")
		}
		["package", app_arg, .. as flags] => package!(settings!()?, resolve_app!(app_arg)?, flags)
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
	paths = app_paths(given)
	if !exists!(paths.main) return Err(AppNotFound(paths.main))
	Ok({ dir: paths.dir, main: paths.main, name: paths.name, exe: "${paths.dir}\\build\\${paths.name}.exe" })
}

## The app's main file, folder and name from the absolute path given. A folder
## may end in a separator (tab completion adds one): the name is still the
## folder's, not "" (which made `build\.exe`).
app_paths = |given| {
	path = without_trailing_separators(given.replace_each("/", "\\"))
	main = if path.ends_with(".roc") path else "${path}\\main.roc"
	{ before: dir, after: file } = main.split_last("\\") ?? { before: ".", after: main }
	name = if file == "main.roc" (dir.split_last("\\") ?? { before: "", after: "app" }).after else file.drop_suffix(".roc")
	{ dir, main, name }
}

without_trailing_separators = |path| if path.ends_with("\\") without_trailing_separators(path.drop_suffix("\\")) else path

expect app_paths("C:\\a\\system-monitor\\") == { dir: "C:\\a\\system-monitor", main: "C:\\a\\system-monitor\\main.roc", name: "system-monitor" }
expect app_paths("C:\\a\\todos/") == { dir: "C:\\a\\todos", main: "C:\\a\\todos\\main.roc", name: "todos" }
expect app_paths("C:\\a\\todos") == { dir: "C:\\a\\todos", main: "C:\\a\\todos\\main.roc", name: "todos" }
expect app_paths("C:\\a\\b\\counter.roc") == { dir: "C:\\a\\b", main: "C:\\a\\b\\counter.roc", name: "counter" }

## The environment of a VS 2022 developer prompt: `vcvars64.bat` then `set`.
## (VS 18's vcvars doesn't work here, so the lookup is pinned to 17.x.)
vs_path! = || {
	program_files = Env.var_str!("ProgramFiles(x86)")?
	vswhere = "${program_files}\\Microsoft Visual Studio\\Installer\\vswhere.exe"
	found = Cmd.new(OsStr.from_str(vswhere))
		.args(["-latest", "-version", "[17.0,18.0)", "-products", "*", "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"])
		.capture!()?
	vs = found.trim()
	if vs.is_empty() Err(Msvc2022NotFound) else Ok(vs)
}

msvc_env! = || {
	vs = vs_path!()?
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
	write_qt_conf!(settings, "${target.dir}\\build")?
	place_dlls!(settings, target)
}

## The QML modules with C++ that the host builds (RocQt.Audio).
our_modules = |root| "${root}\\platform\\targets\\qml"

## Qt finds its plugins and QML modules through qt.conf next to the exe.
write_qt_conf! = |{ qt, root }, dir| {
	forward = qt.replace_each("\\", "/")
	Path.write_utf8!(
		Path.utf8("${dir}\\qt.conf"),
		"[Paths]\nPrefix = ${forward}\nPlugins = ${forward}/lib/qt6/plugins\nQmlImports = ${forward}/lib/qt6/qml, ${our_modules(root).replace_each("\\", "/")}\nTranslations = ${forward}/share/qt6/translations\n",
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
	translate!(settings, target)?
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

## The app's texts, from `<app>/i18n/<language>.txt` (cli/I18n.roc): writes
## Tr.roc next to main.roc, Tr.qml in the QML folder (and its line in the
## qmldir), and the `app_<language>.qm` files Qt loads, in the QML folder's
## i18n. A file is only written when it changes. Nothing without the folder.
translate! = |{ qt, .. }, target| {
	dir = "${target.dir}\\i18n"
	if !exists!(dir) return Ok({})
	var $languages = []
	for name in names_in!(dir)? {
		if name.ends_with(".txt") {
			language = name.drop_suffix(".txt")
			parsed = I18n.parse(name, Path.read_utf8!(Path.utf8("${dir}\\${name}"))?)
			$languages = $languages.append({ language, entries: parsed.entries, problems: parsed.problems })
		}
	}
	source = match $languages.find_first(|found| found.language == "en") {
		Ok(found) => found
		Err(_) => return Err(NotFound("en.txt, the texts in English that the other languages translate,", dir))
	}
	others = $languages.keep_if(|found| found.language != "en")
	problems = $languages
		.fold([], |all, found| all.concat(found.problems))
		.concat(I18n.problems(source.entries, others.map(|found| { language: found.language, entries: found.entries })))
	if !problems.is_empty() {
		for problem in problems {
			Stderr.line!("${dir}\\${problem}")?
		}
		return Err(Problems)
	}
	qml = app_qml_dir!(target)?
	names = ["en"].concat(others.map(|found| found.language))
	_ = write_changed!("${target.dir}\\Tr.roc", I18n.roc_module(source.entries, names))?
	_ = write_changed!("${qml.dir}\\Tr.qml", I18n.qml_singleton(source.entries))?
	add_singleton!(qml.dir)?

	ts_dir = "${target.dir}\\build\\i18n"
	qm_dir = "${qml.dir}\\i18n"
	Path.create_all!(Path.utf8(ts_dir))?
	Path.create_all!(Path.utf8(qm_dir))?
	lrelease = "${qt}\\lib\\qt6\\bin\\lrelease.exe"
	if !exists!(lrelease) return Err(NotFound("lrelease.exe", "${qt}\\lib\\qt6\\bin"))
	for found in [source].concat(others) {
		ts = "${ts_dir}\\app_${found.language}.ts"
		qm = "${qm_dir}\\app_${found.language}.qm"
		changed = write_changed!(ts, I18n.ts_file(found.language, source.entries, found.entries))?
		if changed or !exists!(qm) {
			ran = Cmd.new(OsStr.from_str(lrelease))
				.args(["-idbased", "-silent", OsStr.from_str(ts), "-qm", OsStr.from_str(qm)])
				.env("PATH", OsStr.from_str("${qt_bin(qt)};${env_or!("PATH", "")}"))
				.run!()?
			if ran.status != Exited(0) return Err(ChildFailed("lrelease ${ts}: ${ran.stdout_utf8_lossy()}${ran.stderr_utf8_lossy()}", Str.inspect(ran.status)))
		}
	}
	# A language whose file went.
	for name in names_in!(qm_dir)? {
		if name.starts_with("app_") and name.ends_with(".qm") and !List.contains(names, name.drop_prefix("app_").drop_suffix(".qm")) {
			Path.delete!(Path.utf8("${qm_dir}\\${name}"))?
		}
	}
	Ok({})
}

## Qt's catalogs of its own texts (qtbase, qtdeclarative) in each language the
## app has texts in, that Qt has; none for an app without an i18n folder.
qt_translations! = |qt, target| {
	dir = "${target.dir}\\i18n"
	if !exists!(dir) return Ok([])
	from = "${qt}\\share\\qt6\\translations"
	var $files = []
	for name in names_in!(dir)? {
		if name.ends_with(".txt") {
			language = name.drop_suffix(".txt")
			for catalog in ["qtbase", "qtdeclarative"] {
				file = "${from}\\${catalog}_${language}.qm"
				if exists!(file) {
					$files = $files.append(file)
				}
			}
		}
	}
	Ok($files)
}

## Writes `text` to `path` unless it is there already; says whether it wrote.
write_changed! = |path, text| {
	if (Path.read_utf8!(Path.utf8(path)) ?? "") == text return Ok(Bool.False)
	Path.write_utf8!(Path.utf8(path), text)?
	Ok(Bool.True)
}

## Tr.qml is a singleton, so the qmldir of the QML folder names it. Without a
## qmldir, the one the host would write (host/src/QmlTypes.cpp) with this line.
add_singleton! = |qml_dir| {
	qmldir = "${qml_dir}\\qmldir"
	line = "singleton Tr Tr.qml"
	content = Path.read_utf8!(Path.utf8(qmldir)) ?? ""
	if content.contains(line) return Ok({})
	start = if content.is_empty() {
		"# The app's Roc objects for the QML tools, and the row types of its lists\n# (see roc-qt types).\ntypeinfo ../build/roc.qmltypes\nimport Roc\n# `Drawing` is an Item.\ndepends QtQuick\n"
	} else if content.ends_with("\n") {
		content
	} else {
		"${content}\n"
	}
	Path.write_utf8!(Path.utf8(qmldir), "${start}# The app's texts (roc-qt translations).\n${line}\n")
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
check_command = |{ qt, root }|
	quoted_line(["${qt}\\lib\\qt6\\bin\\qmllint.exe", "-W", "0", "--unqualified", "disable", "-I", "${qt}\\lib\\qt6\\qml", "-I", our_modules(root)])

## `--watch-i18n` and `--translate`: a save in the app's i18n folder makes the
## texts again, as `roc-qt translations` does, and the window shows them.
dev_args = |settings, target, build_command| ["--app", dev_dll(target), "--docs", target.main, "--build", quoted_line(build_command), "--watch-roc", target.dir, "--watch-roc", "${settings.root}\\platform", "--check", check_command(settings), "--watch-i18n", "${target.dir}\\i18n", "--translate", translate_command(settings, target)]

translate_command = |{ root, .. }, target| quoted_line(["roc", "${root}\\cli\\roc-qt.roc", "--", "translations", target.dir])

## Run UI tests (host/src/UiScript.h) in the dev host, which then shows no
## window. Hot reload works in it, so a test can cover that too.
ui_test! = |settings, target, tests, opt| {
	build_command = build_dev!(settings, target, opt)?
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
		Ok({}) =>
			match translate!(settings, target) {
				Ok({}) => run_build!(build_command)
				Err(problem) => Err(problem)
			}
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
		# For the CLI the dev host runs (`--translate`), also for an app outside the bridge.
		.env("ROC_QT_HOME", OsStr.from_str(root))
		.env("ROC_QT_TYPES", OsStr.from_str(types_file(target)))
		.env("QT_FORCE_STDERR_LOGGING", "1")
		.cwd(Path.utf8(target.dir))
		.inherit_stdio()
		.run!()?
	Ok(ran.status)
}

## Regenerates the host's view of the platform's types with Roc's C glue
## spec, then patches what cl.exe can't compile: `__int128` in RocDec, and a
## payload member named `bool` (the `Bool` variant of `QtValue.Node`).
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
	dec_patched = patch_roc_dec(text)
	patched = patch_bool_member(dec_patched)
	Path.write_utf8!(header, patched)?
	if dec_patched == text Stdout.line!("glue: RocDec already patched or changed shape; check ${header.display()}")? else Stdout.line!("glue: wrote ${header.display()} (RocDec patched for cl.exe)")?
	if patched != dec_patched Stdout.line!("glue: renamed the payload member `bool` to `bool_field`")?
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

## CGlue names a payload member after its tag, and renames C keywords (`int`
## becomes `int_field`) but not `bool`, which C++ and C23 have: `bool bool;`
## doesn't compile. It becomes `bool_field`, as CGlue would name it.
patch_bool_member = |text|
	text
		.replace_each("    bool bool;\n", "    bool bool_field; /* PATCHED by roc-qt glue: `bool` is a keyword */\n")
		.replace_each("payload.bool ", "payload.bool_field ")
		.replace_each("payload.bool;", "payload.bool_field;")

expect patch_bool_member("    bool bool;\n    out.payload.bool = payload;\n    return value->payload.bool;\n") == "    bool bool_field; /* PATCHED by roc-qt glue: `bool` is a keyword */\n    out.payload.bool_field = payload;\n    return value->payload.bool_field;\n"
expect patch_bool_member("    bool many;\n") == "    bool many;\n"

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
	\\## Where `Counter` gets its messages: `outbox.send!(counter, Reset)` from any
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
	\\		.run()
	\\
		.replace_each("PLATFORM", platform_file)
		# Templates write %{x} for what Roc would interpolate in a multiline string.
		.replace_each("%{", "$".concat("{"))

qml_template = |name|
	\\import QtQuick
	\\import QtQuick.Controls.FluentWinUI3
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

# ---- What an app needs from Qt: for `build` (DLLs next to the exe) and `package` ----

## Where things are in a Qt prefix, as conda-forge lays it out.
qt_bin = |qt| "${qt}\\bin"

qt_plugins = |qt| "${qt}\\lib\\qt6\\plugins"

qt_qml = |qt| "${qt}\\lib\\qt6\\qml"

file_name = |path| {
	windows = path.replace_each("/", "\\")
	(windows.split_last("\\") ?? { before: "", after: windows }).after
}

expect file_name("C:\\a/b\\c.dll") == "c.dll"

lower = |text| text.with_ascii_lowercased()

is_dll = |name| lower(name).ends_with(".dll")

## The names in a folder.
names_in! = |dir| Ok(Path.list!(Path.utf8(dir))?.map(|entry| file_name(entry.display())))

## Every file under `dir`, as paths from `dir` on.
files_under! = |dir, prefix| {
	var $files = []
	for name in names_in!(dir)? {
		if Path.is_dir!(Path.utf8("${dir}\\${name}"))? {
			$files = $files.concat(files_under!("${dir}\\${name}", "${prefix}${name}\\")?)
		} else {
			$files = $files.append("${prefix}${name}")
		}
	}
	Ok($files)
}

## dumpbin and editbin, and where the MSVC runtime DLLs are. No vcvars: this
## has to be quick.
msvc_tools! = |qt| {
	vs = vs_path!()?
	aux = "${vs}\\VC\\Auxiliary\\Build"
	tools_version = (Path.read_utf8!(Path.utf8("${aux}\\Microsoft.VCToolsVersion.default.txt")) ?? "").trim()
	redist_version = (Path.read_utf8!(Path.utf8("${aux}\\Microsoft.VCRedistVersion.default.txt")) ?? "").trim()
	bin = "${vs}\\VC\\Tools\\MSVC\\${tools_version}\\bin\\Hostx64\\x64"
	if !exists!("${bin}\\dumpbin.exe") return Err(NotFound("dumpbin.exe", bin))
	redist = "${vs}\\VC\\Redist\\MSVC\\${redist_version}\\x64"
	from_vs = ["${redist}\\Microsoft.VC143.CRT", "${redist}\\Microsoft.VC143.OpenMP"]
	# The app's C++ was built with this MSVC and Qt with another: the newer
	# runtime serves both.
	in_qt = "${qt_bin(qt)}\\vcruntime140.dll"
	qt_version = if exists!(in_qt) file_version!(in_qt) else "0"
	runtime_dirs = if version_at_least(version_of(qt_version), version_of(redist_version)) [qt_bin(qt)].concat(from_vs) else from_vs.append(qt_bin(qt))
	Ok({ dumpbin: "${bin}\\dumpbin.exe", editbin: "${bin}\\editbin.exe", runtime_dirs })
}

file_version! = |path|
	Cmd.new("powershell")
		.args(["-NoProfile", "-Command", OsStr.from_str("(Get-Item -LiteralPath '${path}').VersionInfo.FileVersionRaw.ToString()")])
		.capture!() ?? "0"

version_of = |text| text.trim().split_on(".").map(|part| U64.from_str(part) ?? 0)

version_at_least = |a, b|
	match (a, b) {
		([x, .. as xs], [y, .. as ys]) => if x == y version_at_least(xs, ys) else x > y
		(_, []) => Bool.True
		([], _) => Bool.False
	}

expect version_at_least(version_of("14.52.37029.0\r\n"), version_of("14.44.35112"))
expect !version_at_least(version_of("14.44"), version_of("14.44.35112"))

## The DLLs each file imports, from its import tables.
dependents! = |tools, files| {
	var $all = []
	for chunk in files.chunks_of(30) {
		ran = Cmd.new(OsStr.from_str(tools.dumpbin)).args(["/nologo", "/dependents"].concat(chunk.map(OsStr.from_str))).run!()?
		parsed = parse_dependents(ran.stdout_utf8_lossy())
		if ran.status != Exited(0) or parsed.len() != chunk.len() return Err(ChildFailed("dumpbin /dependents ${Str.join_with(chunk, " ")}", Str.inspect(ran.status)))
		$all = $all.concat(parsed)
	}
	Ok($all)
}

parse_dependents = |text|
	text.split_on("Dump of file ").drop_first(1).map(
		|section|
			section.split_on("\n").drop_first(1).map(|line| line.trim()).keep_if(|line| is_dll(line) and !line.contains(" ")),
	)

expect parse_dependents("\nDump of file a.exe\n\nFile Type: EXECUTABLE IMAGE\n\n  Image has the following dependencies:\n\n    Qt6Core.dll\r\n    KERNEL32.dll\n\nDump of file b.dll\n\n  Summary\n") == [["Qt6Core.dll", "KERNEL32.dll"], []]

## Part of every Windows 10 and 11.
is_system_dll = |name| name.starts_with("api-ms-win-") or name.starts_with("ext-ms-") or name == "ucrtbase.dll"

## Not part of Windows, though often installed.
is_vc_runtime = |name| ["vcruntime140", "msvcp140", "concrt140", "vcomp140", "vccorlib140"].any(|start| name.starts_with(start))

first_existing! = |dirs, name| {
	for dir in dirs {
		if exists!("${dir}\\${name}") return Ok("${dir}\\${name}")
	}
	Err(NotThere)
}

## Every DLL the `roots` need that Windows doesn't have, and what those need.
## A DLL counts as part of Windows if it isn't in Qt's folder and is in System32.
dll_closure! = |qt, tools, roots| {
	system32 = "${env_or!("SystemRoot", "C:\\Windows")}\\System32"
	var $found = []
	var $seen = []
	var $missing = []
	var $todo = roots
	while !$todo.is_empty() {
		needs = dependents!(tools, $todo)?
		var $next = []
		for (file, names) in List.map2($todo, needs, |file, names| (file, names)) {
			for name in names {
				key = lower(name)
				if !is_system_dll(key) and !List.contains($seen, key) {
					$seen = $seen.append(key)
					dirs = if is_vc_runtime(key) tools.runtime_dirs else [qt_bin(qt)]
					match first_existing!(dirs, name) {
						Ok(path) => {
							$found = $found.append({ name, path })
							$next = $next.append(path)
						}
						Err(NotThere) => {
							if is_vc_runtime(key) or !exists!("${system32}\\${name}") {
								$missing = $missing.append("${name} (needed by ${file})")
							}
						}
					}
				}
			}
		}
		$todo = $next
	}
	if $missing.is_empty() Ok($found) else Err(DllsNotFound($missing, [qt_bin(qt)].concat(tools.runtime_dirs)))
}

## Qt loads plugins by name while it runs, so no file says which ones an app
## needs. This says it, by the Qt library that loads them. Left out on purpose:
## the SQL drivers for other databases, the OpenSSL TLS backend (Windows' own,
## schannel, is there), and what only tools use (qmltooling, designer).
## qoffscreen is for the package check, which shows no window.
plugins_for! = |qt, dll_names, options| {
	uses = |dll| dll_names.any(|name| lower(name) == dll)
	var $plugins = []
	if uses("qt6gui.dll") {
		$plugins = $plugins.concat(["platforms\\qwindows.dll", "platforms\\qoffscreen.dll"])
		for kind in ["imageformats", "iconengines"] {
			$plugins = $plugins.concat(names_in!("${qt_plugins(qt)}\\${kind}")?.keep_if(is_dll).map(|name| "${kind}\\${name}"))
		}
	}
	if uses("qt6sql.dll") {
		$plugins = $plugins.append("sqldrivers\\qsqlite.dll")
	}
	if uses("qt6network.dll") {
		$plugins = $plugins.concat(["tls\\qschannelbackend.dll", "tls\\qcertonlybackend.dll", "networkinformation\\qnetworklistmanager.dll"])
	}
	if uses("qt6multimedia.dll") {
		$plugins = $plugins.append("multimedia\\windowsmediaplugin.dll")
		if !options.no_ffmpeg {
			$plugins = $plugins.append("multimedia\\ffmpegmediaplugin.dll")
		}
	}
	if uses("qt6widgets.dll") {
		$plugins = $plugins.append("styles\\qmodernwindowsstyle.dll")
	}
	for plugin in $plugins {
		if !exists!("${qt_plugins(qt)}\\${plugin}") return Err(NotFound(plugin, qt_plugins(qt)))
	}
	Ok($plugins)
}

json_str = |chunk, key|
	match chunk.split_first("\"${key}\": \"") {
		Ok({ after, .. }) => (after.split_first("\"") ?? { before: "", after: "" }).before
		Err(_) => ""
	}

## qmlimportscanner's answer: the modules, with their folder ("" if it found none).
scanned_modules = |json|
	json.split_on("{").keep_if(|chunk| json_str(chunk, "type") == "module").map(
		|chunk| { name: json_str(chunk, "name"), dir: json_str(chunk, "path").replace_each("/", "\\"), relative: json_str(chunk, "relativePath").replace_each("/", "\\") },
	)

expect scanned_modules("[ {\n \"name\": \"QtQuick\",\n \"path\": \"C:/q/qml/QtQuick\",\n \"relativePath\": \"QtQuick\",\n \"type\": \"module\"\n }, { \"name\": \"Roc\", \"type\": \"module\" }, { \"name\": \"x.js\", \"type\": \"javascript\" } ]") == [{ name: "QtQuick", dir: "C:\\q\\qml\\QtQuick", relative: "QtQuick" }, { name: "Roc", dir: "", relative: "" }]

## What follows `start` on the lines of a qmldir or a QML file: with
## "import ", the modules it imports.
imports_of = |text, start|
	text.split_on("\n").map(|line| line.trim()).keep_if(|line| line.starts_with(start)).map(
		|line| {
			rest = line.drop_prefix(start).trim()
			(rest.split_first(" ") ?? { before: rest, after: "" }).before
		},
	)

expect imports_of("qml_module A\noptional import A.Fusion auto\n  import QtQuick 2.15\r\nimport A.B\n", "import ") == ["QtQuick", "A.B"]
expect imports_of("optional import A.Fusion auto\n", "optional import ") == ["A.Fusion"]

## What a plain `import QtQuick.Controls` uses: Qt picks by the Windows
## version (11, 10), unless the app names a style.
default_styles = ["QtQuick.Controls.FluentWinUI3", "QtQuick.Controls.Windows"]

## `import QtQuick.Controls` makes every style a possible import. An app uses
## the ones it names and the default ones, and each falls back on others (its
## qmldir imports them).
styles_to_keep! = |qt, styles, named| {
	var $keep = styles.keep_if(|style| List.contains(named, style) or List.contains(default_styles, style))
	var $todo = $keep
	while !$todo.is_empty() {
		var $next = []
		for style in $todo {
			qmldir = Path.read_utf8!(Path.utf8("${qt_qml(qt)}\\${style.replace_each(".", "\\")}\\qmldir")) ?? ""
			for fallback in imports_of(qmldir, "import ") {
				if List.contains(styles, fallback) and !List.contains($keep, fallback) and !List.contains($next, fallback) {
					$next = $next.append(fallback)
				}
			}
		}
		$keep = $keep.concat($next)
		$todo = $next
	}
	Ok($keep)
}

## Whether a qmldir says that the module's QML files are in its DLLs: Qt builds
## its modules (and roc-qt its own) with their `.qml` files and images as
## resources of the plugin, and `prefer :/...` tells the engine to load them
## from there. The loose copies are then for tools only.
prefers_resources = |qmldir| qmldir.split_on("\n").any(|line| line.trim().starts_with("prefer :/"))

expect prefers_resources("module A\nplugin a\nprefer :/qt-project.org/imports/A/\r\nB 6.0 B.qml\n")
expect !prefers_resources("module A\nB 6.0 B.qml\n")

## What a QML module needs in a package. With its QML in its DLLs only the
## qmldir and the DLLs: in Qt's modules that is about 45 of 1030 files. Else
## every file but the modules in its subfolders (the scanner lists those it
## needs) and what only tools read.
module_files! = |dir| {
	qmldir = Path.read_utf8!(Path.utf8("${dir}\\qmldir")) ?? ""
	if prefers_resources(qmldir) {
		Ok({ in_resources: Bool.True, files: names_in!(dir)?.keep_if(|name| name == "qmldir" or is_dll(name)) })
	} else {
		Ok({ in_resources: Bool.False, files: all_module_files!(dir, "")? })
	}
}

## Where a file of a QML module goes in a package. A module whose QML is in
## its DLLs has its qmldir in qml.rcc, where Qt looks for imports
## (`qrc:/qt/qml`), and its DLLs in qt\qml-plugins, where the host tells Qt
## to look for plugins. Another module stays a folder under qt\qml.
module_place = |qml_module, file|
	if !qml_module.in_resources {
		InFolder("qt\\qml\\${qml_module.relative}\\${file}")
	} else if is_dll(file) {
		InFolder("qt\\qml-plugins\\${file}")
	} else {
		InResources("qt/qml/${qml_module.relative.replace_each("\\", "/")}/${file.replace_each("\\", "/")}")
	}

expect module_place({ relative: "QtQuick\\Layouts", in_resources: Bool.True }, "qmldir") == InResources("qt/qml/QtQuick/Layouts/qmldir")
expect module_place({ relative: "QtQuick\\Layouts", in_resources: Bool.True }, "qquicklayoutsplugin.dll") == InFolder("qt\\qml-plugins\\qquicklayoutsplugin.dll")
expect module_place({ relative: "A", in_resources: Bool.False }, "x\\B.qml") == InFolder("qt\\qml\\A\\x\\B.qml")

placed_path = |qml_module, file|
	match module_place(qml_module, file) {
		InFolder(path) => path
		InResources(name) => name
	}

## A resource collection file for rcc: each file under its name in the resources.
qrc_text = |entries| {
	xml = |text| text.replace_each("&", "&amp;").replace_each("<", "&lt;").replace_each(">", "&gt;").replace_each("\"", "&quot;")
	lines = entries.map(|{ name, path }| "<file alias=\"${xml(name)}\">${xml(path.replace_each("\\", "/"))}</file>")
	"<RCC>\n<qresource prefix=\"/\">\n${Str.join_with(lines, "\n")}\n</qresource>\n</RCC>\n"
}

expect qrc_text([{ name: "qml/A&B.qml", path: "C:\\a\\A&B.qml" }]) == "<RCC>\n<qresource prefix=\"/\">\n<file alias=\"qml/A&amp;B.qml\">C:/a/A&amp;B.qml</file>\n</qresource>\n</RCC>\n"

all_module_files! = |dir, prefix| {
	var $files = []
	for name in names_in!(dir)? {
		path = "${dir}\\${name}"
		if Path.is_dir!(Path.utf8(path))? {
			if name != "designer" and !exists!("${path}\\qmldir") {
				$files = $files.concat(all_module_files!(path, "${prefix}${name}\\")?)
			}
		} else if !name.ends_with(".qmltypes") and !name.ends_with(".pdb") and !name.ends_with(".qrc") {
			$files = $files.append("${prefix}${name}")
		}
	}
	Ok($files)
}

## The folder of the app's QML, from `.load_qml("qml/Main.qml")`.
qml_folder = |source|
	match source.split_first("load_qml(\"") {
		Ok({ after, .. }) => {
			file = (after.split_first("\"") ?? { before: "", after: "" }).before
			(file.split_first("/") ?? { before: "", after: "" }).before
		}
		Err(_) => "qml"
	}

expect qml_folder("\t.load_qml(\"ui/Main.qml\")\n") == "ui"
expect qml_folder("\t.load_qml(\"Main.qml\")\n") == ""

app_qml_dir! = |target| {
	folder = qml_folder(Path.read_utf8!(Path.utf8(target.main))?)
	if folder.is_empty() return Err(QmlNotInFolder(target.main))
	dir = "${target.dir}\\${folder}"
	if !exists!(dir) return Err(NotFound(folder, target.dir))
	Ok({ folder, dir })
}

## The modules the app's own QML files import by name.
app_imports! = |qml_dir| {
	var $imports = []
	for file in files_under!(qml_dir, "")?.keep_if(|name| name.ends_with(".qml")) {
		$imports = $imports.concat(imports_of(Path.read_utf8!(Path.utf8("${qml_dir}\\${file}"))?, "import "))
	}
	Ok($imports)
}

## The QML modules of Qt and roc-qt the app uses, with their files: qmlimportscanner reads
## the app's QML and follows the imports of each qml_module it finds.
qml_modules! = |{ qt, root }, qml_dir| {
	scanner = "${qt}\\lib\\qt6\\qmlimportscanner.exe"
	if !exists!(scanner) return Err(NotFound("qmlimportscanner.exe", "${qt}\\lib\\qt6"))
	path = env_or!("PATH", "")
	ran = Cmd.new(OsStr.from_str(scanner))
		.args(["-rootPath", OsStr.from_str(qml_dir), "-importPath", OsStr.from_str(qt_qml(qt)), "-importPath", OsStr.from_str(our_modules(root))])
		.env("PATH", OsStr.from_str("${qt_bin(qt)};${path}"))
		.run!()?
	if ran.status != Exited(0) return Err(ChildFailed("qmlimportscanner: ${ran.stderr_utf8_lossy()}", Str.inspect(ran.status)))
	scanned = scanned_modules(ran.stdout_utf8_lossy())
	styles = imports_of(Path.read_utf8!(Path.utf8("${qt_qml(qt)}\\QtQuick\\Controls\\qmldir")) ?? "", "optional import ")
	kept = styles_to_keep!(qt, styles, app_imports!(qml_dir)?)?
	unused = styles.keep_if(|style| !List.contains(kept, style))
	wanted = scanned.keep_if(|qml_module| !unused.any(|style| qml_module.name == style or qml_module.name.starts_with("${style}.")))
	var $modules = []
	for qml_module in wanted.keep_if(|qml_module| !qml_module.dir.is_empty()) {
		found = module_files!(qml_module.dir)?
		$modules = $modules.append({ name: qml_module.name, dir: qml_module.dir, relative: qml_module.relative, in_resources: found.in_resources, files: found.files })
	}
	Ok({ modules: $modules, not_in_qt: wanted.keep_if(|qml_module| qml_module.dir.is_empty()).map(|qml_module| qml_module.name) })
}

## Everything of Qt the app needs. `dlls` go next to the exe: Windows looks
## there for what the exe, the plugins and the QML modules import.
needs! = |settings, target, options| {
	qt = settings.qt
	tools = msvc_tools!(qt)?
	qml = app_qml_dir!(target)?
	{ modules, not_in_qt } = qml_modules!(settings, qml.dir)?
	module_dlls = modules.join_map(|qml_module| qml_module.files.keep_if(is_dll).map(|file| "${qml_module.dir}\\${file}"))
	var $plugins = []
	var $dlls = []
	var $settled = Bool.False
	while !$settled {
		$dlls = dll_closure!(qt, tools, [target.exe].concat(module_dlls).concat($plugins.map(|plugin| "${qt_plugins(qt)}\\${plugin}")))?
		plugins = plugins_for!(qt, $dlls.map(|dll| dll.name), options)?
		$settled = plugins.len() == $plugins.len()
		$plugins = plugins
	}
	Ok({ tools, qml, modules, not_in_qt, plugins: $plugins, dlls: $dlls })
}

no_options = { no_ffmpeg: Bool.False, console: Bool.False }

# ---- build: the exe in <app>\build starts by itself on this computer ----

same_file! = |a, b|
	exists!(b)
	and Path.size_in_bytes!(Path.utf8(a)) == Path.size_in_bytes!(Path.utf8(b))
	and Path.time_modified!(Path.utf8(a)).map_ok(|time| time.to_nanos_since_epoch()) == Path.time_modified!(Path.utf8(b)).map_ok(|time| time.to_nanos_since_epoch())

## A hard link to `source`, or a copy where a link can't be (another drive).
## What is there is deleted first, never written to: it may be a link to Qt's
## own file.
link_or_copy! = |source, destination| {
	if same_file!(source, destination) return Ok({})
	if exists!(destination) Path.delete!(Path.utf8(destination))?
	match Path.hard_link!(Path.utf8(source), Path.utf8(destination)) {
		Ok({}) => Ok({})
		Err(_) => Path.copy!(Path.utf8(source), Path.utf8(destination))
	}
}

dll_list = |dir| "${dir}\\qt-dlls.txt"

## Puts the DLLs the exe needs next to it, so it starts without `roc-qt run`:
## from Explorer, or a debugger. Plugins and QML modules stay in Qt's folders
## (qt.conf). The list of what was placed, and what it was worked out from, is
## kept: when nothing changed, nothing is done.
place_dlls! = |settings, target| {
	build_dir = "${target.dir}\\build"
	qml = app_qml_dir!(target)?
	host_time = Path.time_modified!(Path.utf8(host_lib(settings.root)))?.to_nanos_since_epoch().to_str()
	key = "${settings.qt} ${host_time} ${Str.join_with(app_imports!(qml.dir)?, " ")}"
	old = (Path.read_utf8!(Path.utf8(dll_list(build_dir))) ?? "").split_on("\n").keep_if(|line| !line.is_empty())
	old_names = old.drop_first(1)
	var $complete = old.first() == Ok(key)
	for name in old_names {
		if !exists!("${build_dir}\\${name}") {
			$complete = Bool.False
		}
	}
	if $complete return Ok({})
	needs = needs!(settings, target, no_options)?
	for dll in needs.dlls {
		link_or_copy!(dll.path, "${build_dir}\\${dll.name}")?
	}
	names = needs.dlls.map(|dll| dll.name)
	for name in old_names {
		if !List.contains(names, name) and is_dll(name) and exists!("${build_dir}\\${name}") Path.delete!(Path.utf8("${build_dir}\\${name}"))?
	}
	Path.write_utf8!(Path.utf8(dll_list(build_dir)), Str.join_with([key].concat(names), "\n"))?
	Stdout.line!("${target.exe} starts by itself: ${names.len().to_str()} DLLs are next to it (links to Qt's where possible)")?
	Ok({})
}

# ---- package: a folder for another computer ----

package_flags = ["--console", "--no-ffmpeg"]

## The exe's name in the package: `--name=<name>`, else the app's (its folder,
## or its file for `<file>.roc`). Not a path, and nothing Windows forbids in a
## file name.
package_name = |flags, default|
	match flags.keep_if(|flag| flag.starts_with("--name=")) {
		[] => Ok(default)
		[flag] => {
			name = flag.drop_prefix("--name=").drop_suffix(".exe")
			bad = ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"].any(|char| name.contains(char))
			if name.is_empty() or bad or name.ends_with(".") or name.ends_with(" ") Err(BadPackageName(name)) else Ok(name)
		}
		_ => Err(Usage)
	}

expect package_name(["--console"], "todos") == Ok("todos")
expect package_name(["--name=Todo List", "--console"], "todos") == Ok("Todo List")
expect package_name(["--name=todo.exe"], "todos") == Ok("todo")
expect package_name(["--name="], "todos") == Err(BadPackageName(""))
expect package_name(["--name=a\\b"], "todos") == Err(BadPackageName("a\\b"))

## `<app>\build\package\<name>`: the app, its files and the part of Qt it
## needs, all as real copies. Then the packaged exe checks itself
## (host/src/PackageCheck.h).
package! = |settings, target, flags| {
	if flags.any(|flag| !List.contains(package_flags, flag) and !flag.starts_with("--name=")) return Err(Usage)
	name = package_name(flags, target.name)?
	options = { no_ffmpeg: List.contains(flags, "--no-ffmpeg"), console: List.contains(flags, "--console") }
	qt = settings.qt
	check_qml!(settings, target)?
	build!(settings, target, "speed")?
	types = "${target.dir}\\build\\roc.types.json"
	if !exists!(types) return Err(NotFound("roc.types.json", "${target.dir}\\build"))
	needs = needs!(settings, target, options)?

	out = "${target.dir}\\build\\package\\${name}"
	if exists!(out) Path.delete_all!(Path.utf8(out))?
	Path.create_all!(Path.utf8(out))?
	copy! = |from, to| Path.copy!(Path.utf8(from), Path.utf8(to))

	exe = "${out}\\${name}.exe"
	copy!(target.exe, exe)?
	if !options.console {
		# The linker Roc uses makes console programs. The entry point stays
		# the same; only the header says it wants no console.
		set = Cmd.new(OsStr.from_str(needs.tools.editbin)).args(["/NOLOGO", "/SUBSYSTEM:WINDOWS", OsStr.from_str(exe)]).run!()?
		if set.status != Exited(0) return Err(ChildFailed("editbin /SUBSYSTEM:WINDOWS: ${set.stdout_utf8_lossy()}", Str.inspect(set.status)))
	}
	copy!(types, "${out}\\roc.types.json")?
	if exists!("${target.dir}\\schema.sql") copy!("${target.dir}\\schema.sql", "${out}\\schema.sql")?
	if exists!("${target.dir}\\assets") Path.copy_dir!(Path.utf8("${target.dir}\\assets"), Path.utf8("${out}\\assets"))?
	# Qt's own texts in the app's languages (host/src/Translations.cpp).
	qt_texts = qt_translations!(qt, target)?
	if !qt_texts.is_empty() Path.create_all!(Path.utf8("${out}\\translations"))?
	for file in qt_texts {
		copy!(file, "${out}\\translations\\${file_name(file)}")?
	}

	for dll in needs.dlls {
		copy!(dll.path, "${out}\\${dll.name}")?
	}
	for plugin in needs.plugins {
		Path.create_all!(Path.utf8("${out}\\qt\\plugins\\${parent_dir(plugin)}"))?
		copy!("${qt_plugins(qt)}\\${plugin}", "${out}\\qt\\plugins\\${plugin}")?
	}
	# The app's QML and the qmldirs go into one file, qml.rcc.
	app_qml = files_under!(needs.qml.dir, "")?.map(|file| "${needs.qml.dir}\\${file}")
	var $resources = app_qml.map(|path| { name: "${needs.qml.folder}/${path.drop_prefix("${needs.qml.dir}\\").replace_each("\\", "/")}", path })
	var $placed = []
	for qml_module in needs.modules {
		for file in qml_module.files {
			from = "${qml_module.dir}\\${file}"
			match module_place(qml_module, file) {
				InResources(in_rcc) => {
					$resources = $resources.append({ name: in_rcc, path: from })
				}
				InFolder(to) => {
					if List.contains($placed, to) return Err(SameFileTwice(to))
					$placed = $placed.append(to)
					Path.create_all!(Path.utf8(parent_dir("${out}\\${to}")))?
					copy!(from, "${out}\\${to}")?
				}
			}
		}
	}
	pack_resources!(qt, $resources, "${target.dir}\\build\\qml.qrc", "${out}\\qml.rcc")?
	# From the exe's folder, wherever that is. qt\qml only holds modules that
	# aren't in qml.rcc.
	qml_imports = if needs.modules.any(|qml_module| !qml_module.in_resources) "QmlImports = qt/qml\n" else ""
	translations = if qt_texts.is_empty() "" else "Translations = translations\n"
	Path.write_utf8!(Path.utf8("${out}\\qt.conf"), "[Paths]\nPrefix = .\nPlugins = qt/plugins\n${qml_imports}${translations}")?

	licences = licences!(qt, needs)?
	Path.write_utf8!(Path.utf8("${out}\\THIRD-PARTY-LICENSES.txt"), licence_text(name, licences))?

	files = files_under!(out, "")?
	no_paths_of_this_computer!(settings, target, out, files, app_qml)?
	if !needs.not_in_qt.is_empty() Stdout.line!("QML modules that aren't in Qt's folder (fine if the app or the host provides them): ${Str.join_with(needs.not_in_qt, ", ")}")?
	check_package!(exe)?

	var $bytes = 0
	for file in files {
		$bytes = $bytes + Path.size_in_bytes!(Path.utf8("${out}\\${file}"))?
	}
	Stdout.line!("")?
	Stdout.line!("Packaged ${name}: ${out}")?
	Stdout.line!("${megabytes($bytes)} MB in ${files.len().to_str()} files. Zip the folder; on another Windows x64 computer, unzip and start ${name}.exe.")?
	Stdout.line!(licence_summary(licences))?
	Ok({})
}

## qml.rcc: rcc from the Qt prefix packs `resources` (each a name in the
## resources and the file it is), as listed in a .qrc file written to `qrc`.
pack_resources! = |qt, resources, qrc, rcc_file| {
	rcc = "${qt}\\lib\\qt6\\rcc.exe"
	if !exists!(rcc) return Err(NotFound("rcc.exe", "${qt}\\lib\\qt6"))
	Path.write_utf8!(Path.utf8(qrc), qrc_text(resources))?
	ran = Cmd.new(OsStr.from_str(rcc)).args(["--binary", "-o", OsStr.from_str(rcc_file), OsStr.from_str(qrc)])
		.env("PATH", OsStr.from_str("${qt_bin(qt)};${env_or!("PATH", "")}"))
		.run!()?
	if ran.status == Exited(0) Ok({}) else Err(ChildFailed("rcc: ${ran.stderr_utf8_lossy()}", Str.inspect(ran.status)))
}

megabytes = |bytes| ((bytes + 524288) // 1048576).to_str()

## Text files of the package, and the exe, must not name folders of this computer.
## `files` are the package's, from its folder `out`; `packed` the app's QML in
## qml.rcc, read from the app (rcc compresses them).
no_paths_of_this_computer! = |settings, target, out, files, packed| {
	home = env_or!("USERPROFILE", settings.root)
	places = [home, settings.root, settings.qt, target.dir].join_map(|place| [place, place.replace_each("\\", "/"), place.replace_each("\\", "\\\\")])
	ours = files.keep_if(|file| !file.starts_with("qt\\") and !is_dll(file) and file != "qml.rcc").map(|file| "${out}\\${file}").concat(packed)
	var $found = []
	for file in ours {
		text = Str.from_utf8_lossy(Path.read_bytes!(Path.utf8(file))?)
		if places.any(|place| text.contains(place)) {
			$found = $found.append(file)
		}
	}
	if $found.is_empty() Ok({}) else Err(PathsOfThisComputer($found))
}

## Starts the packaged exe as another computer would: only Windows on PATH, no
## Qt or roc-qt variables, another working directory.
check_package! = |exe| {
	root = env_or!("SystemRoot", "C:\\Windows")
	var $env = [("PATH", "${root}\\System32;${root}"), ("QT_QPA_PLATFORM", "offscreen")]
	for name in ["SystemRoot", "SystemDrive", "windir", "TEMP", "TMP", "USERPROFILE", "LOCALAPPDATA", "APPDATA", "ProgramData"] {
		match Env.var_str!(OsStr.from_str(name)) {
			Ok(value) => {
				$env = $env.append((name, value))
			}
			Err(_) => {}
		}
	}
	ran = Cmd.new(OsStr.from_str(exe))
		.args(["--roc-qt-check"])
		.clear_envs()
		.envs(to_os($env))
		.cwd(Path.utf8(env_or!("TEMP", root)))
		.timeout(Duration.seconds(120))
		.run!()?
	report = ran.stdout_utf8_lossy()
	Stdout.line!(report.trim())?
	if ran.status == Exited(0) and report.contains("layout:   package") Ok({}) else Err(PackageCheckFailed(Str.inspect(ran.status)))
}

# ---- licences of what a package contains ----

## Qt's own record of each file's licence (SPDX, lib\qt6\sbom).
spdx_licences = |text|
	text.split_on("\nFileName: ").drop_first(1).keep_if(|section| is_dll((section.split_first("\n") ?? { before: "", after: "" }).before.trim())).map(
		|section| {
			{ before: file, after } = section.split_first("\n") ?? { before: "", after: "" }
			licence = match after.split_first("LicenseConcluded: ") {
				Ok(found) => (found.after.split_first("\n") ?? { before: found.after, after: "" }).before.trim()
				Err(_) => ""
			}
			{ file: lower(file_name(file.trim())), from: "Qt", licence }
		},
	)

expect spdx_licences("x\nFileName: ./lib/qt6/bin/Qt6Graphs.dll\nSPDXID: a\nLicenseConcluded: LicenseRef-Qt-Commercial OR GPL-3.0-only\nFileName: ./x.lib\nLicenseConcluded: MIT\n") == [{ file: "qt6graphs.dll", from: "Qt", licence: "LicenseRef-Qt-Commercial OR GPL-3.0-only" }]

## conda's record of a package: its DLLs with the package's licence.
conda_licences = |json| {
	from = "${json_str(json, "name")} ${json_str(json, "version")} (conda-forge)"
	licence = json_str(json, "license")
	listed = match json.split_first("\"files\": [") {
		Ok({ after, .. }) => (after.split_first("]") ?? { before: "", after: "" }).before
		Err(_) => ""
	}
	listed.split_on("\"").keep_if(|part| is_dll(part) and part.contains("/")).map(|part| { file: lower(file_name(part)), from, licence })
}

expect conda_licences("{\n \"files\": [\n  \"Library/bin/icuuc78.dll\",\n  \"Library/bin/x.exe\"\n ],\n \"license\": \"MIT\",\n \"name\": \"icu\",\n \"version\": \"78.3\"\n}") == [{ file: "icuuc78.dll", from: "icu 78.3 (conda-forge)", licence: "MIT" }]

## The licence of every DLL of the package, as the Qt install records it: Qt's
## SBOM first (it knows each module), then the conda package the file is from.
licences! = |qt, needs| {
	var $known = []
	sbom = "${qt}\\lib\\qt6\\sbom"
	if exists!(sbom) {
		for name in names_in!(sbom)?.keep_if(|name| name.ends_with(".spdx")) {
			$known = $known.concat(spdx_licences(Path.read_utf8!(Path.utf8("${sbom}\\${name}"))?))
		}
	}
	conda = "${parent_dir(qt)}\\conda-meta"
	if exists!(conda) {
		for name in names_in!(conda)?.keep_if(|name| name.ends_with(".json")) {
			$known = $known.concat(conda_licences(Path.read_utf8!(Path.utf8("${conda}\\${name}"))?))
		}
	}
	shipped = needs.dlls.map(|dll| dll.name)
		.concat(needs.plugins.map(|plugin| "qt\\plugins\\${plugin}"))
		.concat(needs.modules.join_map(|qml_module| qml_module.files.keep_if(is_dll).map(|file| placed_path(qml_module, file))))
	ours = needs.modules.keep_if(|qml_module| qml_module.name.starts_with("RocQt.")).join_map(|qml_module| qml_module.files.keep_if(is_dll).map(|file| placed_path(qml_module, file)))
	Ok(
		shipped.map(
			|path| {
				key = lower(file_name(path))
				match $known.find_first(|entry| entry.file == key) {
					Ok(entry) => { file: path, from: entry.from, licence: entry.licence }
					Err(_) => if List.contains(ours, path) { file: path, from: "roc-qt", licence: "roc-qt's own, like the host in the exe" } else if is_vc_runtime(key) { file: path, from: "Microsoft Visual C++ runtime", licence: "Microsoft's terms for redistributable files" } else { file: path, from: "?", licence: "" }
				}
			},
		),
	)
}

## Which choice a licence expression leaves, once Qt's commercial licence is
## left out: `Gpl` when every remaining option includes the GPL itself.
licence_kind = |licence| {
	options = licence.split_on(" OR ").keep_if(|option| !option.contains("Qt-Commercial"))
	if licence.is_empty() {
		Unknown
	} else if licence.starts_with("Microsoft") or options.any(|option| !option.contains("GPL")) {
		Other
	} else if options.any(|option| !option.replace_each("LGPL", "").contains("GPL")) {
		Lgpl
	} else {
		Gpl
	}
}

expect licence_kind("LicenseRef-Qt-Commercial OR GPL-3.0-only") == Gpl
expect licence_kind("LicenseRef-Qt-Commercial OR LGPL-3.0-only OR GPL-2.0-only OR GPL-3.0-only") == Lgpl
expect licence_kind("GPL-2.0-or-later") == Gpl
expect licence_kind("LGPL-2.1-or-later") == Lgpl
expect licence_kind("MIT") == Other
expect licence_kind("") == Unknown

of_kind = |licences, kind| licences.keep_if(|entry| licence_kind(entry.licence) == kind)

licence_summary = |licences| {
	gpl = of_kind(licences, Gpl).map(|entry| file_name(entry.file))
	gpl_line = if gpl.is_empty() "none GPL-only" else "${gpl.len().to_str()} GPL-only (${Str.join_with(gpl, ", ")}): giving this package away puts the whole app under the GPL"
	"Licences: ${of_kind(licences, Lgpl).len().to_str()} DLLs under the LGPL, ${gpl_line}. Read THIRD-PARTY-LICENSES.txt in the folder before you give it to anyone."
}

## The files of each origin and licence together.
by_origin = |entries| {
	label = |entry| "${entry.from}: ${if entry.licence.is_empty() "not recorded" else entry.licence}"
	var $labels = []
	for entry in entries {
		if !List.contains($labels, label(entry)) {
			$labels = $labels.append(label(entry))
		}
	}
	$labels.map(|origin| "  ${origin}\n${Str.join_with(entries.keep_if(|entry| label(entry) == origin).map(|entry| "      ${entry.file}"), "\n")}")
}

licence_text = |name, licences| {
	section = |title, kind| {
		entries = of_kind(licences, kind)
		if entries.is_empty() "" else "${title}\n\n${Str.join_with(by_origin(entries), "\n")}\n\n"
	}
	Str.join_with(
		[
			"Licences of what is in this folder besides ${name} itself\n",
			"`roc-qt package` made this list from what the Qt install records: Qt's SBOM",
			"files (lib\\qt6\\sbom) and the conda package each DLL came from (conda-meta).",
			"It is a list of facts to check, not legal advice. The licence texts are not",
			"in this folder: add them before you give it to anyone.\n\n",
			section("GPL ONLY. No LGPL option: whoever gives these files away has to offer the whole\napp, its own source included, under the GPL. For Qt's modules a commercial Qt\nlicence is the other way; for ffmpeg, `roc-qt package --no-ffmpeg`.", Gpl),
			section("LGPL (Qt also offers the GPL or a commercial licence). Giving these away asks you to:\nsay that the app uses them and under which licence, include the licence text,\nsay where their source is, and let the receiver replace them with their own\nbuild. They are separate DLLs here, so replacing them works.", Lgpl),
			section("Other licences. Most ask for their text and copyright notice to come along.", Other),
			section("Not recorded by the Qt install: find out before you give these away.", Unknown),
		],
		"\n",
	)
}
