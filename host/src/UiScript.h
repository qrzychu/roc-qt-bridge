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
//   Named things with controls inside: (tabs "..") (list-box "..") (radio-group "..") (dialog ".."):
//   a TabBar, a ListView, or an `Accessible.role` of PageTabList, List, Grouping, Dialog.
//   (within (dialog "..") (button "..")) looks inside one only.
// Steps: click, hold (press for a second), toggle, fill <control> "text", type <control> "text" (adds to
//   what is there), set-slider <control> 20, set-range <control> 15 85, select <control> "choice" (in a
//   combo box, list, tabs or radio group; the choice is its text, its value in a combo box, or the
//   `key` property of the item), drag <control> <control>, scroll-to <control>,
//   resize-window 800 600, key-press "Return", wait <ms>, show (prints the screen),
//   screenshot "file.png";
//   expect-visible, expect-absent, expect-checked, expect-unchecked,
//   expect-enabled, expect-disabled, expect-text <control> "value" (of a range slider "15 85", of a
//   progress bar also "indeterminate"), expect-selection <control> "choice",
//   expect-status "text" "text" ... (all are visible).
//   expect-checked and expect-disabled take true or false, expect-checked also mixed.
//   (edit-file "main.roc" "old" "new") changes a file of the app, to test hot
//   reload; the file is put back afterwards.
// Setup: (setup (window-size 420 236))
//
// Expectations wait up to 10 s. Each test gets a fresh app and an empty database.
#pragma once

#include <QDir>
#include <QElapsedTimer>
#include <QHash>
#include <QList>
#include <QObject>
#include <QStringList>
#include <QTimer>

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
    // Call when it exists, before any QML: lets the app choose light or dark.
    static void allowColorSchemes();

    // Runs one test with the event loop, then exits the app. `project`: the
    // folder `edit-file` paths are relative to.
    UiScript(const QString &test, const QDir &project);
    bool start();

private:
    void step();
    void finish(const QString &problem);
    // Empty if the step worked; `retry` if it may work later.
    QString run(const Spec &step, bool &retry);

    QString m_file;
    int m_index = 0;
    QDir m_project;
    QList<Spec> m_steps;
    qsizetype m_next = 0;
    QElapsedTimer m_waiting;
    bool m_holding = false;
    QTimer m_timer;
    QHash<QString, QByteArray> m_originals; // files `edit-file` changed
};
