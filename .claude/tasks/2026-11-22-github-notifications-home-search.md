# Задача: GitHub уведомления, Home и Search (G5 из плана паритета)

**Статус:** done (2026-11-22, влито в main 1483f48; ветка worktree-agent-a7410089cedf40e11:
ab748af, 229161f, c214c09, d936d99, b969ee8)
**Создана:** 2026-11-22
**План:** .claude/plans/2026-11-21-github-parity.md

+++ ### Цель

Для GitHub-аккаунта заработали вкладки Inbox (уведомления), Home (карточки
«мои issues», «назначенные PR», recent/starred проекты) и Search. Сейчас там
заглушки `GitHubUnavailable*`, UI скрыт горизонтами `.todos`, `.search`,
`.homeIssues`, `.homeMergeRequests` (последние два заведены в G3/G4).

+++ ### Скоуп

- Источник истины: GitHub REST API. Inbox: `GET /notifications` (all,
  participating, пагинация, `since`), `PATCH /notifications/threads/{id}`
  (mark read) и `PUT /notifications` — запись в рамках Inbox допустима ТОЛЬКО
  если она есть в существующем UI Inbox для GitLab (mark done/read); иначе
  только чтение. Subject (Issue/PullRequest/CheckSuite/Release/Discussion),
  `reason` (assign, review_requested, mention, ...), `unread`.
- Тап по уведомлению открывает issue/PR/run в уже готовых экранах G1–G4
  (subject.url → маршрут); неизвестные типы subject — безопасный фолбэк.
- Home: «My issues», «Assigned/Review requested PR» через `/search/issues`
  (`involves:@me`, `assignee:@me`, `review-requested:@me`, `is:open`), recent
  и starred проекты (`/user/starred`, `/user/repos?sort=pushed`). Не выдумывать
  счётчики; GitLab-поведение не менять.
- Search: `/search/repositories`, `/search/issues` (issues и PR раздельно),
  `/search/users`; код (`/search/code`) — только если укладывается, иначе
  вынести. Учесть rate limit search API (30/мин): аккуратный debounce и
  понятная ошибка.
- Горизонты `.todos`, `.search`, `.homeIssues`, `.homeMergeRequests` для GitHub
  включить по мере реализации; всё, что не сделано, остаётся выключенным.
- Запись (комментарии, реакции, создание, merge) — G6, не трогать.
- Профиль пользователя и тап по упоминаниям/`#N` в markdown сейчас ведут на
  GitLab-маршруты: если дёшево — починить для GitHub (маршруты issue/PR/user),
  иначе зафиксировать ограничением.

+++ ЗАПРЕЩЕНО трогать

- Поведение GitLab: тесты GitLab Inbox/Home/Search зелёные.
- Не читать токены из keychain/`gh auth token`, не вводить их в симулятор.
- Запись на GitHub (кроме явно оговорённого mark-read, и только юнит-тестами на
  моках) не вызывать; push на remote.

+++ ### Критерии приёмки

- Для GitHub: Inbox со списком уведомлений и переходом в экраны G1–G4; Home с
  карточками; Search по репозиториям/issues/PR/users.
- Фикстуры (`gh api`, только чтение; `/notifications` и `involves:@me` требуют
  токена — для них использовать синтетические фикстуры по документации,
  помеченные как синтетические; публичный `/search/*` снимать реально).
- Тесты клиента, маппинга, адаптеров; сборка; один полный сьют перед вливанием;
  DEBUG-фикстура и скриншоты; живой аккаунт — на устройстве.

+++ ### План реализации (2026-11-22)

Архитектурные решения (как у G1–G4: адаптеры мапят GitHub-ответы на
GitLab-названные модели, без массового переименования; UI-шов один и тот же):

- **Inbox.** Inbox-фабрика не меняется: `TodosModel`/`TodosView` поверх
  `GitLabTodoLoading`+`GitLabTodoMutating` (гейт «Inbox» = горизонт `.todos`).
  Вместо включения второго шва `GitLabInboxLoading` реализуем для GitHub
  адаптер `*Adapters`-стайл поверх `GET /notifications`:
  `GitHubNotificationTodoAdapter` мапит notification → `GitLabTodo`
  (`targetType` issue/PR по `subject.type`; `reason` → `GitLabTodoAction`;
  filters: all → все, issues → `type:issue`... (targetFilter), state
  pending/done → `unread`/`read`...). Пагинация через Link-header.
  `markDone` = `PATCH /notifications/threads/{id}` (нити), `markAllDone` =
  `PUT /notifications` — запись разрешена как существующий UI-паттерн
  («mark done» уже есть в GitLab Inbox). Grade: тоже самое в `GitLabTodo`.
  Неизвестные типы subject (CheckSuite/Release/Discussion) — `targetType`
  `.unknown(type)`: `nativeRoute` nil → `todoDestination` уже падает на фолбэк
  Link по `targetURL` (предохранитель модели todo).
- **Home.** `GitHubHomeDashboardLoader: HomeDashboardLoading`:
  user = `GET /user` (маппится в `GitLabAuthenticatedUser`), секции:
  assignedIssues ← `/search/issues assignee:@me is:open type:issue`,
  assignedMergeRequests ← `/search/issues assignee:@me is:open is:pr` +
  `review-requested:@me`, recentProjects =
  `GET /user/repos?sort=pushed`, starredProjects = `GET /user/starred`.
  Маппинг
  search items → `GitLabHomeWorkItem` (id `issue:<repo>:<n>`...), тап ведёт
  на `GitLabNativeRoute.issue/mergeRequest` через resolver (repoID→fullPath).
  Горизонты `.homeIssues`, `.homeMergeRequests` включить в манифесте.
- **Search.** `GitHubSearchLoader: GitLabSearchLoading`: 4 скопа в
  `/search/*`: repositories→`.projects` (Project из `Project(repository)`),
  issues→`.issues` (`type:issue`), mergeRequests→`.mergeRequests`
  (`type:pr`), users→`.users` (search users → GitLabAPIUser). Пагинация
  GitHub search — `page`/`per_page` в Link; `total_count` в
  `GitLabSearchPage.totalCount`. Rate limit search API (30/мин): debounce
  уже 300 мс — пока не добавляем очереди, ошибка 403/429 → понятная ошибка
  rateLimited. Горизонт `.search` включить. Fixture: реальный `gh api
  /search/*` (публично), для `/notifications` — синтетические фикстуры с
  пометкой.

+++ ### Этапы и коммиты

1. Inbox: фикстуры (синтетические, помечены) + `GitHubNotificationTodoAdapter`
   + включение `.todos` + тесты + эмулятор → коммит.
2. Home: `GitHubHomeDashboardLoader` + включение `.homeIssues`/`.homeMergeRequests`
   + тесты + эмулятор → коммит.
3. Search: `GitHubSearchLoader` + включение `.search` + DEBUG-фикстурный
   экран + тесты + эмулятор → коммит.
4. Полный тест-сьют один раз, ревью диффа, LESSONS_LEARNED, статус задачи.

+++ ### Итог (2026-11-22)

- Этапы 1–3 залиты коммитами ab748af (Inbox), 229161f (Home), c214c09
  (Search), d936d99 (DEBUG-фикстуры + AppEntry); ревью-фиксы — b969ee8.
- Горизонты `.todos`, `.homeIssues`, `.homeMergeRequests`, `.search`
  включены; ProviderDisclaimerTests обновлён.
- Пагинация поиска: Link-header `next` пробрасывается через sendRaw
  (добавлено на ревью, тест `followsNextPage`).
- Фикстуры: /notifications — синтетические (помечены в док-комментарии),
  /search/* — реальные снимки `gh api`; запись GitHub — только
  юнит-тесты на моках (PATCH threads, PUT /notifications).
- Симулятор: Inbox/Home/Search DEBUG-фикстуры проверены скриншотами
  (Home-фикстура вскрыла и починила неверный ответ транспорта на
  /user/repos); на устройстве живой аккаунт не проверялся в этой
  сессии — требует ручного прогона.
- OUT-OF-SCOPE остаётся: профиль пользователя/упоминания из markdown
  (требуют UserService — G6), поиск по коду не делался (вынесено).
- Полный сьют (18:22, 1635 тестов): 5 падений = 3 перф-бюджета
  (Discussion/UnifiedDiff/Markdown) + flaky debounce project search +
  тест PR-горизонтов, пинившийся до G5. Все пять в изоляции зелёные
  (перф/debounce — известные нагрузочные); PR-горизонты переписаны
  под `.homeMergeRequests` (84a6445).
