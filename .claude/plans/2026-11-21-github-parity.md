# План: паритет GitHub с GitLab

**Создан:** 2026-11-21. **Статус:** порядок и модель Actions подтверждены пользователем 2026-11-21; G1 в работе.

## Инвентаризация (по коду на 2026-11-21)

GitHub-провайдер (`Providers/GitHub/GitHubProvider.swift`, горизонт
`[.repository, .commits]`) реализует 3 адаптера из ~28 возможностей
`SessionProviders`: `projectLoader`, `commitLoader`, `repositoryLoader`.
Остальное `GitHubUnavailable*` (бросают `.notFound`), поэтому UI этих
разделов для GitHub скрыт через `providerManifest.supports(...)`.

| Вертикаль | GitLab | GitHub сейчас | Точка входа GitHub API |
|---|---|---|---|
| Repository: файлы, ветки, теги | да | да | blame в REST нет (GraphQL) |
| Commits | да | да | diff: `files[].patch` |
| Projects: список, деталь | да | да | |
| Projects: star, счётчики overview | да | нет | `PUT /user/starred/{o}/{r}`, `open_issues_count` |
| Issues: список, деталь, создание, статус | да | нет | `/repos/{o}/{r}/issues` (в выдаче есть PR: фильтр по `pull_request`) |
| Merge requests (PR): список, деталь, diff, approvals, merge, создание | да | нет | `/pulls`, `/pulls/{n}/files`, `/reviews`, `/pulls/{n}/merge` |
| **Pipelines (Actions)**: runs, jobs, логи, retry/cancel | да | нет | `/actions/runs`, `/runs/{id}/jobs`, `/jobs/{id}/logs`, `/runs/{id}/rerun`, `/rerun-failed-jobs`, `/cancel` |
| Discussions, diff-комментарии, реакции | да | нет | `/issues/{n}/comments`, `/pulls/{n}/comments`, reactions API |
| Search | да | нет | `/search/issues`, `/search/repositories`, `/search/code` |
| Inbox / Todos | да | нет | `/notifications` (+ mark read) |
| Home dashboard | да | нет | search `involves:`/`review-requested:` |
| Users, mentions, профиль | да | нет | `/users/{u}`, `/search/users` |
| Редактирование (описания, чекбоксы) | да | нет | `PATCH` issues/pulls |
| Markdown: картинки, медиа, аватары | да | заглушки (рендерер общий) | аватары публичные; картинки приватных репо требуют авторизации |
| Pro: виджеты, Live Activities, подписки | да | нет | виджеты нужен Home-снимок; Live Activities нужны Pipelines |

## Порядок (рекомендация)

1. **Pipelines = GitHub Actions, чтение.** Нейтральная модель pipeline в
   Core (сейчас GitLab-типы со стадиями), загрузчик runs/jobs/логов,
   горизонт `.pipelines`, overview «последний run». Приоритет пользователя.
2. **Actions: rerun/cancel**, затем Live Activities, подписки и виджет
   Pipelines для GitHub.
3. **Issues, чтение + комментарии**, аватары, markdown-картинки.
4. **Pull requests, чтение** (список, деталь, файлы/diff, reviews).
5. **Notifications → Inbox/Todos, Home dashboard, Search.**
6. **Запись:** комментарии, создание issue, правки, реакции, merge PR.

Каждый шаг = отдельная задача в трекере и отдельный worktree-агент; влитие
по готовности (сборка, точечные тесты, один полный сьют, без нового
негатива к базе).

## Открытые решения

- GitHub Actions не имеет стадий. Предложение для шага 1: один run = один
  pipeline, jobs в одной синтетической стадии (порядок по `started_at`);
  граф `needs` REST не отдаёт. UI стадий и ссылки стадий из Live Activities
  для GitHub сворачиваются в одну.
- Логи Actions отдаются редиректом на архив/текст; нужен отдельный
  поток загрузки и ограничение размера.
- Один run на коммит может порождать несколько workflows: показывать как
  отдельные pipelines (по умолчанию) или группировать по commit SHA.
