// The file and folder dialogs in UI tests: the app's `FileDialog` and
// `FolderDialog` (QtQuick.Dialogs) open as usual, show nothing, and get their
// answer from the test.
#pragma once

#include <QList>
#include <QUrl>

namespace uidialogs {

// Call once, with the QGuiApplication.
void install();

// Answers a dialog of any of the app's windows: opens it first if the app didn't. No
// `files`: as if cancelled. What went wrong, or "".
enum Kind { OpenFiles, SaveFile, Folder };
QString answer(Kind kind, const QList<QUrl> &files);

} // namespace uidialogs
