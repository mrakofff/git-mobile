# План: нейтральный словарь провайдер-шва (provider-neutral vocabulary)

Дата: 2026-11-20 · ветка `github-spike-work` (worktree)
Связано: docs/PROVIDER_ABSTRACTION_PLAN.md (Phase B/C), spайк LSD-769, docs/BITBUCKET_PROVIDER_RESEARCH.md

## Цель

Дать шву (`GitProvider`/`SessionProviders`) провайдер-нейтральный словарь
имён — ошибки, пагинации, события ответа, поведение кэша — чтобы
(а) нейтральные протоколы вертикалей (Project/Commit/Repository) перестали
звучать как `GitLab*` в сигнатурах, (б) будущие провайдеры (GitHub выше
спайка, Bitbucket) ссылались на нейтральные имена, не на `GitLab*`.

## Подход: alias-first, без Big Bang

102 файла ссылаются на `GitLabSessionClientError`, 44 — на
`GitLabCacheRefreshBehavior`. Полная замена «настоящих» нейтральных типов —
Big Bang, который нельзя проверить по кускам. Вместо этого:

1. В Core вводится файл-словарь с `typealias`-ами над существующими
   типами (нулевое поведение).
2. Определения, которые уже нейтральны по содержанию (родовые
   page/event/metadata), переносятся в Core с нейтральными именами; в
   GitLab-слое остаются обратные `typealias`-ы — всё продолжает
   компилироваться.
3. Потребители (Core → GitHub-адаптеры → вертикали) мигрируют на
   нейтральные имена вертикаль за вертикалью.
4. Реальная нейтральная ошибка (enum с маппингом) и сессии/аккаунты —
   Phase C, отдельно; сейчас ошибка остаётся одним типом, на который
   мапят все провайдеры (паттерн спайка).

Каждый шаг — один коммит, компилируется и прогоняется точечными тестами.

## Шаги

| # | Что | Проверка |
|---|---|---|
| 1 | `Core/Providers/ProviderVocabulary.swift`: `ProviderError`, `ResourcePage`, `ResourcePageEvent`, `CacheRefreshBehavior`, `ResponseSource`, `ResponseMetadata`, `APIResponseEvent`; миграция упоминаний в `Core/Model` (Project/Commit/Repository) и `Core/DesignSystem` (RecoveryPresentation, RetryStateView, ResourceViews) | build + тесты Core |
| 2 | Перенос определений, уже нейтральных по содержанию, в Core: `ResourcePage`/`ResourcePageEvent` (из GitLabPaginatedResourceModel.swift, init-Overload над `GitLabAPIResponseEvent` остаётся в GitLab-слое как extension), `ResourceDetailModel`/`ResourceDetailState`, `PaginatedResourceModel`/`FirstPageRefreshMode`; `WebURL` (из GitLabWebURL) — туда же. Обратные alias-ы на старых местах | build + точечные тесты GitLab API/сессий |
| 3 | GitHub-адаптеры + провайдер + GitHub-тесты — на нейтральные имена (механически, sed по каталогу Providers/GitHub) | build + GitHub-тесты |
| 4 | Вертикали по одной: projects → commits → repository (Feature-файлы + их тесты) на нейтральные имена в сигнатурах | build + тесты вертикали; симулятор-смок для repository |
| 5 | Итог: полный тест-сьют один раз; self-review (AGENTS.md); LESSONS_LEARNED при находках | полный сьют |

## НЕ делаем (границы)

- Не переименовываем wire-DTO, сессии/аккаунты (`GitLabStoredSession`,
  `GitLabAccountID`), `GitLabAPIAccess`, Kайсманы кэша — это Phase C.
- Не трогаем прочие вертикали (Issues/MRs/Pipelines/Todos/Discussions…).
- Не вводим пока настоящий нейтральный error-enum — маппинг всех
  провайдеров в один тип остаётся (решение спайка), развилка — после
  шага 5 с реальным вторым провайдером.
- UI не меняется; симулятор-проверка только для шага 4 (repository).

## Открытые вопросы

- Имя `ProviderError` vs `SessionError`: берём `ProviderError` (короче,
  соответствует `GitProvider`); еслиuserinfo путается с `GitLabAPIError` —
  переоценим на шаге 3.
- `SwiftUI`-вnot-`nonisolated` typealias: подтверждается на шаге 1 сборкой.
