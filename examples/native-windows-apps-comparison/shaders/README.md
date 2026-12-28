# Shader Studio

Four shaders that follow the pointer and three sliders, with a meter for the frame rate.

**Original:** the shader studio of roc-native-windows
([source](https://github.com/lukewilliamboswell/roc-native-windows/tree/main/examples/shaders)).
The shaders, `Studio.roc` and the tests follow it.

    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/shaders
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/shaders

## Where things are

Roc has the list of studies, the choice of shader, the sliders, pause and reduced motion, and the
clock: every frame of the display is a message, and Roc answers with a new `time` or, above the chosen
rate, with nothing.

```roc
Frame(ms) => if Studio.playback(model) == Running {
	{ ..model, clock: Studio.tick(model.clock, model.pacing, ms) }
} else {
	model
}
```

`qml/Preview.qml` is the shader. Each uniform is a property with the same name, so setting a parameter is
an ordinary binding: `time: ShaderStudio.time`. Only the position of the pointer doesn't come from Roc.

In the original, the platform runs the clock and the meter, and the app says `Animated({ playback,
max_fps })`. That is less code in the app, and no message per frame. Here the clock can be tested with
`expect`: how many frames 30 fps draws on a 144 Hz display, for example.

## Rebuilding the shaders

The originals are HLSL for Direct3D 11. Here they are GLSL in `shaders/`, and Qt's `qsb` puts
versions for Direct3D, OpenGL and Metal in one file. After a change, in this folder:

```powershell
$qt = "..\..\..\..\tools\qtenv\Library"   # where Qt is
$env:PATH = "$qt\bin;$env:PATH"
foreach ($f in Get-ChildItem shaders\*.frag) {
    & "$qt\lib\qt6\bin\qsb.exe" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "assets\shaders\$($f.Name).qsb" $f.FullName
}
```

The build doesn't do this, so commit the `.qsb` files too.

## What is tested

`roc test` covers the clock, the meter, the parameters and the choice of shader. The UI tests cover the
controls. **No test looks at the picture:** without a window Qt draws in software, which leaves shaders
out; the app then says so in place of the shader. The original does check pixels in its tests.

The four shaders were rendered once by hand with Direct3D, outside the app. The pixel of Cursor Field
that the original's test checks, at 0 and at 0.5 seconds, was within its tolerance.

## What is missing

- **Uncapped.** Qt Quick draws with the display. Turning that off is a setting for the whole app, made
  before it starts.
- The meter counts the frames Qt shows, not how long the graphics card needs for one.
- The window's Mica background.

## Building from scratch

Set up Roc, the Visual Studio 2022 Build Tools and Qt 6.8.3 as in [the main README](../../../README.md#building-from-scratch)
(steps 1 to 3; step 4, the Roc source, is for `glue` only), and run `roc cli/roc-qt.roc -- host` once. From the
`roc-qt-bridge` folder:

    roc cli/roc-qt.roc -- ui-test examples/native-windows-apps-comparison/shaders
    roc cli/roc-qt.roc -- dev examples/native-windows-apps-comparison/shaders
    roc cli/roc-qt.roc -- build examples/native-windows-apps-comparison/shaders
    roc cli/roc-qt.roc -- package examples/native-windows-apps-comparison/shaders

`ui-test` runs the tests in `tests/` without a window; `build` makes `build\shaders.exe`.

**Qt Shader Tools.** Only to change a shader: `qsb.exe` comes with `qt6-main`, and "Rebuilding the shaders" above has the
command. The compiled `.qsb` files are in the repository, so running and packaging need nothing more.
