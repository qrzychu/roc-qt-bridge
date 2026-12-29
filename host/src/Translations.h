// The app's language (platform/Translations.roc): Qt's translators for the
// app's texts (`<qml dir>/i18n/app_<lang>.qm`, made by `roc-qt` from the app's
// i18n folder) and for Qt's own (`qt_<lang>.qm`, from Qt's translations path).
//
// QQmlApplicationEngine loads translations by itself only in `load()`, and the
// host creates the window through QQmlComponent; so this does what it would:
// install the translators, set the engine's `uiLanguage`, `retranslate()`.
#pragma once

#include "Service.h"

class QQmlEngine;

std::unique_ptr<Service> makeTranslations();

namespace translations {

// Before `engine` loads the app's QML: installs the translators of the chosen
// language, or of the default one, and sets the engine's `uiLanguage`. Every
// QQmlApplicationEngine installs a translator of its own for Qt's texts in the
// system's language; this puts the app's after it, so they are asked first.
void prepare(QQmlEngine &engine);

// The texts were made again (`roc-qt dev` after a save in the app's i18n
// folder): loads the files of the language the app has now, and retranslates.
void reload();

// The system's language, as `pl`; `ROC_QT_LANGUAGE` replaces it (UI tests set
// it to `en`).
QString systemLanguage();

} // namespace translations
