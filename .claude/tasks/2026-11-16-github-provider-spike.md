# Задача: GitHub provider — research/spike (read-only горизонт)

**Статус:** in-progress (старт 2026-11-16)
**Linear:** [LSD-769](https://linear.app/lsd-inc/issue/LSD-769)
**Создана:** 2026-11-16
**План-док:** docs/GITHUB_PROVIDER_SPIKE_PLAN.md (создаётся задачей, research-выводы фиксируются там)

+++ ### Цель

Проверить на практике, что провайдер-шов (`GitProvider`/`SessionProviders`)
готов ко второму провайдеру: собрать read-only горизонт GitHub-провайдера
(PAT sign-in → список репозиториев → файлы → файл → коммиты), фиксируя все
места, где шов протекает GitLab-типами. Спайк, не продакшен.

+++ ### Диагноз (по коду, 2026-11-16)

- `SessionProviders` (Core/Providers/GitProvider.swift) — 36 wire-протоколов
  из ~28 feature-вертикалей, 61 упоминание `GitLab*` в самом файле. Нейтральных
  шов-типа три: `Project` (inc.1), `Commit`+`Repository` (inc.2).
- Все нейтральные протоколы бросают `GitLabSessionClientError` и принимают
  `GitLabCacheRefreshBehavior` / `GitLabAPIAccess`; `GitLabAccountID` — в 78
  feature-файлах, `GitLabAPIAccess` — в 40.
- Инфраструктура в `Providers/GitLab/{API,Authentication,Session,Cache}`
  (~10k строк) — по сути большая часть провайдер-агностична, но Glable-именована:
  пагинация, retry, coalescer, response cache, keychain.
- Композиционный корень: `SignedInShellView.init` жёстко создаёт `GitLabProvider`
  (строка ~272). Выбора провайдера нет.

+++ ### Скоуп (разрешено трогать)

- `GitMobile/Providers/GitHub/` — новый каталог: session, REST client, wire DTO,
  адаптеры, `GitHubProvider` (спайк-версия).
- `Providers/GitLab/Session/GitLabStoredSession.swift` — добавить поле
  `providerID` (с дефолтом "gitlab", tolerant decode — старые сохранённые
  сессии должны подниматься).
- Sign-in: PAT-флоу получает выбор провайдера (GitLab / GitHub).
- `Core/Providers/`: минимальный `ProviderSessionError` (мини-версия нейтральной
  ошибки) — полный выпрямитель ошибок за пределами спайка.
- Композиционный корень: выбор провайдера по `session.providerID`.

+++ ### ЗАПРЕЩЕНО трогать

- Остальные 33+ wire-протокола вертикалей (Issues, MRs, Pipelines, Todos, …) —
  НЕ нейтрализовать в спайке; стабы-заглушки, отдающие notFound.
- `GitMobile/Providers/GitLab/` — не рефакторить, не переименовывать.
- Мутации (star, merge, approve, создания) — только чтение; Star/Clone в
  симуляторе не нажимать (реальный аккаунт).
- Кэши/keychain: не менять схемы хранения (per-account кэш — правило code-style).

+++ ### Прогресс

- Шаг 1 (research) — done. `docs/GITHUB_PROVIDER_SPIKE_PLAN.md`: GitHub
  контракты (Bearer PAT, Link-пагинация, lazy tree, readme, commits) +
  шов-инвентарь. Ключевой вывод: ни один протокол SessionProviders не
  нейтрален по сигнатурам — GitHub-адаптер обязан конструировать
  `GitLabSessionClientError(.api(GitLabAPIError))`, `GitLabResourcePage`
  и пр. Отдельный `ProviderSessionError` в спайке НЕ делаем: нейтральную
  ошибку пришлось бы менять во всех 36 протоколах (Phase C-масштаб).
  `GitLabAPIError` уже провайдер-агностичен по смыслу — мапим в него.
- Шаг 2 (client) — done. `Providers/GitHub/`: `GitHubHost` (cloud
  api.github.com vs /api/v3 self-hosted), `GitHubRESTClient` (Bearer,
  Link rel=next parse, x-ratelimit-remaining→rateLimited),
  `GitHubAuthorization`, `GitHubStoredSession`/`GitHubUserSummary`/
  `GitHubCredential` (PAT-only, spike), `GitHubPersonalAccessToken
  Authenticator` (/user check; GitHub не даёт token-metadata endpoint —
  scope-проверка де-факто откладывается на реальные запросы).
  10 unit-тестов GitHubRESTClientTests — зелёные (404/401/403,
  rate-limit, Link parse, modular dates, Accept override, пути).
- Шаг 3 (wire DTO) — done. `GitHubWireModels.swift` (Repository/Commit),
  `GitHubTreeModels.swift` (TreeEntry/TreeResponse/Branch/Tag),
  `GitHubContentModels.swift` (ContentEntry dir|file, FileContent
  base64 с \n-переносами, oversized → null content → isTooLarge).
  Tolerant decode: `private`/`protected`/`fork`/`archived`/`size`
  decodeIfPresent с дефолтами, commit-сигнатуры author↔committer
  fallback → («(unknown)», epoch). 14 fixture-тестов
  GitHubWireModelsTests + 10 REST — все зелёные.

+++ ### План

1. Research-фиксация: `docs/GITHUB_PROVIDER_SPIKE_PLAN.md` — вопросы 1–5
   (ошибка/пагинация/blame/diff/CI) → verify: док написан, вопросы имеют
   ответ или флаг «open». ✅ 2026-11-16
2. `GitHubSession` + `GitHubRESTClient` (Bearer, parse `Link` header,
   error mapping) → verify: build + unit-тесты Link-parse/404/403.
   ✅ 2026-11-16 — 10/10 тестов. Решение: `ProviderSessionError`
   отложен; мапим GitHub-ответы в `GitLabAPIError` (провайдер-агностичен
   по кейсам) внутри `GitLabSessionClientError.api`.
3. Wire DTO-минимум: `GitHubRepository`, `GitHubCommit`, `GitHubTreeEntry`,
   `GitHubBranch` (tolerant decode, fixture-JSON тесты — правило code-style
   «тесты не зависят от сети») → verify: fixture-тесты.
   ✅ 2026-11-16 — 14/14 GitHubWireModelsTests.
4. Адаптеры: `Project(GitHubRepository)`, `RepositoryLoading` (tree/branches/
   tags/search), `CommitLoading` (без diff в v1 — спросить) → verify: build.
5. `GitHubProvider: GitProvider` — конформ только доступной частью;
   недоступные капабилити — стабы с notFound (спайк-костыль, пометить
   `// SPIKE:` в коде) → verify: build + launch.
6. Композиционный корень: выбор провайдера по `session.providerID`,
   PAT sign-in — выбор GitLab/GitHub → verify: симулятор.
7. Смок-прогон: PAT sign-in → Home (repo list) → Repo detail → file tree →
   файл → commits → verify: скриншоты, интерактивные тапы.
8. Self-review (AGENTS.md): глубокое ревью своих изменений; найденное —
   чинить до доклада.

+++ ### Критерии приёмки

- Спайк-горизонт работает в симуляторе: sign-in PAT → список реп → файлы →
  файл → коммиты (скриншоты в докладе).
- `docs/GITHUB_PROVIDER_SPIKE_PLAN.md` фиксирует: какие обобщения
  потребовались, какие расхождения API найдены, что делегируется follow-up.
- Полный тест-сьют один раз перед докладом, без нового негатива к базе
  (7 perf-бюджетов — известная база).
- Коммит — только по явному слову пользователя.

+++ ### Открытые вопросы

- Blame: GitHub REST blame нет; GraphQL v4 имеет. Спайк: скрыть кнопку
  blame для GitHub, решение по GraphQL — в док.
- Diff коммита: GitHub отдаёт `files[].patch` в payload — входит ли в спайк
  (маппинг patch в нейтральную diff-форму) или остаётся в доке.
- Tests/cache-шип: не пострадать от live-API в скорость; GitHub rate limit 5000/h —
  не проблема для спайка.
