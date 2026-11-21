# Задача: Retry джобы — устаревшая строка и вводящая в заблуждение ошибка

**Статус:** open (стартовать после влития E7: правка в том же `GitLabPipelineDetailView`)
**GitHub:** —
**Создана:** 2026-11-21
**План:** —

+++ ### Цель

Retry уже перезапущенной джобы не должен выглядеть как «нет прав». Экран
должен показывать актуальный запуск, а ошибка — говорить, что произошло.

+++ ### Что обнаружено (2026-11-21, проверено через glab на gitlab.com)

Пользователь получил алерт «Couldn’t update pipeline / Your account does not
have permission to do that» при retry джобы
`low-skilled-developers/platform/platform`, job 18249178472.

- Права в порядке: Owner, `main` разрешён; GraphQL `updatePipeline` и
  `updateBuild` = true.
- Джоба упала в 19:11, в 19:13 GitLab создал её копию 18249248115 (success в
  19:19). Старая джоба стала `retryable: false` (GraphQL).
- Приложение переводит любой HTTP 403 в `.forbidden` →
  «Your account does not have permission to do that»
  (`Core/Providers/ProviderError.swift`), поэтому причина скрыта. Что именно
  вернул GitLab в теле 403, не проверено (без мутации не воспроизвести).
- Скорее всего экран держал устаревший список джобов: после успешного retry
  старая строка осталась с кнопкой Retry, второй тап дал 403.
- Заголовок алерта берётся из `GitLabPipelineDetailView.swift:167`; в
  `GitLabPipelineActionFailure` уже есть кейс `.stale` («The pipeline or job
  changed…»), но 403 в него не попадает.

+++ ### Скоуп

1. После успешного retry джобы/пайплайна обновлять детали, чтобы старая
   строка заменялась актуальным запуском.
2. 403 на retry джобы показывать как «This job was already retried. Refresh to
   see the latest run» (через `.stale` или отдельный кейс) и сразу
   обновлять экран. Остальные 403 оставить как есть.
3. Точечный тест на маппинг 403 retry → stale-сообщение.

+++ ### ЗАПРЕЩЕНО трогать

- Эндпоинты retry/cancel и их `requires: .write` (запрос корректен, это
  `POST /projects/:id/jobs/:id/retry`, как в документации GitLab).
- Общий маппинг 403 в `ProviderError` для остальных действий.

+++ ### Критерии приёмки

- Повторный retry той же джобы не показывает «нет прав»: экран обновляется,
  видна актуальная копия, пользователь видит понятное сообщение.
- Настоящий 403 (нет роли/защищённая ветка) сохраняет прежний текст.
- Точечные тесты зелёные.

+++ ### Порядок / Связи / Открытые вопросы

- Зависит от E7 (merge): оба меняют `GitLabPipelineDetailView`.
- Открыто: нужен ли отдельный текст для 403 на защищённой ветке («needs
  permission to push or merge on this branch»), см. наблюдение по
  `gitlab.xbet.lan`, где `main` закрыт для Developer.
