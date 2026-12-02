# Docs Router — что читать по типу задачи

AGENTS.md автозагружается всегда и держит только каркас. Профилированное
чтение — по таблице; «не читать» — чтобы не жечь контекст на
нерелевантных доках.

| Профиль задачи | Читать обязательно | По надобности | Не читать |
|---|---|---|---|
| `ui-dev` — экран/фича в GitMobile/Features | AGENTS.md, [code-style.md](code-style.md) (UI-раздел) | [process.md](process.md) (ярусы проверок), LESSONS_LEARNED по затронутой области, исходники DesignSystem | GitMobileTests целиком, Core/API внутренности |
| `api-dev` — модель/эндпоинт в Core/API | [code-style.md](code-style.md) (Swift-раздел) | GitLab/GitHub API docs (источник истины — AGENTS.md), Core/Cache устройство | фичевые views |
| `session-dev` — аккаунты/сессии/кэши | [code-style.md](code-style.md) (per-account кэш), AppSession.swift | GitLabAccountIndexStore, KeychainGitLabCredentialStore, [PROVIDER_ABSTRACTION_PLAN.md](../../docs/PROVIDER_ABSTRACTION_PLAN.md) | фичевые views |
| `pipeline-dev` — Pipelines | [code-style.md](code-style.md), список файлов Features/Pipelines | LESSONS_LEARNED (trace/diff пункты), API pipelines/jobs docs | |
| `planning` — план новой фазы/фичи | [process.md](process.md), [process/coordinator.md](process/coordinator.md) | process/linear.md (постановка тикета, [templates/ticket.md](templates/ticket.md)), LESSONS_LEARNED целиком | |
| `review` — приёмка работы воркера/агента | [process/coordinator.md](process/coordinator.md) §3, [process/commits.md](process/commits.md) | [process/workspaces.md](process/workspaces.md) (закрытие воркспейса) | |

Спорный случай (UI + API сразу) — прочитать оба профиля обязательных
колонок.
