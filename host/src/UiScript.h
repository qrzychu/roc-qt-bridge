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
//   (range-slider "..") (progress-bar "..") (text ".."), and (item "..") for anything else with an
//   `Accessible.name`; by accessible name, else by their text or
//   placeholder.
//   By `Accessible.name` and `Accessible.role`: (list-view "..") or (list-box "..") for
//   Accessible.List, (tree-view "..") Tree, (tabs "..") PageTabList (a TabBar has it),
//   (radio-group "..") Grouping, (image "..") Graphic. Also (file-drop-target ".."), a DropArea.
//   A named TabBar or ListView doesn't need the role. (dialog "..") is Accessible.Dialog.
//   (within (window "title") <control>), and the same with (dialog ..) or any of those.
//   (test-id "..") is any item, by its `objectName`.
// Steps: click, hold (press for a second), toggle, fill <control> "text", type <control> "text" (adds to
//   what is there), set-slider <control> 20, key-press "Return", wait <ms>, show (prints the screen),
//   screenshot "file.png", await-work (does nothing: expectations wait);
//   set-range <range-slider> 15 85, scroll-to <control>, drag <control> <control>, resize-window 800 600;
//   expect-visible, expect-absent, expect-checked, expect-unchecked,
//   expect-enabled, expect-disabled, expect-text <control> "value" (of a range slider
//   "15 85", of a progress bar also "indeterminate"), expect-status "text" "text" ... (all are visible).
//   expect-checked and expect-disabled take true or false, expect-checked also mixed.
//   (edit-file "main.roc" "old" "new") changes a file of the app, to test hot
//   reload; the file is put back afterwards, and the app built again before the next test.
//   In lists, trees, tabs and radio groups, a row or choice is known by the `objectName` of its
//   delegate, else by a property `key`, else by its text, and is selected if `checked` or `highlighted`: select (or select-row) <list> "key",
//   expect-selection <list> "key" ("" for none), expect-list-rows <list-view> "key" "key" ...
//   In a tree, rows have a property `expanded` and a button with the objectName "expander":
//   expand and collapse <tree> "key", expect-expanded <tree> "key" false.
//   select and expect-selection <combo-box> "choice" take its value or its text.
// Files: each test has a new folder with a copy of the `fixtures` folder next to the .scm file,
//   as "tests/fixtures/..". All paths are in there, and it is deleted afterwards.
//   files "path" ..., folder "path" and save-file-at "path" answer the app's FileDialog or
//   FolderDialog, and open it if the app didn't; without a path they cancel it.
//   drop-files <file-drop-target> "path" ..., drop-files-outside "path" ... (in the corner of the window),
//   write-file "path" "text", delete-file "path", expect-file "path" "text".
// Clipboard (the test's own): set-clipboard-text "text", set-clipboard-image "path",
//   expect-clipboard 1 "text" (the app copied once, and this is there now).
// Memory: watch-allocations, and later expect-allocations-below <bytes>: no block Roc asked for
//   since then was that large (expect-allocations-from <bytes>: one was). With a long list in the state it shows that the handlers changed
//   the list where it is, and nothing copied or encoded all of it. Only true of an optimised
//   build: `roc-qt ui-test <app> <tests> --opt=speed`.
// This computer, as the app sees it: set-animations false (Windows' setting; true at first),
//   expect-taskbar "normal 40" (the progress on the taskbar button; "normal" is any; or "paused 40", "none").
// Windows: expect-visible, expect-absent and close-window (window "title"); expect-exit, after the
//   last one is closed.
//   press-enter <control>, expect-progress <progress-bar> idle or indeterminate.
//   advance-time <ms>: moves the clock that time limits and durations of Http and Tcp go by, which
//   stands still otherwise (Clock.h).
// The app's objects: send "Counter" "Tag" "payload" ... calls `Counter.send("Tag", "payload", ...)`
//   as QML would (each argument a string), to send what the QML doesn't, such as a message that
//   isn't one of the slots. expect-log "text": a warning the app logged since the start (a
//   `logger.log_error!`, or the platform's `bad message ...`) contains the text; expect-no-log
//   "text": none does (not retried, so `wait` first for what could still come).
//   expect-changed-count "Lamp" 3: how many times an object (or kind) worked out its `Changed` for
//   subscribers; one nobody listens to, none.
// The network: there is none; see TestServer.h for what there is instead.
// Steps for a drawing or anything else, at places in thousandths of its size:
//   wheel <control> x y dx dy (pixels; down and right are positive, 48 is a notch),
//   ctrl-wheel <control> x y notches (up is positive), pinch <control> x y scale,
//   hover <control> x y, drag <control> x0 y0 x1 y1 steps (one without a distance
//   is a click), shift-drag (the same), alt-lasso <control> x y x y ...,
//   key-press <control> "Ctrl+ArrowLeft" (focuses it first);
//   expect-canvas-pixel <control> x y "#rrggbb" tolerance (in pixels of the control).
// Marks of a `Drawing` (Drawing.h), by layer and id: click-mark <control> "layer" 3,
//   expect-mark-count <control> "layer" 12, expect-a11y-label <control> "layer" 3 "text".
// More for rows: activate-row <list> "3" (clicks it and presses Return), expect-row-selected
//   <list> "3" (the delegate is `highlighted`).
// Setup: (setup (window-size 420 236)). (setup (expect-start-error "text")): the app must
//   fail to start, with a message that has the text (a mistake the platform reports at start).
//
// With a file `measurements.json` next to the tests, `Telemetry` gives what is in
// it: a list of runs, one for each `Telemetry.watch!`, each a list of samples.
//
// Apps start in light colours; set ROC_QT_TEST_THEME=dark to see the others.
// Expectations wait up to 10 s, and clicks wait until a menu or dialog has opened or closed.
// Each test gets a fresh app and an empty database.
#pragma once

#include <QDir>
#include <QElapsedTimer>
#include <QHash>
#include <QList>
#include <QLocalSocket>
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

class QQuickItem;
class QQuickWindow;

class UiScript : public QObject
{
public:
    // Runs every test in a .scm file, or in those of a folder, in a process of
    // its own: this program, with `--test <file>#<n>` added to `arguments`.
    // Returns the exit code: 0 if all passed.
    static int runAll(const QString &path, const QStringList &arguments);

    // Call before the QGuiApplication exists: no window.
    static void prepare();
    // Call when it does, before any QML: light, or dark if ROC_QT_TEST_THEME is
    // `dark`, until the app chooses.
    static void setTheme();

    // Call after that, before the app starts: no internet (TestServer.h), and
    // the clock stands still.
    static void useTestServer();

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
    QString askServer(bool &retry);
    // The steps at a place in a control, and those for marks and rows.
    QString gesture(const Spec &step, QQuickItem *item, QQuickWindow *window, bool &retry);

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
    QLocalSocket m_server;
    QHash<QString, QByteArray> m_originals; // files `edit-file` changed
};
