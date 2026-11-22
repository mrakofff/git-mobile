# Задача: GitHub Actions, чтение (G1 из плана паритета)

**Статус:** done (2026-11-22, влито 3b0b823). Не проверено на живом аккаунте; `action_required` показывается как Manual; стадии по `needs` — возможный G1.5.
**GitHub:** —
**Создана:** 2026-11-21
**План:** .claude/plans/2026-11-21-github-parity.md

+++ ### Цель

Раздел Pipelines для GitHub-проектов: список runs, деталь run (jobs),
логи job. Сейчас раздел скрыт, потому что для GitHub он заглушка.

+++ ### Скоуп

- Источник истины: документация GitHub REST API (Actions: workflow runs,
  workflow jobs). Эндпоинты: `GET /repos/{o}/{r}/actions/runs`,
  `/actions/runs/{id}`, `/actions/runs/{id}/jobs`, `/actions/jobs/{id}/logs`
  (редирект на текст/архив: лимит размера, обработка истёкшей ссылки).
- Модель: один run = один pipeline, jobs в одной синтетической стадии
  (порядок по `started_at`); граф `needs` REST не отдаёт. Предпочтительно
  адаптерами на существующие pipeline-модели (как адаптеры commits/
  repository), без массового переименования GitLab-типов; зафиксировать
  решение в отчёте.
- Маппинг статусов: `status` (queued, in_progress, completed, waiting,
  requested, pending) + `conclusion` (success, failure, cancelled, skipped,
  timed_out, action_required, neutral, stale, startup_failure) в
  существующий словарь CI-статусов; неизвестные значения не должны падать.
- Горизонт `.pipelines` в манифесте GitHub, раздел и плитка Pipelines
  появляются у GitHub-проектов; пагинация через `Link`; rate limit.
- Overview проекта: «последний run» (без выдуманных счётчиков: то, чего
  нет, остаётся «–»).
- Для GitHub скрыть то, чего в G1 нет: Retry/Cancel/Play (pipeline actions),
  кнопку «Отслеживать»/Live Activities (deep link парсер пока GitLab-only).

+++ ### ЗАПРЕЩЕНО трогать

- Поведение GitLab: тесты GitLab Pipelines должны остаться зелёными.
- Не читать токены из keychain/`gh auth token` и не вводить их в симулятор.
- Retry/Cancel для GitHub, Live Activities для GitHub: это G2.

+++ ### Критерии приёмки

- Для GitHub-аккаунта в проекте есть Pipelines: список runs, деталь с jobs,
  лог job; статусы читаемы; пустое состояние и ошибка.
- Фикстуры реальных ответов (снять через `gh api` на публичном репозитории),
  тесты клиента, маппинга статусов и адаптеров.
- Скриншоты в симуляторе, если возможно через DEBUG-фикстуру; иначе финальная
  проверка на устройстве остаётся пользователю (сказать в отчёте).

+++ ### Порядок / Связи / Открытые вопросы

- Следующие шаги: G2 (rerun/cancel, Live Activities, виджет), G3 (Issues).
- Открыто: один workflow-run на коммит может быть несколькими workflows;
  по умолчанию показываем как отдельные pipelines.
