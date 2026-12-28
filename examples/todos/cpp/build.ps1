# Builds the C++ todos into build\ with MSVC 2022 and the Qt of the main README.
#   powershell -File examples\todos\cpp\build.ps1 [-Qt <qt prefix>]
# <qt prefix> is the folder with lib\cmake\Qt6.
param($Qt = "$PSScriptRoot\..\..\..\..\tools\qtenv\Library")
$ErrorActionPreference = "Stop"
$Qt = (Resolve-Path $Qt).Path
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -version "[17.0,18.0)" -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
cmd /d /c call "$vs\VC\Auxiliary\Build\vcvars64.bat" ">nul" "&&" set | ForEach-Object {
    if ($_ -match '^([^=]+)=(.*)$') { Set-Item "env:$($matches[1])" $matches[2] }
}
$env:PATH = "$Qt\bin;$Qt\lib\qt6\bin;" + $env:PATH
cmake -S $PSScriptRoot -B "$PSScriptRoot\build" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_PREFIX_PATH=$Qt"
if ($LASTEXITCODE) { exit $LASTEXITCODE }
cmake --build "$PSScriptRoot\build"
exit $LASTEXITCODE
