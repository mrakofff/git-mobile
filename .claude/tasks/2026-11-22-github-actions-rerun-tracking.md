# Задача: GitHub Actions — rerun/cancel и отслеживание (G2 из плана паритета)

**Статус:** done (2026-11-22, влито в main; ждёт проверки на устройстве). Не проверено на живом аккаунте: фактическое поведение rerun/cancel (задержка смены статуса после POST, права токена), Live Activity на устройстве. Виджет Pipelines получает GitHub через общий снапшот Home; отдельной работы не потребовалось.
**Создана:** 2026-11-22
**План:** .claude/plans/2026-11-21-github-parity.md

+++ ### Цель

Довести Actions для GitHub до уровня GitLab-pipelines по действиям и Pro-функциям:
(A) повторный запуск и отмена; (B) отслеживание run: Live Activities, подписка на
ветки, виджет/плитка Pipelines на Home.

+++ ### Скоуп

Часть A — действия (горизонт `.pipelineActions`):
- `POST /actions/runs/{id}/rerun`, `/rerun-failed-jobs`, `/actions/jobs/{id}/rerun`,
  `/actions/runs/{id}/cancel` (docs GitHub REST — источник истины; 403/409/422
  → понятные ошибки; право `actions:write` у токена).
- UI в экране run: Retry (всё / только упавшие), Cancel, Retry джобы — через
  существующие pipeline-действия; для GitHub показывать только применимое.
- После действия — обновление состояния (учесть устаревшую строку, как в задаче
  2026-11-21-pipeline-job-retry-stale).

Часть B — отслеживание (горизонты `.pipelineTracking`, `.homePipelines`):
- Нейтральная подписка (`PipelineSubscription`) должна уметь GitHub: идентификатор
  проекта/ref, опрос состояния run по ветке, deep link на экран run (парсер ссылок
  сейчас GitLab-only), маппинг статусов в `PipelineActivityState`.
- Кнопка «Отслеживать» в run и в списке веток (как у GitLab, иконка
  `PipelineTrackingSymbol`), Pro-гейт/paywall те же.
- Home: загрузчик pipelines для GitHub (`homePipelinesLoader`) — runs последних
  активных/упавших; плитка Pipelines в виджетах — по возможности через общий
  snapshot; если требует отдельной большой работы — вынести в отчёт, не раздувать.

+++ ### ЗАПРЕЩЕНО трогать

- Поведение GitLab: тесты GitLab Pipelines/Live Activities/Home остаются зелёными.
- Не читать токены из keychain/`gh auth token`, не вводить их в симулятор.
- Стадии по `needs` — отдельная отложенная задача (G1.5).
- push на remote.

+++ ### Критерии приёмки

- Сборка; точечные тесты: клиент (методы/URL/ошибки), адаптеры действий, маппинг
  состояния для tracker, парсер deep link GitHub, Home-загрузчик.
- Фикстуры ответов снимать с публичных репозиториев через `gh api` (только чтение;
  rerun/cancel на чужих репо не вызывать).
- DEBUG-фикстуры и скриншоты в симуляторе, где можно без токенов; остальное —
  проверка на устройстве за пользователем (сказать явно).
- Один полный сьют перед вливанием; влитие в локальный main `--no-ff`, без push.

+++ ### Порядок / Связи / Открытые вопросы

- Подзадачи A → B (B не блокирует влитие A: можно вливать частями).
- Открыто: опрос без push — как и у GitLab, только пока приложение открыто.

+++ ### План реализации (2026-11-22, worktree-агент)

Часть A (`.pipelineActions`):
- `GitHubRESTRequest` умеет POST без тела; 201/202 с пустым `{}` — норма. Ошибки 409/422
  мапятся в `.validation` (rejected, не «доставка неизвестна»), 403 — `.forbidden`.
- `GitHubPipelineActionService` (`GitLabPipelineActionServing`): `retryPipeline` =
  `rerun-failed-jobs`, новый `rerunPipeline` = `rerun` (все jobs), `cancelPipeline` = `cancel`,
  `retryJob` = `jobs/{id}/rerun`; после POST ответ пуст — run/job перечитывается GET и
  возвращается для reconcile. cancel/play job у GitHub нет.
- Протокол сервиса получает `supportedActions` (по умолчанию все GitLab-действия, без
  `rerunPipeline`); модель действий фильтрует по нему, UI не показывает неприменимое.
  Новый `GitLabPipelineActionKind.rerunPipeline` ("Re-run all jobs").
- Тулбар run: при нескольких действиях — Menu, при одном — кнопка как у GitLab.
- Манифест GitHub += `.pipelineActions`.

Часть B (`.pipelineTracking`, `.homePipelines`):
- `GitHubProjectOverviewAdapter: GitLabProjectPipelineFinding` (runs?branch=…; из последних
  10 — самый свежий активный, иначе самый свежий) — подписки/Live Activity работают на
  существующем нейтральном трекере (loader уже GitHub).
- `PipelineActivityStateMapper.projectPath` понимает `…/actions/runs/N`.
- Deep link: `owner/repo/actions/runs/N` → `.pipeline` (разбор без маркера `-`).
- Кнопка «follow» в списке веток — гейт `supports(.pipelineTracking)` вместо id провайдера.
- Home: `GitHubHomePipelinesLoader` (`/user/repos?sort=pushed` + runs по репо); протокол
  Home-загрузчика получает `loadPipelines(projectID:perPage:)` с дефолтом через GitLab-эндпоинт;
  плитка виджета Pipelines идёт через уже нейтральный снапшот Home — отдельной работы нет.
- Манифест GitHub += `.pipelineTracking`, `.homePipelines`.

Критерии: сборка; точечные тесты (клиент POST/ошибки, сервис, модель действий, finder,
mapper projectPath, deep link, Home-загрузчик); GitLab-тесты Pipelines/Home зелёные; один
полный сьют; DEBUG-фикстура со скриншотами.
