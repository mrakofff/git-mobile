# Задача: E3 — виджеты и Control Center controls

**Статус:** done (влито 2026-11-21, 6ed331b; на устройстве не проверено)
**GitHub:** [#17](https://github.com/mrakofff/git-mobile/issues/17)
**Создана:** 2026-11-20
**План:** .claude/plans/2026-11-20-extensions-and-pro.md

+++ ### Цель

Виджеты на home / lock screen / StandBy (iPhone + iPad) и контролы в Control
Center, читающие снимок из App Group. Доступны только Pro.

+++ ### Скоуп

- Новый таргет `GitMobileWidgets` (WidgetKit extension), bundle id
  `…git-mobile.widgets`, App Group из E2.
- Виджеты:
  1. «Needs attention» — плитки-счётчики MR/Review/Todos (small/medium).
  2. «Review queue» — список MR на ревью (medium/large, iPad extra large).
  3. «Pipelines» — статусы последних pipelines (medium).
  4. Lock screen accessory: счётчик Inbox (circular), строка MR (rectangular).
- Control Center control (iOS 18+): открыть Inbox / Review queue (deep link).
- Тап по строке/плитке → `GitLabDeepLink` (URL из снимка).
- Конфигурация (AppIntentConfiguration): выбор аккаунта, если их > 1.
- Гейт: нет Pro → виджет показывает компактный «Pro» плейсхолдер с deep link
  на paywall (E1). Состояние «нет снимка» — отдельный placeholder.
- Стиль: liquid glass/системный виджет-фон, компактно, дизайн-токены `GlabTheme`
  там, где можно шарить без `Core/` целиком.

+++ ### ЗАПРЕЩЕНО трогать

- Сетевые запросы из виджета (только снимок).
- Изменение схемы снимка без апа `schemaVersion` (если нужно — сначала E2).
- Другие extension-таргеты (E4/E5) — pbxproj мерджить последовательно.

+++ ### Критерии приёмки

- Виджеты добавляются на home/lock screen в симуляторе (iPhone и iPad),
  показывают реальные данные из снимка, тап открывает нужный экран.
- Без Pro — плейсхолдер; после покупки — данные (timeline перезагружается).
- Dark/light, Dynamic Type, тест-снимок «пусто» и «ошибка».
- Скриншоты каждого семейства; память виджета в норме (Instruments не
  обязателен, но не декодить больше снимка).

+++ ### Порядок / Связи / Открытые вопросы

- Зависит от E1, E2. Мерджить до E4/E5 (pbxproj).
- Открыто: нужны ли виджеты на free в урезанном виде (1 small) как приманка.
