# Задача: иконка «в эфире» и подписка на pipelines из списка веток

**Статус:** done (2026-11-22)
**Создана:** 2026-11-22

+++ ### Цель

Заменить `pin` у отслеживания pipeline на `dot.radiowaves.left.and.right`
(единая константа `PipelineTrackingSymbol`) и дать подписку «все pipelines
ветки» из списка веток: swipe + contextMenu, индикатор на подписанной ветке.

+++ ### Скоуп

- Только GitLab (`providerManifest.id == GitLab` и `.pipelines`); Pro-гейт и
  paywall как на экране pipeline.
- DEBUG-фикстура: `repository_fixture branch_follow_fixture [branch_follow_preset]`.

+++ ### Проверка

- Сборка, 22 теста Live Activities/подписок, скриншоты симулятора (индикатор в
  строке, иконка в тулбаре pipeline). Swipe/contextMenu вручную на устройстве:
  в симуляторе без UI-автоматизации жест не нажать.
