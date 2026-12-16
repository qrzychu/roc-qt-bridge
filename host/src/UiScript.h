// UI tests that run the app without a window and without the real mouse and
// keyboard (`roc-qt ui-test`). The format is that of roc-native-windows' specs
// (github.com/lukewilliamboswell/roc-native-windows), as far as it applies:
//
//   (test "adding a todo"
//     (steps
//       (fill (text-field "new todo") "Docs")
//       (click (button "Add"))
//       (expect-visible (checkbox "Docs"))
//       (expect-visible (text "2 remaining"))))
//
// Controls: (button "..") (checkbox "..") (toggle-switch "..") (radio-button "..")
//   (text-field "..") (text-area "..") (combo-box "..") (slider "..") (spin-box "..")
//   (progress-bar "..") (text ".."), and (item "..") for anything else with an
//   `Accessible.name`; by accessible name, else by their text or
//   placeholder.
//   By `Accessible.name` and `Accessible.role`: (list-view "..") or (list-box "..") for
//   Accessible.List, (tree-view "..") Tree, (tabs "..") PageTabList (a TabBar has it),
//   (radio-group "..") Grouping, (image "..") Graphic. Also (file-drop-target ".."), a DropArea.
//   With more windows: (within (window "title") <control>).
// Steps: click, hold (press for a second), toggle, fill <control> "text", type <control> "text" (adds to
//   what is there), set-slider <control> 20, key-press "Return", wait <ms>, show (prints the screen),
//   screenshot "file.png";
//   expect-visible, expect-absent, expect-checked, expect-unchecked,
//   expect-enabled, expect-disabled, expect-text <control> "value".
//   (edit-file "main.roc" "old" "new") changes a file of the app, to test hot
//   reload; the file is put back afterwards.
//   In lists, trees, tabs and radio groups, a row or choice is known by the `objectName` of its
//   delegate, and is selected if `checked` or `highlighted`: select (or select-row) <list> "key",
//   expect-selection <list> "key" ("" for none), expect-list-rows <list-view> "key" "key" ...
//   In a tree, rows have a property `expanded` and a button with the objectName "expander":
//   expand and collapse <tree> "key", expect-expanded <tree> "key" false.
//   select <combo-box> "value" is by `valueRole`.
// Files: each test has a new folder with a copy of the `fixtures` folder next to the .scm file,
//   as "tests/fixtures/..". All paths are in there, and it is deleted afterwards.
//   files "path" ..., folder "path" and save-file-at "path" answer the app's FileDialog or
//   FolderDialog, and open it if the app didn't; without a path they cancel it.
//   drop-files <file-drop-target> "path" ..., drop-files-outside "path" ... (in the corner of the window),
//   write-file "path" "text", delete-file "path", expect-file "path" "text".
// Clipboard (the test's own): set-clipboard-text "text", set-clipboard-image "path",
//   expect-clipboard 1 "text" (the app copied once, and this is there now).
// This computer, as the app sees it: set-animations false (Windows' setting; true at first),
//   expect-taskbar "normal 40" (the progress on the taskbar button; "normal" is any; or "paused 40", "none").
// Windows: expect-visible, expect-absent and close-window (window "title"); expect-exit, after the
//   last one is closed.
// await-work does nothing here; it is for the original's tests.
// Setup: (setup (window-size 420 236))
//
// Expectations wait up to 10 s, and clicks wait until a menu or dialog has opened or closed.
// Each test gets a fresh app and an empty database.
#pragma once

#include <QDir>
#include <QElapsedTimer>
#include <QHash>
#include <QList>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QUrl>

// `(name item ...)`, a string, or a word.
struct Spec
{
    QString text; // of a string or a word; a list's is empty
    QList<Spec> items;
    int line = 0;
    bool list = false;

    QString head() const { return items.isEmpty() ? QString() : items[0].text; }
};

class UiScript : public QObject
{
public:
    // Runs every test in a .scm file, or in those of a folder, in a process of
    // its own: this program, with `--test <file>#<n>` added to `arguments`.
    // Returns the exit code: 0 if all passed.
    static int runAll(const QString &path, const QStringList &arguments);

    // Call before the QGuiApplication exists: no window.
    static void prepare();

    // Runs one test with the event loop, then exits the app. `project`: the
    // folder `edit-file` paths are relative to.
    UiScript(const QString &test, const QDir &project);
    bool start();

private:
    void step();
    void finish(const QString &problem);
    // Empty if the step worked; `retry` if it may work later.
    QString run(const Spec &step, bool &retry);
    QString runOutside(const Spec &step, bool &retry, bool &known);
    // The paths in `step` from `first` on.
    QString testFiles(const Spec &step, int first, QList<QUrl> &files) const;

    QString m_file;
    int m_index = 0;
    QDir m_project;
    QList<Spec> m_steps;
    qsizetype m_next = 0;
    QElapsedTimer m_waiting;
    bool m_holding = false;
    bool m_closed = false; // the last window
    bool m_settingClipboard = false;
    int m_copies = 0; // by the app
    QTimer m_timer;
    QHash<QString, QByteArray> m_originals; // files `edit-file` changed
};
