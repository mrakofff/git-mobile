# Задача: Настройка внешнего вида (System / Light / Dark)

**Статус:** in-progress, приоритет 1
**Создана:** 2026-11-15
**GitHub:** https://github.com/mrakofff/gitlab-mobile/issues/12

+++ ### Цель
Добавить выбор внешнего вида приложения: System / Light / Dark. Сейчас тема только системная, выбрать светлую внутри приложения нельзя.

+++ ### Диагноз (по коду, 2026-11-15)
- Настройки внешнего вида нет: в `AccountView` нет секции, в `Glab/App/GlabApp.swift` и `GlabTheme.swift` нет `preferredColorScheme` / `overrideUserInterfaceStyle`, в Info.plist нет `UIUserInterfaceStyle`.
- Цвета в `Glab/Resources/Assets.xcassets/Glab*.colorset` адаптивные (есть light- и dark-вариант), поэтому приложение следует системной теме. Если система сейчас в тёмном режиме, приложение тёмное.
- Коммит `e15069e` («light palette») перевёл навигационный chrome на светлый и акцент на systemBlue, но выбор темы не добавил.

+++ ### Скоуп (разрешено трогать)
- `Glab/Core/DesignSystem/`: enum `GlabAppearance` (system / light / dark) с маппингом в `ColorScheme?` и `UIUserInterfaceStyle`.
- Хранение: `UserDefaults` (как в остальных сторах проекта).
- `Glab/App/GlabApp.swift`: применить выбор на корне через `.preferredColorScheme(...)`. Если UIKit-экраны (nav bar, diff collection view) не переключаются, добавить `overrideUserInterfaceStyle` на окна.
- `Glab/Features/Account/AccountView.swift`: новая секция «Appearance» с одним сегментированным пикером (System / Light / Dark), в одну строку, компактно.

+++ ### ЗАПРЕЩЕНО трогать
- Core/API, Core/Session, Todos-модели.
- Цветовые ассеты и палитру (это отдельная задача).

+++ ### План
1. enum `GlabAppearance` + хранение в `UserDefaults` → verify: сборка.
2. Секция Appearance в `AccountView` → verify: скриншот экрана Account.
3. Применение на корне в `GlabApp` (+ UIKit при необходимости) → verify: переключение в симуляторе, выбор сохраняется после перезапуска.
4. Проверка Home, Repository, MR diff, Markdown в трёх режимах → verify: скриншоты light/dark/system.
5. Глубокое ревью своих изменений (AGENTS.md) → исправить найденное.

+++ ### Критерии приёмки
- [ ] Выбор System / Light / Dark в Account, сохраняется после перезапуска.
- [ ] Light и Dark переключают весь UI: nav bar, списки, diff, код в Markdown.
- [ ] System следует системной теме и меняется вместе с ней.
- [ ] Скриншоты в симуляторе трёх режимов; сборка зелёная.
- [ ] Тесты только если нужны для маппинга/хранения (AGENTS.md: не писать тесты ради тестов).

+++ ### Открытые вопросы
1. Дефолт: System (стандарт iOS) или Light (как было раньше)?
2. Место: Account, потому что это единственный экран с настройками. Подходит?
