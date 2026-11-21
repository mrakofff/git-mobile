# Задача: E1 — StoreKit 2: подписка Pro, paywall, entitlement

**Статус:** done (влито 2026-11-21, 8c4bd1f)
**GitHub:** [#16](https://github.com/mrakofff/git-mobile/issues/16)
**Создана:** 2026-11-20
**План:** .claude/plans/2026-11-20-extensions-and-pro.md

+++ ### Цель

Ввести подписку Pro: покупка, restore, управление, единый источник истины
«Pro активен» — читаемый и приложением, и (позже) extension-ами.

+++ ### Скоуп

- Новый `GitMobile/Core/Pro/`: `ProEntitlementStore` (StoreKit 2:
  `Product.products`, `Transaction.currentEntitlements`, `Transaction.updates`
  listener, `AppStore.sync()` для restore), модель `ProPlan` (month/year).
- Хранение флага для extension-ов: пока `UserDefaults` в App Group — **не
  создавать App Group здесь** (делает E2); store принимает абстракцию
  `ProEntitlementSink`, E2 подставляет реализацию.
- `GitMobile/Features/Pro/`: `ProPaywallView` (цена и период из
  `Product`, Terms/Privacy ссылки, Restore, «Управление подпиской»
  через `AppStore.showManageSubscriptions`), liquid glass, компактно.
- Точка входа: строка «Pro» в `Features/Account/AccountView.swift` (минимально).
- `Configuration/Pro.plist` — product IDs, лимит free-аккаунтов, `proOverrideForPersonalBuild` (DEBUG/личная сборка = Pro включён). Триал в коде не задаём: читаем `introductoryOffer` из `Product`, длительность — в `.storekit`.
- `Configuration/GitMobile.storekit` — локальный StoreKit config
  (month, year, группа подписок) для симулятора; подключить в scheme.
- Гейт аккаунтов: `ProAccountLimit` — free = 1 аккаунт на `providerID`, лимит из `Pro.plist`; при попытке добавить второй аккаунт того же провайдера — paywall. Если `providerID` в сессии ещё нет (GitHub-спайк, шаг 6) — считать все аккаунты GitLab; не добавлять поле самим.
- Хелпер гейта: `ProGate` / модификатор `.requiresPro(_:)`, который
  показывает paywall вместо фичи.

+++ ### ЗАПРЕЩЕНО трогать

- Реальные products в App Store Connect (создаёт пользователь).
- Гейтинг существующих бесплатных экранов (ядро остаётся free).
- Серверная валидация чеков (не нужна; StoreKit 2 JWS проверяется локально).

+++ ### Критерии приёмки

- В симуляторе со StoreKit config: покупка → Pro активен; отмена/истечение
  (Transaction Manager) → Pro снят; Restore работает; paywall показывает цену
  из `Product`, не хардкод.
- Entitlement обновляется при `Transaction.updates` без перезапуска.
- Тесты: логика статуса (active/expired/revoked/grace) на фикстурах —
  только это; UI без тестов.
- Скриншоты paywall (iPhone + iPad), light/dark.

+++ ### Порядок / Связи / Открытые вопросы

- Блокирует E3, E4, E5. Независима от E2.
- Триал — нужен (решено), параметры в `.storekit`/конфиге. Решено: лимит 1 аккаунт на провайдера, оверрайд Pro в личной сборке — да. Открыто: цены.
- Product IDs: `pro.monthly`, `pro.yearly` (согласовать перед созданием в ASC).
