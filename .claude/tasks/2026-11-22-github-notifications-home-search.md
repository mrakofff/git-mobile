# Задача: GitHub уведомления, Home и Search (G5 из плана паритета)

**Статус:** in-progress (2026-11-22)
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

+++ ### Порядок / Связи

- После G4. Следом: G6 запись.
