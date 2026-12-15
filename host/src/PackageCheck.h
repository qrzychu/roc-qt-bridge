// `<app>.exe --roc-qt-check`: what `roc-qt package` runs to see that a package
// is complete, and what a user can run on another computer:
//
//     todos.exe --roc-qt-check | more
//
// It starts the app without a window (Qt's offscreen platform) for half a
// second, with its database in a temporary folder, and prints what it found:
// the QML loaded, what Roc's objects answered, roc.types.json, the SQLite
// driver, and that every DLL in the folder loads, the platform plugin for real
// windows (qwindows.dll) too. Any Qt warning is a problem. Exit code 0: none.
#pragma once

int packageCheck(int argc, char **argv);
