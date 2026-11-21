# План: App Extensions + подписка Pro

## Context

«Плагинов» в смысле подгружаемого кода на iOS нет (App Store Guideline 2.5.2: нельзя скачивать/исполнять код, меняющий функциональность). Поэтому «плагин» = **App Extension в бандле** (iPhone + iPad, один `.ipa`) или фича внутри приложения, включаемая подпиской (StoreKit 2). Новые модули — только релизом.

Состояние кода (проверено 2026-11-20):
- Deployment target 26.0 → доступны WidgetKit controls, Live Activities, интерактивные App Intents без availability-проверок.
- Только один таргет-приложение + unit-тесты. Нет App Group, нет keychain access group, нет entitlements-файла, нет StoreKit.
- Keychain: `KeychainGitLabCredentialStore` (service-based, без access group).
- Уже есть: локальные todo-уведомления через `UIBackgroundModes=fetch` (`Features/Todos/Notifications/`), `GitLabDeepLinkParser` (цель для тапов из виджетов/intents), нейтральные `Project`/`Commit`/`Repository`, провайдер-шов (`GitProvider`), GitHub-спайк.
- `Core/` и `Providers/` не изолированы в package; тащить весь `AppSession` в extension нельзя (лимиты памяти/времени extension-процесса).

## Ключевое архитектурное решение: snapshot, а не «клиент в extension»

Виджеты/Live Activities/Spotlight **не ходят в API**. Основное приложение (и его background fetch) пишет компактные JSON-снимки в App Group-контейнер; extension только читает снимок и рисует. Плюсы: нет дубля сессии/кэшей/токенов в extension, нет лимитов памяти на сетевой стек, per-account кэш-правило code-style не нарушается.

Исключение — Share extension (создать issue): ему нужен токен и один POST → keychain access group + минимальный клиент (отдельная задача, отдельный риск).

## Разделение Free / Pro (предложение, подтвердить)

| Free | Pro (auto-renewable, 1 группа подписок) |
|---|---|
| Ядро: MR/issues/inbox/репо/pipelines, 1 аккаунт, локальные todo-уведомления | Виджеты и Control Center controls |
| | Shortcuts / App Intents / Spotlight |
| | Share extension «создать issue» |
| | Live Activities pipeline + настоящий push (нужен бэкенд) |
| | Больше 1 аккаунта на провайдера (1 GitLab + 1 GitHub — free) |

Гейтинг — **и в приложении, и в самом extension** (extension читает entitlement-флаг из App Group; иначе виджет работает без подписки).

## Фазы (одна фаза = один сеанс, один worktree)

| # | Задача | Зависит | Проверка |
|---|---|---|---|
| E1 | StoreKit 2: подписка Pro, paywall, entitlement | — | StoreKit config в симуляторе: покупка, restore, отмена |
| E2 | Фундамент: App Group + snapshot store + entitlements | — | тест round-trip снимка; приложение пишет снимок |
| E3 | Виджеты + Control Center | E1, E2 | виджеты в симуляторе (iPhone + iPad), гейт без подписки |
| E4 | App Intents + Shortcuts + Spotlight | E1, E2 | Shortcuts/Spotlight в симуляторе |
| E5 | Share extension «создать issue» | E1, E2 | шеринг из Safari, issue создан (dry-run на тестовом проекте) |
| E6 | Spike: бэкенд push (решение + стоимость) | — | документ-решение, без кода приложения |
| E7 | Live Activities + push | E3, E6 | активность на lock screen, обновление |
| E8 | Релиз: privacy, paywall-требования, ревью-нотсы | всё | полный тест-сьют один раз |

E1 и E2 независимы. E6 — исследование, можно параллельно с E3–E5.

## Риски

1. **Keychain access group (E5).** Добавление `keychain-access-groups` меняет группу по умолчанию. Существующие токены должны остаться читаемыми — миграция/чтение из обеих групп, тест на старой сессии (по аналогии с tolerant decode в GitHub-спайке).
2. **Бэкенд push (E6/E7).** У GitLab нет APNs: нужен ваш сервер (webhook → APNs) и хранение токенов/секретов → обновить `PRIVACY.md`, privacy manifest. Это же оправдание цены подписки. До решения E6 E7 не стартует.
3. **Подписка и review (E1/E8).** Paywall обязан показывать цену, период, Terms/Privacy, кнопку Restore; гейт фичи без «ломающих» заглушек. Guideline 3.1.2 — подписка даёт постоянную ценность.
4. **Лимиты extension.** Виджет — только чтение снимка; снимок компактный (десятки строк, не страницы API).
5. **Личное пользование.** Ранее решено «не публикуем» (память, GLab clone). Подписка и App Store-релиз меняют рамку → подтвердить, что цель теперь публикация. Без публикации E1/E8 теряют смысл (но E2–E5 остаются полезны локально).

## Решения пользователя (2026-11-20)

1. **Остаёмся в личном использовании**: платный Apple-аккаунт создать пока нельзя (ошибка на сайте). Реальной продажи подписки нет → ставим на устройство через Xcode; подписка проверяется на локальном `.storekit`-конфиге. E8 (релиз) **заморожена**.
2. **Триал нужен**, параметры выносим в конфиг. Реальная длительность триала задаётся не кодом, а introductory offer в `.storekit` (локально) / App Store Connect (позже); приложение читает её из `Product.subscription.introductoryOffer`. Наш конфиг (`Configuration/Pro.plist`): product IDs, лимит free-аккаунтов, флаг `proOverrideForPersonalBuild`.
3. **Свой бэкенд не делаем.** Push-уведомления отложены (возможно Firebase/FCM — вернёмся позже; учесть, что APNs-ключ для FCM тоже требует платного Apple-аккаунта). E6 заморожена, E7 — только локальные Live Activities.

## Открытые вопросы

4. **App Group** `group.com.low-skilled-developers.git-mobile`, bundle ID extension-ов `com.low-skilled-developers.git-mobile.<ext>` — подтверждено.
5. **Лимит free: 1 аккаунт на каждый вид провайдера** (1 GitLab + 1 GitHub). Ключ лимита — `providerID` сессии; несколько GitLab-инстансов (gitlab.com + self-hosted) — один вид, т.е. второй уже Pro. Поле `providerID` появится в шаге 6 GitHub-спайка (LSD-769); до него все аккаунты GitLab → фактически 1 free. Лимит читается из `Pro.plist`.
6. **Оверрайд Pro в личной сборке — да** (`proOverrideForPersonalBuild`); paywall проверяем на локальном `.storekit`.

## Ограничение бесплатного Apple-аккаунта (проверить при E2)

Без платной Developer Program ставится через Personal Team: профиль живёт 7 дней (переподпись), ограничено число App ID в неделю (каждый extension — отдельный App ID), недоступны Push Notifications и реальные покупки. App Group и keychain sharing в Personal Team, насколько мне известно, работают — **проверить на старте E2**, до того как строить на них всё остальное.

## Исполнение

- Каждая фаза — отдельным агентом в worktree; main чистый до ревью (память: worktree-isolation). Сейчас в main есть чужие незакоммиченные правки (`project.pbxproj`, `tasks/README.md`) — не трогать, при старте фазы стартовать с чистой базы.
- `project.pbxproj` правится при добавлении таргетов → конфликтоопасно; фазы E3/E4/E5 мерджить строго последовательно.
- Проверки по ярусам из `.claude/docs/process.md`; полный сьют — один раз в E8.
- Коммиты — только по явному слову пользователя.
