# Localization

The native client bundles UTF-8 `Localizable.strings` from `zh-Hans.lproj` and `en.lproj`. Chinese source keys are the fallback. Add English translations to the matching English file and validate both with `plutil -lint`. This uses standard Apple localization resources and works with the current command-line Swift build.

The interface language preference is stored under `appLanguage` using stable values `system`, `zh-Hans`, and `en`. The root SwiftUI view receives the selected locale. For strings held in variables, use `L10n.text` with the selected language and `Text(verbatim:)`. Keep identifiers, paths and model IDs untranslated.

The consultation prompt follows the language of the current question, using the interface preference as a fallback. Tool identifiers remain stable. Local diagnostic summaries, historical records, skill documentation, AppKit menus and secondary screens still contain Chinese. Translate these incrementally. Prefer structured diagnostic fields and localize at presentation time as those tools are migrated. Do not translate paths or rewrite stored history.

When adding UI, test both languages for truncation and layout. Keep placeholders and their types consistent across translations.
