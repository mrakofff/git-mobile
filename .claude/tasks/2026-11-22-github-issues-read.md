# Задача: GitHub Issues, чтение + комментарии (G3 из плана паритета)

**Статус:** done (2026-11-22, влито в main 5196148; ждёт проверки на устройстве)
**Создана:** 2026-11-22
**План:** .claude/plans/2026-11-21-github-parity.md

+++ ### Цель

Раздел Issues для GitHub-проектов: список, деталь с телом и комментариями,
аватары, картинки в markdown. Сейчас раздел скрыт (горизонт `.issues` выключен).

+++ ### Скоуп

- Источник истины: GitHub REST API (Issues, Issue comments). Эндпоинты:
  `GET /repos/{o}/{r}/issues` (state, labels, assignee, sort, пагинация `Link`),
  `/issues/{n}`, `/issues/{n}/comments`, при необходимости `/labels`.
- В выдаче `/issues` есть pull requests: фильтровать по наличию `pull_request`.
- Адаптеры на существующие issue-модели и `GitLabIssueLoading` /
  `GitLabDiscussionLoading` (как G1: адаптеры, без массового переименования
  GitLab-типов); решение зафиксировать в отчёте. Комментарии GitHub плоские
  (без threads): маппинг в «дискуссии» из одного заметки.
- Маппинг: state (open/closed) + `state_reason` (completed, not_planned,
  reopened), labels, assignees, milestone, reactions-счётчики (только показ),
  `author_association` — не выдумывать то, чего нет.
- Горизонт `.issues` в манифесте GitHub; список и деталь появляются у
  GitHub-проектов; пустое состояние, ошибки, пагинация, rate limit.
- Overview проекта: счётчик открытых issues считать без PR (поле
  `open_issues_count` включает PR; использовать search `type:issue state:open`
  либо первую страницу списка — выбрать и обосновать).
- Аватары (публичные) и markdown-картинки: для приватных репо картинки
  требуют авторизации; посмотреть, что уже делает `GitLabMarkdownImageLoading`,
  реализовать GitHub-вариант там, где можно без токен-утечек на сторонние хосты.
- Скрыть то, чего в G3 нет: создание issue, смена статуса, ответы/новые
  комментарии, реакции-запись, редактирование — это G6. Home «My issues» и
  Search — G5 (не трогать).

+++ ### План (2026-11-22, до реализации)

Решения:

1. **Адаптеры на GitLab-модели, без переименований.** `GitHubIssueLoaderAdapter`
   (`GitLabIssueLoading`) мапит `GitHubIssue` в `GitLabIssue` (`iid` = `number`,
   `projectID` = id репозитория из маршрута, `state` = `opened`/`closed`,
   `references` = `#n` / `owner/repo#n`); `GitHubDiscussionLoaderAdapter`
   (`GitLabDiscussionLoading`) мапит каждый комментарий в «дискуссию» из одной
   заметки. Мутаторы остаются заглушкой (G6).
2. **state_reason.** `completed` / `not_planned` / `reopened` не помещаются в
   `GitLabIssue.state`; добавляется необязательное поле `stateReason`
   (GitLab его не декодирует, остаётся `nil`) и подпись «Closed as not planned».
3. **PR в `/issues`.** Отбрасываются по наличию `pull_request`; если страница
   целиком из PR, а `next` есть, адаптер дочитывает следующие страницы
   (потолок 5), чтобы UI не получил пустой список с «ещё».
4. **Счётчик открытых issues.** `open_issues_count` включает PR, поэтому в
   `GitLabProjectOverviewLoading` добавляется `loadOpenIssueCount` (по умолчанию
   `nil`, GitLab продолжает брать `project.openIssuesCount`), у GitHub это
   `GET /search/issues?q=repo:o/r type:issue state:open&per_page=1` -> `total_count`.
   Выбран search, а не первая страница списка: первая страница даёт только
   «30+», а search точен одним лёгким запросом (лимит 30/мин не мешает: один
   запрос на заход в проект). При ошибке плитка остаётся «–».
5. **Запись скрыта новым горизонтом `.issueWrite`** (создание, правка, статус,
   комментарии, реакции). GitLab-манифест по умолчанию содержит все горизонты;
   у GitHub его нет; UI получает `apiAccess = .readOnly` через
   `AppSession.issueAPIAccess(for:)`, а меню Edit / «Add comment» и кнопка
   нового issue скрыты. G6 включит горизонт.
6. **Реакции только показ.** Загрузчик реакций отдаёт счётчики из поля
   `reactions` самого issue/комментария (общий in-memory стор, без запроса на
   каждый комментарий).
7. **Аватары и картинки.** `GitLabMarkdownImageRequestPolicy` получает
   неавторизованный вариант: токен GitHub не отправляется никуда (картинки
   живут на сторонних хостах githubusercontent/S3; `github.com/user-attachments`
   редиректит на подписанный URL). Картинки приватных репозиториев в G3 не
   загружаются (нужен `body_html`, вынесено).
8. Горизонт `.issues` включается в манифесте; `has_issues == false` у репозитория
   даёт плитку «Off».

Критерии: список/деталь/комментарии для GitHub-проекта, PR не в списке,
счётчик без PR, записи нет в UI, GitLab-тесты зелёные, фикстуры реальных
ответов `gh api`, DEBUG-фикстура со скриншотами.

+++ ЗАПРЕЩЕНО трогать

- Поведение GitLab: тесты GitLab Issues/Discussions остаются зелёными.
- Не читать токены из keychain/`gh auth token`, не вводить их в симулятор.
- Запись на GitHub (POST/PATCH) — только юнит-тесты не нужны, самих вызовов нет.
- push на remote.

+++ ### Критерии приёмки

- Для GitHub-проекта: список issues (open/closed), деталь с комментариями,
  аватары, markdown рендерится; PR не попадают в список.
- Фикстуры реальных ответов (`gh api`, только чтение, публичный репозиторий с
  issues, labels, assignees, комментариями, state_reason).
- Тесты клиента, маппинга состояний, фильтра PR, адаптеров; сборка; один полный
  сьют перед вливанием.
- DEBUG-фикстура и скриншоты в симуляторе; живой аккаунт — на устройстве у
  пользователя (сказать явно).

+++ ### Порядок / Связи

- Следом: G4 PR чтение, G5 уведомления/Home/Search, G6 запись.

+++ ### Итог (2026-11-22)

Сделано по плану. Дополнительно: `.homeIssues` отделён от `.issues`, чтобы
Home «My issues» (G5) не включился; `<img>` в телах переписываются в
Markdown-картинки; починен `avatar_url` у `GitHubUserSummary`.

Вынесено: картинки приватных репозиториев (нужен `body_html`), timeline
событий (закрыт/метка), переходы по `#N`/`@user` в markdown и тап по
пользователю (ведут на GitLab-маршруты), cross-repo ленты (G5), запись (G6).
Проверка на живом аккаунте и приватном репо — на устройстве.

