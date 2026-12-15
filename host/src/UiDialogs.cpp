#include "UiDialogs.h"

#include <QGuiApplication>
#include <QVariant>
#include <QWindow>
#include <private/qguiapplication_p.h>
#include <qpa/qplatformdialoghelper.h>
#include <qpa/qplatformtheme.h>

#include <cstring>

namespace {

class Dialog : public QPlatformFileDialogHelper
{
public:
    Dialog() { open().append(this); }
    ~Dialog() override { open().removeAll(this); }

    static QList<Dialog *> &open()
    {
        static QList<Dialog *> dialogs;
        return dialogs;
    }
    void choose(const QList<QUrl> &files)
    {
        m_files = files;
        if (files.isEmpty())
            Q_EMIT reject();
        else
            Q_EMIT accept();
    }
    bool shown() const { return m_shown; }
    bool folder() const { return options() && options()->fileMode() == QFileDialogOptions::Directory; }
    bool save() const { return options() && options()->acceptMode() == QFileDialogOptions::AcceptSave; }

    void exec() override {}
    bool show(Qt::WindowFlags, Qt::WindowModality, QWindow *) override { return m_shown = true; }
    void hide() override { m_shown = false; }
    bool defaultNameFilterDisables() const override { return false; }
    void setDirectory(const QUrl &directory) override { m_directory = directory; }
    QUrl directory() const override { return m_directory; }
    void selectFile(const QUrl &file) override { m_files = {file}; }
    QList<QUrl> selectedFiles() const override { return m_files; }
    void setFilter() override {}
    void selectNameFilter(const QString &filter) override { m_filter = filter; }
    QString selectedNameFilter() const override { return m_filter; }

private:
    QUrl m_directory;
    QList<QUrl> m_files;
    QString m_filter;
    bool m_shown = false;
};

class Theme : public QPlatformTheme
{
public:
    explicit Theme(const QPlatformTheme *original) : m_original(original) {}
    bool usePlatformNativeDialog(DialogType type) const override { return type == FileDialog; }
    QPlatformDialogHelper *createPlatformDialogHelper(DialogType type) const override
    {
        return type == FileDialog ? new Dialog : nullptr;
    }
    // As without this one.
    const QPalette *palette(Palette type) const override { return m_original->palette(type); }
    const QFont *font(Font type) const override { return m_original->font(type); }
    QVariant themeHint(ThemeHint hint) const override { return m_original->themeHint(hint); }
    Qt::ColorScheme colorScheme() const override { return m_original->colorScheme(); }
    void requestColorScheme(Qt::ColorScheme scheme) override
    {
        const_cast<QPlatformTheme *>(m_original)->requestColorScheme(scheme);
    }

private:
    const QPlatformTheme *m_original;
};

Dialog *shownDialog(uidialogs::Kind kind)
{
    for (Dialog *dialog : std::as_const(Dialog::open()))
        if (dialog->shown() && dialog->folder() == (kind == uidialogs::Folder) && dialog->save() == (kind == uidialogs::SaveFile))
            return dialog;
    return nullptr;
}

} // namespace

void uidialogs::install()
{
    if (QPlatformTheme *original = QGuiApplicationPrivate::platform_theme)
        QGuiApplicationPrivate::platform_theme = new Theme(original);
}

QString uidialogs::answer(Kind kind, const QList<QUrl> &files)
{
    if (!shownDialog(kind)) {
        const char *className = kind == Folder ? "QQuickFolderDialog" : "QQuickFileDialog";
        for (const QWindow *window : QGuiApplication::topLevelWindows()) {
            for (QObject *object : window->findChildren<QObject *>()) {
                // 2 is FileDialog.SaveFile.
                if (object->inherits(className) && (kind == Folder || (object->property("fileMode").toInt() == 2) == (kind == SaveFile))) {
                    QMetaObject::invokeMethod(object, "open");
                    break;
                }
            }
            if (shownDialog(kind))
                break;
        }
    }
    Dialog *dialog = shownDialog(kind);
    if (!dialog)
        return kind == Folder ? "the app has no folder dialog" : kind == SaveFile ? "the app has no dialog to save a file" : "the app has no dialog to open files";
    dialog->choose(files);
    return {};
}
