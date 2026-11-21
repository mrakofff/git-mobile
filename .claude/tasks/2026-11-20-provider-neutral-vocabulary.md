# Задача: Нейтральный словарь провайдер-шва

**Статус:** done
**Создана:** 2026-11-20
**План-док:** .claude/plans/2026-11-20-provider-neutral-vocabulary.md
**Связано:** docs/PROVIDER_ABSTRACTION_PLAN.md (Phase B), docs/GITHUB_PROVIDER_SPIKE_PLAN.md, docs/BITBUCKET_PROVIDER_RESEARCH.md

+++ ### Цель

Ввести в Core провайдер-нейтральные имена для общего словаря шва
(ошибка, страница, событие ответа, поведение кэша), чтобы нейтральные
протоколы вертикалей и будущие провайдеры не упоминали `GitLab*`-типы.

+++ ### Скоуп

- `GitMobile/Core/Providers/ProviderVocabulary.swift` (новый).
- Перенос в Core определений, нейтральных по содержанию:
  ResourcePage/ResourcePageEvent, ResourceDetailModel,
  PaginatedResourceModel, WebURL, RecoveryPresentation-словарь.
- Миграция упоминаний: Core → Providers/GitHub → вертикали
  projects/commits/repository (файлы Features + их тесты).
- Обратные `typealias`-ы: `GitLabResourcePage = ResourcePage` и пр.

+++ ### ЗАПРЕЩЕНО

- Сессии/аккаунты (`GitLabStoredSession`, `GitLabAccountID`,
  `GitLabAPIAccess`) — Phase C, не трогать.
- Остальные вертикали (Issues/MRs/Pipelines/Todos/Discussions/Editing…)
  — не мигрировать.
- Wire-DTO GitLab-слоя — не переименовывать.
- Новый нейтральный error-enum — не вводить (маппинг в один тип —
  решение спайка; развилка после Bitbucket).

+++ ### Порядок

1. Vocabulary-файл + миграция Core (Model, DesignSystem) → verify:
   build + тесты Core. ✅ 2026-11-20 (1061fdf); LESSON: nonisolated
   typealias не компилируется — модификатор неприменим.
2. Перенос определений из Providers/GitLab/API в Core с alias-ами
   → verify: build + точечные тесты GitLab API.
   ✅ 2026-11-20 (c57dd80): response-словарь (Freshness, Source,
   APIResponseEvent, Metadata, RefreshBehavior) + ResourcePage/Event +
   WebURL в Core; FirstPageRefreshMode — в файл модели. Родовые модели
   (PaginatedResourceModel, ResourceDetailModel) НЕ перенесены —
   отдельный шаг 2b (крупные, 734+191 строк, свои тесты 1050).
   ✅ 2026-11-20 2b (1c3ba62): обе модели в Core с нейтральными
   сигнатурами; в GitLab-слое остались обратные alias-ы.
3. Providers/GitHub на нейтральные имена → verify: build + GitHub-тесты.
   ✅ 2026-11-20 (b72b97a).
4. Вертикали по одной: projects → commits → repository → verify: build +
   тесты вертикали; симулятор-смок repository.
   ✅ 2026-11-21 4a/Projects (c44b10c): 8 файлов Features + 5 тестовых,
   11 имён; единственный падёж buildsAvatarMark не воспроизвёлся
   (flake). Обратный алиас `typealias ProviderError =
   GitLabSessionClientError` в Core — отмечено пользователем как
   инверсия зависимости: Core не должен смотреть на слой провайдера;
   исправление направления — вариант A (перенос определений ошибки и
   payload-типов в Core, `.refresh` → `.sessionRenewal`), поручен
   суб-агенту в отдельном воркспейсе.
   ✅ 2026-11-21 4b/Commits (9e74b42): 2 файла Features (тесты вертикали
   старых имён не упоминают), build + 8/8 точечных тестов.
   ✅ 2026-11-21 4c/Repository (77f81bf): 7 файлов Features + 1 тестовый,
   build + 11/11 тестов, симулятор-смок `-repository_fixture` — экран
   Code (дерево, коммит-строка, search) отрисовывается корректно.
   ✅ 2026-11-21 Вариант A (суб-агент, 9e04a4e; мерж 303226c):
   ProviderError/APIError/SessionRenewalError + payload-типы определены
   в Core/Providers, GitLab-слой алиасит вниз (9 имён), `.refresh` →
   `.sessionRenewal`. Инверсия зависимости Core→GitLab устранена;
   точечные тесты 58/58. НЕ перенесено (осознанно, суб-агентом):
   GitLabOAuthCallbackError (вне графа ошибки), Phase-C сессии/аккаунты,
   GitLab-флаворные тексты ошибок (полный текстовый нейтралитет — после
   Bitbucket). Также 84ffdd8: GitLabAppBranding → AppBranding (37 файлов;
   в зданиях суб-агентские Core-файлы поправлены при мерже).
5. Self-review + полный тест-сьют один раз → verify: зелёный.
   ✅ 2026-11-21 (ebc5e55 после сьюта): 1837 passed / упали 11,
   разобрано по трём группам:
   - Исправлено (регрессии/наследие): describesInsufficientAccess
     (copy ыходила нейтральной из варианта A — тест поправлен),
     GitLabDiffModelTests.failure (нейтральная malformed-hunk copy,
     параллельно с main d3a8e10), buildsAvatarMark("demo-ios")
     (ожидание "GI" осталось от glab-ios с 8e588de — фактически
     сломан 4 дня, вскрылся первым полным сютом).
   - Flake (зелёные при точечном перезапуске): ResponseCache.touches,
     IssueCreation.debouncesProjectSearch.
   - Дрейф окружения (падают и на main в тот же день): все
     PerformanceTests-бюджеты (Markdown/JobTrace/UnifiedDiff/
     Discussion) — бюджеты от 2026-07-28, машина под нагрузкой
     (load 22+, uptime 8 дней); отдельная задача по переразметке
     бюджетов, в скоуп словаря не входит.

Коммит — по явному слову пользователя; каждый шаг = один коммит.

+++ ### Критерии приёмки

- `Core/Model` и `Core/Providers/GitProvider.swift` не упоминают
  GitLab-типы словаря (проверка grep).
- GitHub-спайк работает как раньше: тесты зелёные, в симуляторе
  вертикаль repository на месте.
- Полный тест-сьют — один раз в конце, без нового негатива.

+++ ### Открытые вопросы

- Имя обобщённой ошибки: `ProviderError` — подтверждено; направление
  зависимости выправлено (вариант A): определение в Core, алиасы вниз.
