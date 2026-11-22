# Задача: GitHub Pull requests, чтение (G4 из плана паритета)

**Статус:** done в ветке worktree-agent-aa97d7ba22cc3e30b, ждёт merge (2026-11-22)
**Создана:** 2026-11-22
**План:** .claude/plans/2026-11-21-github-parity.md

+++ ### Цель

Раздел Merge requests (для GitHub: Pull requests) в GitHub-проектах: список,
деталь, файлы/diff, reviews и комментарии, статус проверок. Сейчас горизонт
`.mergeRequests` для GitHub выключен.

+++ ### Скоуп

- Источник истины: GitHub REST API (Pulls, Reviews, Review comments, Issue
  comments, Checks/Commit statuses). Эндпоинты: `GET /repos/{o}/{r}/pulls`
  (state, sort, пагинация `Link`), `/pulls/{n}`, `/pulls/{n}/files` (поле
  `patch`; большие/бинарные файлы без patch), `/pulls/{n}/commits`,
  `/pulls/{n}/reviews`, `/pulls/{n}/comments` (inline, привязка к строке diff),
  `/issues/{n}/comments` (общие комментарии), `/commits/{sha}/check-runs` для
  статуса проверок (если применимо к существующему UI pipelines MR).
- Адаптеры на существующие MR-модели и протоколы (`GitLabMergeRequest*`,
  diff-вьюер, discussions) — как G1/G3: без массового переименования
  GitLab-типов; решение зафиксировать в отчёте. Reviews/inline-комментарии
  GitHub → «дискуссии» GitLab-модели там, где это естественно (thread через
  `in_reply_to_id`), иначе плоско.
- Маппинг состояния: open/closed + `merged`/`merged_at`, draft, `mergeable_state`
  (clean/dirty/blocked/behind/unstable/unknown — не падать на неизвестном),
  reviewers/requested reviewers, labels, assignees, base/head ветки, additions/
  deletions/changed_files. Не выдумывать то, чего у GitHub нет (approvals-счётчик
  GitLab ≠ GitHub reviews: показывать как есть, обосновать).
- Горизонт `.mergeRequests` в манифесте GitHub; пустое состояние, ошибки,
  пагинация, rate limit; для PR вместо Issues-счётчиков корректные счётчики
  overview проекта (open PR count — через search `type:pr state:open`).
- Diff: использовать общий unified-diff рендерер (`files[].patch`); учесть
  файлы без patch (бинарные/слишком большие) — плейсхолдер.
- Скрыть то, чего в G4 нет (G6): создание PR, merge/close, approve, новые
  комментарии/ответы, реакции-запись, редактирование, resolve thread. Home
  «Assigned MRs», Inbox/Search — G5, не трогать (введи отдельный горизонт при
  необходимости, как `.issueWrite`/`.homeIssues` в G3).
- Ссылки `#N` и упоминания в markdown сейчас ведут на GitLab-маршруты —
  зафиксировать как известное ограничение или починить, если дёшево.

+++ ### План (2026-11-22, до реализации)

**Решение по моделям.** GitLab-названные MR-типы не переименовываем; GitHub
PR отображаются адаптерами в `GitLabMergeRequest` / `GitLabDiscussion` /
`GitLabDiffFile` (как G1/G3). Для того, чего в GitLab-модели нет, у
`GitLabMergeRequest` появляется одно необязательное поле `gitHub:
GitHubPullRequestInfo?` (`mergeable_state`, счётчики, сводка reviews и
check-runs); у GitLab-MR оно `nil`, поведение и тесты не меняются.

**Что меняем и почему.**
1. Wire-модели GitHub PR (`GitHubPullRequestModels.swift`): PR (список/деталь),
   reviews, inline review comments (`in_reply_to_id`, `line`/`side`,
   `diff_hunk`), files (`patch` опционален), check-runs, combined status.
   Tolerant reader, как G3.
2. `GitHubMergeRequestLoaderAdapter` (`GitHubPullRequestAdapters.swift`):
   список проекта (`/pulls`, state open/closed; merged vs closed разделяются
   по `merged_at` на клиенте с пропуском пустых страниц), деталь (`/pulls/{n}`
   + reviews + check-runs + status, дополнительные запросы терпят ошибки),
   файлы (`/pulls/{n}/files`, per_page=100, Link-пагинация), сводка diff
   из `additions/deletions/changed_files` PR. Approvals у GitHub нет:
   `loadMergeRequestApproval` отвечает `.unavailable`.
3. Дискуссии MR в `GitHubDiscussionLoaderAdapter`: issue comments (плоско, как
   в G3) + reviews (с телом или со статусом approved/changes requested) +
   inline-комментарии, склеенные в треды по `in_reply_to_id`. Позиция
   (`path`, `line`, `side`, old-line из `diff_hunk`) кладётся в
   `GitLabDiscussionPosition` с `base/start = base.sha`, `head = head.sha`,
   поэтому общий diff-вьюер показывает маркеры; outdated (`line == null`)
   попадают в «outdated». Резолва тредов в REST нет: `resolvable=false`.
4. Статус вместо readiness GitLab: карточка `GitHubPullRequestStatusView`
   (mergeable_state, check-runs, reviews) вместо GitLab-readiness/approvals;
   «approvals-счётчик» не выдумывается, показываются reviews как есть.
   Кнопка проверок открывает существующий экран MR pipelines на Actions-runs
   по `head_sha`.
5. Overview: `loadOpenMergeRequestCount` через search `type:pr state:open`.
6. Манифест: `.mergeRequests` включён; новые горизонты `.mergeRequestWrite`
   (создание, merge/close, approve, комментарии, правка, реакции, resolve,
   панель review в diff) и `.homeMergeRequests` (Home «Assigned MRs», G5)
   у GitHub выключены. `HomeModule.assignedMergeRequests` теперь по
   `.homeMergeRequests`; MR-экраны получают `apiAccess` через
   `mergeRequestAPIAccess` (как `issueAPIAccess`) — readOnly для GitHub.
7. DEBUG-фикстура `g4_github_pulls_fixture` на реальных ответах `gh api`
   (cli/cli: PR с reviews/inline/outdated, draft, merged, dirty; github/docs:
   файл без patch).

**Критерии.** (а) список/деталь/файлы/reviews/комментарии/статус рендерятся
из фикстур в симуляторе; (б) ни один POST/PUT/PATCH/DELETE не уходит (тест на
записанные запросы); (в) все изменённые GitLab-экраны ведут себя как раньше
(полный сьют без нового негатива); (г) тесты: wire, маппинг состояний
(open/closed/merged/draft/mergeable_state, неизвестное значение), треды и
позиции, файлы без patch, пагинация, горизонты манифеста.

**Вынесено/ограничения (заранее).** Резолв тредов и ревью-решение
(`reviewDecision`) — GraphQL, не REST: не показываем. Список «Assigned/Created/
Review requested» MR по всем репо — G5. Ссылки `#N`/упоминания в markdown
по-прежнему GitLab-маршруты (известное ограничение, как в G3).

+++ ЗАПРЕЩЕНО трогать

- Поведение GitLab: тесты GitLab MR/diff/discussions остаются зелёными.
- Не читать токены из keychain/`gh auth token`, не вводить их в симулятор.
- Запись на GitHub (POST/PUT/PATCH/DELETE) не вызывать нигде.
- push на remote.

+++ ### Критерии приёмки

- Для GitHub-проекта: список PR (open/closed/merged), деталь, вкладка файлов с
  diff, reviews и комментарии; draft/merged/blocked читаемы.
- Фикстуры реальных ответов (`gh api`, только чтение, публичный репозиторий,
  например cli/cli: PR с reviews, inline-комментариями, draft, merged).
- Тесты клиента, маппинга состояний, адаптеров, diff-файлов без patch; сборка;
  один полный сьют перед вливанием.
- DEBUG-фикстура и скриншоты в симуляторе; живой аккаунт — на устройстве.

+++ ### Порядок / Связи

- После G3. Следом: G5 уведомления/Home/Search, G6 запись.
