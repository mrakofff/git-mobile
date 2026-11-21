# Задача: E2 — фундамент extension-ов: App Group + snapshot store

**Статус:** done (принято 2026-11-20, 55ed718)
**GitHub:** [#15](https://github.com/mrakofff/git-mobile/issues/15)
**Создана:** 2026-11-20
**План:** .claude/plans/2026-11-20-extensions-and-pro.md

+++ ### Цель

Дать extension-ам способ читать данные приложения без сетевого стека:
App Group-контейнер и компактные JSON-снимки, которые пишет основное приложение.

+++ ### Скоуп

- Entitlements-файл основного таргета: App Group
  `group.com.low-skilled-developers.git-mobile` (+ подписать в pbxproj).
- Новый каталог shared-кода, компилируемый и в приложение, и в будущие
  extension-таргеты (синхронизированная папка/общий target membership;
  не переносить `Core/` целиком):
  - `SharedSnapshot` (Codable): счётчики (MR на ревью, assigned MR, todos,
    failed pipelines), top-N строк MR/issues/todos (id, title, project,
    state, webURL, updatedAt), статусы последних pipelines; `accountID`,
    `generatedAt`, `schemaVersion`.
  - `SnapshotStore`: atomic write/read JSON в App Group, per-account файл
    (per-account кэш — правило code-style).
  - `ProEntitlementSink` реализация (флаг Pro в App Group UserDefaults) для E1.
- Писатель снимков в приложении: после обновления Home/Inbox/Todos
  (`HomeDashboardModel` и `GitLabTodoNotificationManager` уже тянут эти данные)
  + из `UIBackgroundModes=fetch`.
- `WidgetCenter.shared.reloadAllTimelines()` после записи (пока без виджетов —
  только вызов за `#if canImport(WidgetKit)`; без заглушек).
- Deep link: убедиться, что `GitLabDeepLinkParser` разбирает все URL,
  которые будут класть в снимки (MR/issue/pipeline/todo); недостающее —
  аддитивно.

+++ ### ЗАПРЕЩЕНО трогать

- Схемы существующих кэшей и keychain (keychain access group — в E5).
- Перенос `AppSession`/`Core/API` в package.
- Нейтрализацию провайдер-шва (снимок строится из того, что уже отдаёт GitLab).

+++ ### Критерии приёмки

- Приложение после обновления Home пишет снимок; файл в App Group читается
  обратно, `schemaVersion` проверяется (старый/неизвестный — игнор, не краш).
- Тесты: encode/decode round-trip, неизвестная версия, пустой/битый файл,
  изоляция аккаунтов.
- Снимок ≤ ~50 KB на аккаунт (assert в тесте на фикстуре с N=20 строк).
- Сборка + launch в симуляторе без регрессий.

+++ ### Порядок / Связи / Открытые вопросы

- Блокирует E3, E4, E5. Независима от E1 (sink подключается при мерже обеих).
- Первым шагом проверить, что App Group работает с Personal Team (бесплатный аккаунт); если нет — пересмотреть план (UserDefaults/файлы в Caches не шарятся между процессами).
- Открыто: bundle/group ID (вопрос 4 плана).
