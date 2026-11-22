# Задачи — индекс

Локальный трекер (Linear пока нет): одна задача = один файл в этом каталоге.
Статусы: `open` → `in-progress` → `in-review` → `done` (пишутся в шапку файла).
Шаблон секций — как в platform (.claude/templates/ticket.md): Цель → Скоуп →
ЗАПРЕЩЕНО → Критерии приёмки → Порядок/Связи/Открытые вопросы. Новая задача —
новый файл `YYYY-MM-DD-<slug>.md`, не дописывание в чужой.

## Активные

| Задача | Статус | Блокирует |
|---|---|---|
| [Breadcrumbs проекта + экран группы](2026-11-22-project-breadcrumbs-groups.md) | done (7559718) | — |
| [GitHub provider: research/spike](2026-11-16-github-provider-spike.md) | **in-progress** | — |
| [appearance: System / Light / Dark](2026-11-15-appearance-setting.md) | done | — |
| [E1 Pro: StoreKit 2 подписка + paywall](2026-11-20-pro-e1-storekit-subscription.md) (#16) | done (8c4bd1f) | E4, E5 |
| [E3 Виджеты + Control Center](2026-11-20-pro-e3-widgets.md) (#17) | done | E7 |
| [E4 App Intents + Shortcuts + Spotlight](2026-11-20-pro-e4-app-intents.md) (#18) | open | — |
| [E5 Share extension «создать issue»](2026-11-20-pro-e5-share-extension.md) (#19) | open | — |
| [E6 Spike: бэкенд push](2026-11-20-pro-e6-push-backend-spike.md) | frozen | — |
| [E7 Live Activities pipelines (local)](2026-11-20-pro-e7-live-activities.md) (#20) | done | — |
| [Retry джобы: устаревшая строка и ошибка «нет прав»](2026-11-21-pipeline-job-retry-stale.md) | done | — |
| [GitHub Actions, чтение (G1 паритета)](2026-11-21-github-actions-read.md) | done (3b0b823) | — |
| [GitHub Actions: rerun/cancel + отслеживание (G2)](2026-11-22-github-actions-rerun-tracking.md) | done (be8c02b) | — |
| [GitHub Issues, чтение + комментарии (G3)](2026-11-22-github-issues-read.md) | done (merge) | G6 |
| [GitHub Pull requests, чтение (G4)](2026-11-22-github-pulls-read.md) | done (54dc1d0) | G6 |
| [GitHub уведомления, Home, Search (G5)](2026-11-22-github-notifications-home-search.md) | **in-progress** | G6 |
| [GitHub Actions: стадии по `needs` (G1.5)](2026-11-22-github-actions-stages-needs.md) | deferred | — |
| [E8 Релизная подготовка Pro](2026-11-20-pro-e8-release-hardening.md) | frozen | — |
| [phase-1 Shell + Home dashboard v2](2026-11-07-glab-clone-phase-1.md) | done | phase-2, phase-3 |
| [phase-2 Project overview + проектные пайплайны](2026-11-07-glab-clone-phase-2.md) | done (8770c5c, 2785975) | — |
| [phase-3 Inbox с фильтр-чипами](2026-11-07-glab-clone-phase-3.md) | done (96fc84f) | — |
| [phase-4 Деталь пайплайна + tests](2026-11-07-glab-clone-phase-4.md) | done (6384920) | phase-5 |
| [phase-5 Diff review](2026-11-07-glab-clone-phase-5.md) | done (d9828aa) | — |
| [phase-6 Брендинг](2026-11-07-glab-clone-phase-6.md) | open | — |
| [phase-8 Repository browsing (blame/история/теги)](2026-11-14-glab-clone-phase-8-repository-browsing.md) | done (991ea0a, 45aa372) | phase-9 |
| [phase-9 MR-флоу (Closed + New MR)](2026-11-14-glab-clone-phase-9-mr-flow.md) | done (f3902cb) | phase-10 |
| [phase-10 Shell Home/Inbox/Search + поиск users](2026-11-14-glab-clone-phase-10-shell-search.md) | done (4e26078) | phase-4 |

Порядок исполнения (решено 2026-11-14 по референсу r01–r20):
phase-8, phase-9, phase-10, phase-4, phase-3, phase-5 (done) → **phase-6**;
phase-3/4/5/6 — из основного плана, вставляются по готовности
(обоснование — в плане ~/.claude/plans/composed-forging-volcano.md, раздел
«Дополнение (2026-11-14)»).

## Готовые

| Задача | Дата | Коммиты |
|---|---|---|
| [Переразметка performance-бюджетов](2026-11-21-perf-budget-rebaseline.md) | 2026-11-21 | 87bb6a6 |
| [Нейтральный словарь провайдер-шва](2026-11-20-provider-neutral-vocabulary.md) | 2026-11-21 | b2b7e36 |
| [E2 Фундамент: App Group + snapshot store](2026-11-20-pro-e2-shared-foundation.md) (#15) | 2026-11-20 | 55ed718 (ветка worktree-agent-a26e61c61ce87e698) |
| [phase-1 Shell + Home dashboard v2](2026-11-07-glab-clone-phase-1.md) | 2026-11-07 | e15069e |
| [phase-2 Project overview + проектные пайплайны](2026-11-07-glab-clone-phase-2.md) | 2026-11-14 | 8770c5c, 2785975 |
| [phase-2b Project detail до референса](2026-11-14-glab-clone-phase-2b-project-detail.md) | 2026-11-14 | e4e6dd1, 90c473f |
| [phase-7 Настраиваемый Home + CI](2026-11-07-glab-clone-phase-7-home-modules.md) | 2026-11-14 | 62ff3b9 |
| [phase-8 Repository browsing](2026-11-14-glab-clone-phase-8-repository-browsing.md) | 2026-11-15 | e021e73, 991ea0a, 45aa372 |
| [phase-9 MR-флоу (Closed + New MR)](2026-11-14-glab-clone-phase-9-mr-flow.md) | 2026-11-15 | f3902cb |
| [phase-10 Shell Home/Inbox/Search + поиск users](2026-11-14-glab-clone-phase-10-shell-search.md) | 2026-11-15 | 4e26078 |
| [phase-4 Деталь пайплайна + tests](2026-11-07-glab-clone-phase-4.md) | 2026-11-15 | 6384920 |
| [phase-3 Inbox с фильтр-чипами](2026-11-07-glab-clone-phase-3.md) | 2026-11-15 | 96fc84f |
| [phase-5 Diff review](2026-11-07-glab-clone-phase-5.md) | 2026-11-15 | d9828aa |
