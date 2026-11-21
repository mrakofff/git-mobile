# Задача: E7 — Live Activities для pipelines (+ push по решению E6)

**Статус:** done (влито 2026-11-21, 333a7ae; на устройстве не проверено). Скоуп расширен по просьбе пользователя: ряд стадий с deep link на каждую, подписки на все pipelines ветки/проекта (только пока приложение живо, без push)
**GitHub:** [#20](https://github.com/mrakofff/git-mobile/issues/20) (только local-вариант; push — после разморозки E6)
**Создана:** 2026-11-20
**План:** .claude/plans/2026-11-20-extensions-and-pro.md

+++ ### Цель

Статус pipeline на lock screen и в Dynamic Island: запуск из приложения
(«отслеживать»), обновление, завершение. Pro.

+++ ### Скоуп

- `ActivityAttributes` `PipelineActivityAttributes` (проект, ref, id;
  `ContentState`: статус, стадия, прогресс, duration) — в shared membership.
- Расширение `GitMobileWidgets` (из E3): Live Activity UI — lock screen,
  Dynamic Island compact/expanded/minimal; тап → deep link на pipeline.
- Запуск: кнопка «Отслеживать» в `GitLabPipelineDetailView`
  (`Activity.request`); остановка по терминальному статусу; Retry — рестарт.
- Обновление, вариант по решению E6:
  - **local** (по умолчанию, без сервера): обновления из приложения
    (foreground + BG fetch), явная пометка в UI «обновляется при открытии»;
  - **push** (если go в E6): регистрация push-to-start/update токенов на сервере.
- Гейт Pro; `NSSupportsLiveActivities=YES` в Info.plist.

+++ ### ЗАПРЕЩЕНО трогать

- Логику Retry/Cancel pipeline (`LiveGitLabPipelineActionService`) — только
  читать статусы.
- Серверную часть (если go — отдельной задачей по плану E6).

+++ ### Критерии приёмки

- Активность стартует из детали pipeline, видна на lock screen и в Dynamic
  Island (симулятор), меняет статус по ходу pipeline, завершается сама.
- Без Pro — не стартует, показывает paywall.
- Скриншоты всех presentation-ов.

+++ ### Порядок / Связи / Открытые вопросы

- Зависит от E3 (таргет виджетов). E6 заморожена → только local.
- Открыто: лимит числа одновременных активностей (iOS ограничивает).
