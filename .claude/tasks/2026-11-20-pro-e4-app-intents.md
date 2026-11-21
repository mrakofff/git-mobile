# Задача: E4 — App Intents, Shortcuts, Spotlight

**Статус:** open
**GitHub:** [#18](https://github.com/mrakofff/git-mobile/issues/18)
**Создана:** 2026-11-20
**План:** .claude/plans/2026-11-20-extensions-and-pro.md

+++ ### Цель

Системная интеграция: Shortcuts, Siri, Action Button, Spotlight — по данным
снимка и deep link-ам. Pro.

+++ ### Скоуп

- App Intents (в основном таргете — App Intents не требуют extension при
  `AppIntentsPackage`; extension добавлять только если нужно исполнение вне
  процесса приложения):
  - `OpenMergeRequestIntent`, `OpenInboxIntent`, `OpenPipelineIntent`
    (через deep link).
  - `ReviewQueueIntent` — возвращает список MR на ревью из снимка
    («что у меня на ревью?»), с интерактивным snippet.
  - `AppShortcutsProvider` с готовыми фразами (рус/англ локализация).
- Spotlight: `CSSearchableItem` / `IndexedEntity` для недавних проектов
  и MR из снимка; индекс обновляется писателем снимков, чистится при выходе
  из аккаунта (per-account).
- Гейт: intents без Pro возвращают понятную ошибку «Нужна подписка Pro»
  (не молчаливый отказ).

+++ ### ЗАПРЕЩЕНО трогать

- Мутирующие intents (approve/merge) — отдельное решение пользователя;
  не добавлять без явного слова.
- Индексирование содержимого репозиториев (только метаданные из снимка).

+++ ### Критерии приёмки

- В Shortcuts доступны интенты; запуск открывает приложение на нужном
  экране; «что на ревью» отдаёт список.
- Spotlight находит недавний проект/MR, тап открывает экран; после logout
  элементы исчезают.
- Тест: маппинг снимок → entity; гейт Pro.

+++ ### Порядок / Связи / Открытые вопросы

- Зависит от E1, E2. Не конфликтует с E3 по коду, но pbxproj — после E3.
- Открыто: нужен ли отдельный extension-таргет (решить на старте по
  необходимости out-of-process исполнения).
