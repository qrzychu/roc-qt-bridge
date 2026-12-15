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
//   placeholder. (tabs "..") and (list-view "..") by accessible name.
//   (test-id "..") is any item, by its `objectName`.
// Steps: click, hold (press for a second), toggle, fill <control> "text", type <control> "text" (adds to
//   what is there), set-slider <control> 20, key-press "Return", wait <ms>, show (prints the screen),
//   screenshot "file.png", await-work (does nothing: expectations wait);
//   select <tabs> "tab" (its text, or a property `key`);
//   expect-visible, expect-absent, expect-checked, expect-unchecked,
//   expect-enabled, expect-disabled, expect-text <control> "value".
//   (edit-file "main.roc" "old" "new") changes a file of the app, to test hot
//   reload; the file is put back afterwards.
// Steps for a drawing or anything else, at places in thousandths of its size:
//   wheel <control> x y dx dy (pixels; down and right are positive, 48 is a notch),
//   ctrl-wheel <control> x y notches (up is positive), pinch <control> x y scale,
//   hover <control> x y, drag <control> x0 y0 x1 y1 steps (one without a distance
//   is a click), shift-drag (the same), alt-lasso <control> x y x y ...,
//   key-press <control> "Ctrl+ArrowLeft" (focuses it first);
//   expect-canvas-pixel <control> x y "#rrggbb" tolerance (in pixels of the control).
// Marks of a `Drawing` (Drawing.h), by layer and id: click-mark <control> "layer" 3,
//   expect-mark-count <control> "layer" 12, expect-a11y-label <control> "layer" 3 "text".
// Rows of a list view, by the objectName of the delegate: select-row <list> "3"
//   (clicks it), activate-row <list> "3" (and presses Return), expect-row-selected
//   <list> "3" (the delegate is `highlighted`).
// Setup: (setup (window-size 420 236))
//
// Apps are in light colours; set ROC_QT_TEST_THEME=dark to see the others.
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
    // Call when it does: light, or dark if ROC_QT_TEST_THEME is `dark`. Without
    // this there is neither, and styles do what they like.
    static void setTheme();

    // Runs one test with the event loop, then exits the app. `project`: the
    // folder `edit-file` paths are relative to.
    UiScript(const QString &test, const QDir &project);
    bool start();

private:
    void step();
    void finish(const QString &problem);
    // Empty if the step worked; `retry` if it may work later.
    QString run(const Spec &step, bool &retry);
    // The steps at a place in a control, and those for marks and rows.
    QString gesture(const Spec &step, QQuickItem *item, QQuickWindow *window, bool &retry);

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
