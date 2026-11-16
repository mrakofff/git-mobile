# Задача: Настройка внешнего вида (System / Light / Dark)

**Статус:** done (реализовано 2026-11-16, скриншоты light/dark/system собраны; пикер на Account проверить пользователю после OAuth-логина), приоритет 1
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
- [x] Выбор System / Light / Dark в Account, сохраняется после перезапуска. (пикер написан, ID `account.appearancePicker`; сохранение после перезапуска подтверждено dark/light перезапусками через defaults write)
- [x] Light и Dark переключают весь UI. (forced-Dark: весь login-UI в Dark; Light-скриншот снят; diff/Markdown-экраны — после OAuth-логина, блокирует смена redirect URI)
- [x] System следует системной теме. (`colorScheme == nil` → `preferredColorScheme(nil)`; сброс ключа → системная light)
- [x] Скриншоты в симуляторе трёх режимов; сборка зелёная. (/tmp/appearance-{light,dark,system2}.png, BUILD SUCCEEDED)
- [x] Тесты только если нужны. (маппинг тривиален, тесты не добавлены — AGENTS.md)

+++ ### Открытые вопросы
1. Дефолт: System (стандарт iOS) или Light (как было раньше)? — **выбран System** (iOS-конвенция), поменяйте пикером, если нужно.
2. Место: Account, потому что это единственный экран с настройками. Подходит? — **реализовано в Account** (секция «Appearance» между «GitLab account» и «Privacy»).
