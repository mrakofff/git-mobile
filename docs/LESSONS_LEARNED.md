# Lessons Learned

- SwiftUI `.searchable` can mount its glass late and replace the navigation layout while focused. Use the shared `GitLabSearchField` in a stable `safeAreaInset`.
- Keyboard dismissal can briefly leave stale safe-area space. Ignore the bottom keyboard safe area and dismiss interactively from scrolling.
- GitLab API ordering is not guaranteed. Sort branches locally and pin the default branch first.
- Paginated lists cannot pin an item that has not loaded. Fetch the default branch separately and merge it into page one.
- Source width calculations must expand tabs to the same tab stops used for display or long lines will clip.
- Project README names and formats vary. Use GitLab's `readme_url` instead of guessing `README.md`.
- Repository Markdown links resolve from the file directory. Load relative images through the raw-file API, not blob pages.
- Markdown parsers may leave README HTML visible. Test HTML-heavy files and keep a raw fallback.
- HTML attributed strings often hard-code black text. Apply dynamic label colors in the view and verify dark mode.
- Keep Markdown images in the authenticated app pipeline. Decode SVGs before passing them to SwiftUI.
- Modern SVG badges can embed SVG logos with `href`. Normalize them before SwiftDraw decoding.
- Observe incoming navigation on the stack, not an off-screen root destination.
- Route same-instance GitLab blob links to the native file viewer.
- Avoid wrapping one tall Markdown document in a `LazyVStack`; estimated heights make the scroll indicator jump.
- Highlight a complete source document before splitting it into display lines so multiline strings and comments keep their context.
- Skip whole-document highlighting when displayed lines are truncated because removed delimiters can corrupt later token state.
- Diff highlighting should retain shared attributed hunk text plus line ranges instead of copying one attributed string per row.
- Snapshot every Todo page before completing items; mutating an offset-paginated queue mid-load can skip entries.
- Never present a loaded page size as a total when pagination metadata says the count is unknown.
- Unavailable swipe actions must restore visual state and be omitted from accessibility actions.
- Treat Markdown as source data: trim only for validation, then render the original string.
- GitLab `/uploads/...` links are project-scoped. Load them through the authenticated uploads API and keep web routes for browser presentation.
- GitLab upload APIs can return `application/octet-stream`. Enforce limits, then validate image bytes by decoding.
- Preserve original media extensions when playback URLs are extensionless API routes.
- Fullscreen image viewers should reload at viewer resolution instead of scaling inline thumbnails.
- Dashboard counters should use `reliableItemCount` and show `N+` when only a first page is known; never present a loaded page size as a total.
- `GET /projects/:id/languages` returns a name→percent object, not an array: decode with dynamic keys, sort by share locally, and hide entries that round to 0.0%.
- Adding optional fields to `GitLabProject` must use `var` (not `let`) so the memberwise init used by tests and fixtures keeps defaults.
- GitHub `/search/issues` and `/notifications` report no total count in metadata; the Inbox hides `totalCount` when nil and relies on `nextPageURL` for paging instead.
- When scripting string replacements with interpolation placeholders, check quotes: a placeholder inside a literal must expand to `\(...)` not the identifier, or users see raw symbol names at runtime.
- Bundle display names live in both Info.plist and pbxproj INFOPLIST_KEY; Info.plist wins, keep both in sync during rebranding.
- Xcode projects with fileSystemSynchronizedGroups pick up new files automatically — no pbxproj edits needed for new sources or bundled resources.
- When replacing stored properties with computed wrappers via one big Edit, check for leftover duplicates below the replaced block — redeclaration errors surface only at build.

## GitLab copy в нейтральных местах

- User-visible строки («GitLab could not find…», «Open in GitLab», «Your GitLab session…») часто попадают в файлы с `GitLab`-именованием, но принимают и сессии других провайдеров (github). Правило: строка НЕ упомянает «GitLab», если она показывается через общий error-pipe (GitLabAPIError/AppSession/GeneralAlerts). Провайдер-специфичные строки — только рядом с GitLab-only фичами (MR approval rules, pipelines).
- Тесты матчатся на точные user-visible строки (GitLabMergeRequestApprovalManagementModelTests:545) — при смене copy сначала `grep -rn "<old copy>" GitMobileTests`.

## Fastlane против $(...)-плейсхолдеров
- Info.plist с `$(MARKETING_VERSION)`-плейсхолдером: `increment_version_number` требует абсолютный `xcodeproj:`-путь (относительный от `fastlane/` падает в agvtool-фолбэк и молча не бампает при success), а agvtool-действия перезаписывают плейсхолдеры литералами — после каждого bump восстанавливать.
- Все пути в Fastfile резолвятся от `fastlane/`, не от корня репо — якорить через `File.expand_path("..", __dir__)`; `git add` с относительными путями молча ничего не добавляет из-под `fastlane/`.
- Fastlane по умолчанию пишет вне репо: аналитика → `~/.fastlane/.did_show_opt_info` (`opt_out_usage` в шапке Fastfile), spaceship-куки ASC → `~/.fastlane/spaceship` (`SPACESHIP_COOKIE_PATH` на репо-каталог), `build_app` → `~/Library/Developer/Xcode/DerivedData` (`derived_data_path`). Внутри репо всегда `fastlane/report.xml`.
- App Group data goes through `SnapshotStore` in the `group.` container, never `Caches`: extensions are separate processes. Entitlement lives in `Configuration/GitMobile.entitlements` (`CODE_SIGN_ENTITLEMENTS`); the simulator honors it, real devices need the group registered by a signed device build.
- `UserDefaults` is not `Sendable` in Swift 6: store it as `nonisolated(unsafe) let` in `Sendable` wrappers.
- Adding a `GitLabNativeRoute` case breaks exhaustive switches in Home, Search, and the Todo catch-up fixture; grep for them before building.
- Running tests shuts down the booted simulator; boot it again before `simctl install/launch`.
- `SKTestSession(contentsOf:)` fails with `SKInternalErrorDomain Code=3` under `xcodebuild test` on Xcode 26+/iOS 26.5: the CLI does not sync the scheme's `.storekit` config to the simulator's storekitd, and `SKTestSession` methods log the error without throwing — detect it by `productsState != .loaded` and guard with `withKnownIssue { ... }` + `return`. Fixed in the iOS 26.6 runtime or when run from the Xcode IDE.
- Launch arguments passed via `simctl launch <udid> <bundle> <args>` arrive in `ProcessInfo`; a bare word (no `-`) works the same as `-flag` when the app checks `contains`.
- Real StoreKit prices in a paywall render only if the scheme's `.storekit` config is active (Xcode run or fixture launch arg); outside it `Product.products` hangs/loads empty — always give the paywall a "plans unavailable / Try Again" state.

## Provider-нейтральный словарь (миграция)
- `nonisolated` неприменим к typealias-декларациям — при SWIFT_DEFAULT_ACTOR_ISOLATION=MainActor типы и так не изолированы; модификатор ставится на тип, не на alias.
- Двусторонние alias-ы (Core→GitLab и GitLab→Core одновременно) дают ambiguous/circular ошибки: при переносе типа в Core старое имя сводится к одному алиасу вниз, и никогда не оставлять определений с обеих сторон.
- Переносимый convenience-init (например `ResourcePageEvent(apiResponse:)`) нельзя заменить экспериментальным extension — события живут в Feature-файлах call-sites; переносить verbatim в тело типа.
- Параметризованные XCTest- cases могут flake-ать по одному инстансу при параллельных клонах симулятора — перед фиксацией регрессии перезапустить один suite.
- Тесты матчатся на точные user-visible строки — при миграции copy (например, нейтрализации error-текстов) сначала грепай строку по GitMobileTests, иначе точный матч упадёт только в полном сьюте.
- Переименование тестовой фикстуры (glab-ios → demo-ios) без пересчёта вычисляемого ожидания ("GI" → "DI") ломает тест молча до следующего полного сьюта; агрегатные assertions типа avatarMark считают по содержимому, не по имени.
- Первая строка "Test case ... failed" без деталей — не «flake по умолчанию»: вытащи Expectation failed из xcresult (`xcresulttool get test-results activities --test-id ...`) прежде чем объявлять flake.
- Perf-тесты печатают значения через `print()`, который НЕ попадает в лог xcodebuild; вытаскивать из xcresult: `xcresulttool get log --path <xcresult> --type action` (теги `*_PERFORMANCE` в emittedOutput).
- `-only-testing` для Swift Testing требует точного имени с `()`: без скобок (`.../stableScrollGeometry`) совпадение тихо не находится → «0 tests total», а suite рапортует passed.
- Perf-бюджеты на симуляторе ломаются фоновой активностью машины: пиковые процессы (Spotlight mds, mediaanalysisd, игры/OrbStack) дают load 20–38 и разносят микро-фикстуры (<10 ms) на 1–2 порядка; крупные фикстуры стабильны ±5%. Полный сьют гонять только на спокойной машине (load < 6).
- `stableScrollGeometry` (heightSpread = 1074.33 pt, детерминированно) сломан давным-давно: воспроизводится и на c28e4ea (Nov 16), и на a6eeeb1 (Nov 18); тест писан 2026-07-28 под старый рантайм. Старые слои не собираются новым Swift — точный бисект невозможен. Не перформанс-бюджет, а структурный тест: нужен отдельный разбор (видимо, изменение поведения contentSize при программном скролле на iOS 26.5).

## Виджеты и extension-ы
- Код, который компилируют и приложение, и extension (снимок, store, `WidgetState`, `SharedDeepLink`), лежит в корневой `Shared/`, а не в `GitMobile/`: extension не должен тянуть `Core/` целиком. Логику выбора состояния держи чистой (без WidgetKit), тогда её можно тестировать.
- Ссылки из виджетов бывают двух видов: контентные `git-mobile://open?url=` идут в обычный deep-link пайплайн (парсер принимает ровно один параметр `url`), а фиксированные действия (`inbox`, `review`, `pro`) разбирает `SharedAppAction`. Не смешивай их в одном URL.
- Pro-гейт для действий из виджета применяется один раз в `AppActionRouter.receive`, после первой проверки entitlement (`hasLoadedEntitlements`), иначе подписчик при холодном старте попадает на paywall.
- Pro-флаг в App Group публикуй до загрузки продуктов StoreKit: `Product.products` может зависать, а виджет ждёт флаг.
- Нет аккаунта — действие виджета отбрасывается (`.signedOut`/`.failed`), иначе оно висит в роутере до следующего входа.

## Live Activities
- `NSSupportsLiveActivities` ставится в Info.plist приложения (`GitMobile-Info.plist`), а UI активности живёт в расширении `GitMobileWidgets`; `PipelineActivityAttributes` лежит в `Shared/` и компилируется в оба таргета.
- `Activity.request` работает только из foreground, а push нет (E6 заморожен, APNs недоступен на бесплатном аккаунте): активность обновляет только живое приложение, поэтому задавай `staleDate` и не обещай в UI «появится само».
- Время бегущего pipeline рисуй `Text(startedAt, style: .timer)`: оно идёт на lock screen без обновлений из приложения; итоговую длительность фиксируй в `ContentState` при завершении.
- `ContentState` ограничен ~4 КБ: стадии кодируй коротко (имя, статус enum, счётчики), режь число стадий и держи тест на размер худшего случая.
- iOS ограничивает число активностей на приложение, а завершённые висят на lock screen: держи свой потолок ниже (`maxConcurrent`), новая вытесняет самую старую, завершённые первыми.
- ActivityKit прячь за протокол (`PipelineActivityHosting`): правила трекинга тестируются без настоящей активности.

## Симулятор и тесты
- «The test runner hung before establishing connection» — сбой окружения, не тестов (в логе нет `✘`): `simctl shutdown` + `boot` и повторный запуск тех же тестов.
- Фильтр `-only-testing` с неверным именем не падает, а запускает 0 тестов и даёт «passed»: проверяй, что в xcresult есть ожидаемые тест-кейсы.
- Список джоб с `include_retried=true` содержит и заменённые попытки: не предлагай Retry джобе, для которой есть более новая с тем же именем и стадией (`id` больше), иначе GitLab ответит 403, а общий маппинг покажет «нет прав».
- Тест, который меряет раскладку SwiftUI, должен дождаться асинхронного `.task`-контента (заглушка картинки меняется на «failed»/«loaded» и сдвигает высоту) до снятия базовой высоты: `Task.yield` не хватает, опрашивай `contentSize` до стабильности.

## GitHub Actions (G1)
- `GitHubRESTRequest.path` с `?query` (ссылки Link) шёл через path-кодирование: `?` превращался в `%3F`, и вторые страницы давали 404. Теперь клиент отделяет встроенный query; новый путь пагинации всегда проверяй тестом на итоговый URL.
- Memberwise-инициализаторов у GitLab-моделей нет (только `init(from:)`): адаптеры GitHub строят их через `init` в extension того же модуля, без JSON-пересборки.
- Горизонт `.pipelines` включает раздел, но не Retry/Cancel/Track и не Home-модули: для них отдельные горизонты (`pipelineActions`, `pipelineTracking`, `homePipelines`). Новый провайдер с чтением Actions не должен получать запись и Live Activities по умолчанию.
- Логи Actions: редирект на другой хост, BOM, timestamp на каждой строке, `##[error]`/`##[group]`. Скачивать общим `URLSessionGitLabHTTPFileDownloader` (он снимает креды при смене origin и режет размер), затем нормализовать файл; `##[error]` переписан в `Error:`, иначе индексатор не найдёт «первую ошибку».
- `#require(... #require(...) ...)` внутри другого `#require` даёт «recursive expansion of macro»: выноси вложенное в отдельную строку.
- Реальные ответы `gh api` на публичных репозиториях (cli/cli, home-assistant/core): имена джоб бывают с нераскрытым `${{ matrix.* }}`, у skipped-джоб `started_at` может быть раньше `created_at` соседей, а у run с `conclusion: action_required` нет джоб. Не полагайся на порядок и непустоту.

## Группы и breadcrumbs
- Новый case в `GitLabNativeRoute` ломает все exhaustive `switch` (Home, Search, `TodoCatchUpFixtureView`): ищи их по ошибке «switch must be exhaustive», а не по grep.
- `owner` у проекта приходит только для personal namespace (`namespace.kind == "user"`) и только в полном (не `simple=true`) ответе: id пользователя для ссылки на профиль берём оттуда, id неймспейса — не id пользователя.
- Модель с `status = .loading` и guard `loadIfNeeded` только из `.idle` обязана вернуть статус при отмене: `.task` корня NavigationStack отменяется при push (ссылка из виджета открывает pipeline сразу), и «loading» зависает навсегда. На ранних `return` в catch/guard восстанавливай предыдущий статус.

## GitHub Actions: rerun/cancel и отслеживание (G2)
- Новое требование/расширение протокола в файле с `nonisolated` типами нужно объявлять в `nonisolated extension`: дефолтная реализация в обычном extension по умолчанию main-actor и ломает конформанс «crosses into main actor-isolated code».
- Rerun/cancel GitHub отвечают пустым `{}` (201/202): состояние нужно перечитать GET и вернуть для reconcile. Per-job cancel/play в Actions нет, retry job — только у завершённого run; это выражено в `GitLabPipelineActionCapabilities`, а не в проверках по id провайдера.
- 409/422 у GitHub — отказ запроса (ничего не применено): маппь в `.validation` (rejected), иначе UI скажет «GitHub мог получить действие».
- Один push порождает несколько workflow-run: finder подписки берёт самый свежий из последних 10 с активным статусом, иначе Live Activity привязывается к уже завершённому «последнему» run.
- Deep link GitHub (`owner/repo/actions/runs/N`) без маркера `-`: парсер GitLab отдаёт такой URL как проект с длинным путём. Run-ссылку нужно распознавать до ветки «проект».
- Home-загрузчик чужого провайдера не должен строить GitLab-эндпоинт: у протокола есть форма `loadPipelines(projectID:perPage:)` с GitLab-дефолтом. Репозиторий без Actions отвечает 404/403 — для модуля это пустой список, а не ошибка всего блока.
- `xcodebuild test` клонирует и гасит симулятор: перед скриншотом после прогона тестов делай `simctl boot` заново.

## GitHub Issues, чтение (G3)
- `/repos/{o}/{r}/issues` отдаёт и pull request (ключ `pull_request`): фильтруй, а страницу, целиком состоящую из PR, дочитывай по `next`, иначе список окажется пустым с «ещё». `open_issues_count` репозитория тоже включает PR: счётчик issues бери из `search/issues` (`type:issue state:open`, `total_count`).
- Включение горизонта `.issues` для провайдера автоматически включает всё, что на нём висит (Home «My issues», кнопка нового issue). Перед включением проверь `supports(.issues)` во всех местах и вынеси запись/ленты в отдельные горизонты (`.issueWrite`, `.homeIssues`).
- `GitHubUserSummary` не декодировал `avatar_url` (ключ в Swift `avatarURL`): аватары репозиториев/аккаунта были всегда `nil`. Новую модель с REST-полями сразу проверяй тестом на реальном JSON.
- Raw-строка `#"""` ломается на `\#` в теле GitHub-markdown (`\#15066`): для фикстур с реальными телами используй `##"""`.
- Тела issue содержат `<img src=… alt=…>` (так вставляются картинки): общий markdown-рендерер показывает их текстом, поэтому провайдер переписывает в `![alt](src)` до рендера (HTTPS only, код-блоки не трогать). Картинки приватных репозиториев (`github.com/user-attachments`) без cookie не грузятся: нужен `body_html` (вынесено).
- Токен GitHub не отправляется на картинки/аватары: у `GitLabMarkdownImageRequestPolicy` есть неавторизованный `init()`; GitHub-изображения живут на сторонних хостах (githubusercontent, S3 по подписанному редиректу).
- `#expect(try #require(... try #require(...)))` падает на «recursive expansion of macro»: выноси внутренний `#require` в `let`.
- DEBUG-фикстура, у которой адаптеры создаются в `init` View, пересоздаётся при перерисовке родителя, а `@State` вложенных экранов хранит первый экземпляр лоадера: общее состояние (кэш счётчиков реакций) держи в `static`.


## GitHub Pull requests, чтение (G4)
- `/pulls` не умеет фильтр merged: `state=closed` отдаёт и закрытые, и влитые. Делить надо по `merged_at` на клиенте, а страницу, где после фильтра пусто, дочитывать по `next` (с лимитом пропусков). В списке `merged` и `mergeable_state` нет, они приходят только в `/pulls/{n}`.
- `mergeable_state` и `conclusion` check-run расширяются без предупреждения: маппь в enum с `unknown`, не падай на незнакомом значении (неизвестный conclusion считай провалом, а не успехом).
- Inline-комментарий `line == null` значит outdated; позицию берут по `original_commit_id` и `diff_hunk`. Для контекстной строки старый номер считается по hunk (старый и новый номер расходятся на сумму `+`/`-` выше неё), а не равен `line`.
- Ревью без тела и вердикта (`COMMENTED` с пустым body) лишь обёртка inline-комментариев: в ленту отдельной записью не нужна. Запрошенные ревьюеры у закрытого/влитого PR устаревшие: не показывай «Review requested».
- Файл без `patch` (бинарный, слишком большой) должен давать заглушку, а не пустой diff. Резолв тредов и `reviewDecision` есть только в GraphQL: в REST-режиме `resolvable = false`.
- Включение `.mergeRequests` включает Home, запись, approvals и GitLab-readiness. Перед включением выноси их в отдельные горизонты (`.mergeRequestWrite`, `.mergeRequestApprovals`, `.homeMergeRequests`).
- Тест с ожиданиями по числам фикстуры сначала сверяй скриптом по самой фикстуре (число тредов считали на глаз и ошиблись).

## Диплинк на джобу и системный share
- `GitLabPipelineRoute` — навигационная идентичность: любое чтение без фокуса должно сравниваться через `withoutFocus`, иначе новый `focusJobID` ломает дедуп и Activity-ключ.
- Тап по джобе из detail-списка и sheet после диплинка используют один `GitLabJobTraceContext`; сделав его `Identifiable`, не забудь, что прежние `NavigationLink.value`-пути могут подхватить новый conform.
- Фокус-джоба (deep link `/-/jobs/<id>`) разрешается через `loadJob(projectID:jobID:)` без pipelineID: `GitLabJobRoute` требует pipelineID, которого в ссылке нет. Держи оба: per-route загрузка для UI, широкая для диплинк-резолвера.

## Wrap lines в логах и гейтинг Tools
- Wrap-режим делает высоту строки переменной: кастомному layout нужны посчитанные высоты строк и их префикс-суммы для y-offset; кэш высот и префиксы инвалидируются при переключении тумблера и замене документа, иначе yOffset съезжает.
- Секция без гейтинга доживает до релиза: «Tools» с Coming Soon рендерилась для всех провайдеров. Каждая плитка носит горизонт, который её реально обслуживает, а секция фильтрует по `providerManifest.supports(...)` — то же правило, что у остальных разделов.

## Liquid glass в тулбарах
- Кастомная круглая кнопка (аватар) в ToolbarItem на iOS 26 рисуется внутри общей стеклянной капсулы тулбара и выглядит овальной. Фикс: `.sharedBackgroundVisibility(.hidden)` на ToolbarItem (это ToolbarContent-модификатор, не View — на кнопку не вешается). Если body после этого перестаёт type-check, вынеси кнопку в отдельную struct.

## Reactive OAuth refresh (GitHub client)
- Клиент-структура с фиксированным авторизационным полем после первой ротации токена навсегда шлёт старый: каждый запрос платит 401→refresh→retry, refresh-токен ротируется зря. Держи последний authorization в боксе (lock-класс, не actor — есть sync-вызовы).
- `nonisolated` нельзя на actor-декларацию целиком, а дефолтная MainActor-изоляция проекта (SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor) делает класс без `nonisolated` main-actor-изолированным — у shared-утилит помни про `nonisolated final class`.

## Worktree-агенты и базовый коммит
- Запуская агента в worktree, явно указывай базовый коммит/ветку для его ветки: worktree создаётся от HEAD в момент спавна, и на длинной сессии он может отстать от main на сотни коммитов (структура папок успела смениться). Перенос — новый коммит поверх актуального main (cherry-pick + ручная адаптация), не merge устаревшей ветки: он «сольёт» всё расхождение.

## GitHub Notifications, Home и Search (G5)
- `/notifications` требует токен: фикстуры пишутся руками по документированной схеме и в док-комментарии первого файла явно помечаются SYNTHETIC; публичные `/search/*` снимаются реальным `gh api`. В тестах на PUT/PATCH достаточно маршрута на GitHubRoutingTransport — запись GitHub не дёргать.
- Поисковый адаптер, обслуживающий протокол с `after nextPageURL`, обязан пробрасывать Link-header `next` через `sendRaw`: первый работающий вариант «только первая страница» незаметен, пока не подключишь живой пагинатор — тест на вторую страницу обязателен.
- DEBUG-фикстурный транспорт должен отвечать формой, которую реально декодирует адаптер (для `/user/repos` — массив объектов, не search-envelope): юнит-тесты на своих заглушках зелёные, а фиксшн-экран падает «Could not load». Разные ответы на один путь в фикстуре — сразу проверяй на симуляторе все секции.
- `Hasher()` без seed рандомит по запуску процесса: стабильный id «путь → число» внутри сессии ок для маршрутов, но не в сравнении между запусками/процессами.

## GitHub assigned PR и Inbox (LSDGM-15)
- Маппинг search-элемента в MR: `projectID` — хэш `owner/name`, без `resolver.remember` detail-экран уйдёт в `GET /repositories/{hash}` и упадёт.
- `#expect(list.allSatisfy(\.prop))` не компилируется («call can throw») — пиши `#expect(list.map(\.prop) == [...])`.
- Два `xcodebuild` на одном `-derivedDataPath` дают «database is locked»: дождись чужого прогона (он виден в `pgrep -fl xcodebuild`), не убивай его процесс.

## GitHub звёзды и write-запросы (LSDGM-16)
- `PUT /user/starred/{owner}/{repo}` требует `Content-Length: 0` (документация GitHub): передавай пустой `Data()` как body, а не `nil`.
- `GET /user/starred/{owner}/{repo}`: 204 — звезда есть, 404 — нет. Ловить 404 только в `isStarred`; остальные ошибки пробрасывать.

## GitHub issue write (LSDGM-17)
- `static let` внутри generic-типа не компилируется («static stored properties not supported in generic types») — таблицу вынеси в не-generic namespace.
- `*FixtureView` компилируются в приложение и ссылаются на заглушки провайдера: перед удалением/сменой заглушки или сигнатуры грепай весь `GitMobile`, не только провайдер.

## GitHub PR write (LSDGM-18)
- `throw .case(...)` внутри обычного `do {}` typed-throws функции не типизируется («any Error has no member»): выноси guard/throw за do либо пиши `do throws(E)`.
- Write-эндпоинты, чей ответ адаптер не читает (POST reviews, PUT merge/dismissals), гоняй через `sendJSONBody` (Void-декод): `sendJSON` с конкретным Decodable упадёт, если сервер вернёт другую форму.
- Mock-транспорт маршрутизирует по `path?query`: GET с `per_page=100` требует ключ с query, иначе 404 в тестах.
- Discussion ID write-ответа обязан совпадать с read-шейпом (`comment-{id}` / `thread-{id}`), иначе `reconcileItem` по `identity: \.id` вставит дубль вместо апдейта.
- Свежему diff-комментарию нужен note.position (из входного `GitLabDiffLinePosition`), иначе `GitLabDiffDiscussionIndex` его пропустит — не появится на линии до reload.
- Worktree не наследует git-игнорируемый `Configuration/Secrets.xcconfig` из основного чекаута: сборка зелёная, но `AppBootstrapTests` падает на пустом `GitLabComOAuthApplicationID`. Копируй secrets при первом тестовом прогоне в worktree.

## Diff word-подсветка мульти-ханков (LSDGM-19)
- `test-without-building` после смены исходников гоняет устаревший products-бинарь: xcresult показывает «TEST SUCCEEDED» при «0 тестов», красный тест выглядит зелёным. Всегда `build-for-testing` перед прогоном, затем `test-without-building`.
- Стек краша сидит в `lastExceptionBacktrace` .ips-репорта (`~/Library/Logs/DiagnosticReports/GitMobile-*.ips`), не в `threads[faultingThread]` — декодируй именно его.
- `fileprivate` static в main-таргете недоступен тестам.
- Статические методы в обычном `extension` получают MainActor-изоляцию модуля и не передаются в `@Sendable`-замыкание («loses global actor»): ставь `nonisolated extension`. Вложенный `#require` внутри `#require(...)` даёт «recursive expansion of macro» — выноси внутренний в `let`.
- Нейтральный маппинг `GitLabAPIError.bitbucket(_:)` теряет `missingScopes` у 403: ловить `BitbucketRESTClientError` до маппинга, если UI должен назвать скоуп. Ключ Keychain из UUID — только SHA256, не `hashValue` (рандомизируется на процесс).
- `NSLock.lock()`/`unlock()` не компилируются внутри `async`-функции (в т.ч. в тестовом транспорте): вынеси запись под замком в синхронный метод.

## Делегированный агент с правками кода — только в воркспейсе
In-process Agent-вызов (в т.ч. fork) с правкой кода без `isolation: "worktree"`
наследует cwd main-дерева: агент пишет свой WIP в общую ветку, мержи
параллельных задач ломаются. Перед запуском кодо-пишущего агента —
`orca worktree create` (см. .claude/docs/process/workspaces.md) или
`isolation: "worktree"`. Перенос уже написанного: rsync diff-файлы +
untracked, commit в воркспейсе, `git checkout --` + `git clean -fd` в main.
- Проверка guard-хуков «вживую»: фикстуры с запрещёнными литералами (атрибуционный трейлер, `orca worktree create`) в самой Bash-команде ловятся тем же хуком — пишите фикстуры в файл и прогоняйте циклом по строкам.
- Guard-хуки match'ат по подстроке всей команды, включая тела heredoc: команда, пишущая текст-упоминание запретной фразы (доки, уроки), будет deny. Обход — файл-посредник в /tmp + `cat >>`, либо `GITMOBILE_HOOKS=off`.

## Bitbucket дерево, файлы и коммиты (LSDGM-26)
- `src/{ref}/…` режет реф по первому слэшу (живой запрос: `src/feature%2Fx/` и `src/feature/x/` ищут реф `feature`): реф со слэшем заменяй хэшем tip-коммита (`commits/{ref}?pagelen=1`); `commits/…` и `refs/branches/…` читают `feature/x` одним рефом.
- Новый горизонт манифеста ничего не скрывает, пока провайдер не в `KnownProviders.all`: оболочка берёт манифест оттуда и для неизвестного providerID откатывается на GitLab (все горизонты).

## Приёмка
- Воркспейс создавай только привязанным к тикету (`orca worktree` create c флагом Linear-issue); поимённый create без тикета оставляет worktree неприкреплённым к карточке.

## Relay и вебхуки (LSDGM-28)
- `POST /projects/:id/hooks` в GitLab включает `push_events` по умолчанию: при создании хука для relay явно слать `push_events:false`, иначе каждый push шлёт лишний вызов.
- GitHub-вебхук подписывает **сырое тело**: HMAC считать по байтам запроса до JSON.parse; `content_type` обязан быть `json`, иначе payload придёт form-encoded.
- Вебхуки приходят вразнобой (`workflow_job` completed может обогнать in_progress): статус джоба/рана только вперёд, иначе активность «откатывается».
- Swift Testing: `#require` внутри аргумента другого `#require` падает «recursive expansion of macro» — разбивать на две строки. Вложенный `struct Body` в generic-функции не компилируется — выносить на уровень файла.

## Диагностика relay (LSDGM-31)
- Тихий `try?`/`return` в цепочке relay → «ничего не работает, непонятно где»: у каждого звена своя строка лога (`RelayLog` в приложении, `logger.ts` на сервере), причины отказа — значением (`Result<_, Failure>`), а не `nil`.
- Логи relay и приложения — только факты: путь `/v1/hooks/<id8>/***`, статусы, причины; ни hookToken, ни bearer, ни push-токена. Тест на «секрет не в строке лога» обязателен для нового лог-места.
- Test-seam на `nonisolated(unsafe) static var`, который пишут из теста и читают из осиротевших `Task`: гонка валит весь раннер («Crash: _applyScopingTraits»). Доступ — только под `NSLock`.

## Push-to-start (LSDGM-33)
- В wire-фикстуре с `ref: null` Swift `JSONEncoder` молча опускает поле при опционале: фикс-тест приложения против fixture через `JSONSerialization` падает «невидимой» разницей (NSNull vs absent). `null` в общем fixture не писать — только опущенное поле или не-optional; relay-валидатор обязан принимать оба варианта (`s.ref == null || s.ref === undefined`).
- Незакоммиченный дифф предыдущего агента сначала прогонять через `xcodebuild build`: недописанный код часто не собирается (несуществующие API, redeclaration), и «ревью» мёртвого кода теряет смысл до компиляции.

## Статусы пайплайнов после перезапуска (LSDGM-35)
- Ответ API может попасть в кэш ответов и остаться fresh — опрос «по isActivelyChanging» никогда не стартует для pipeline, которая умерла и перезапустилась, пока экран был скрыт. Ревалидация при повторном показе — по времени последней успешной загрузки модели (`PipelineScreenPolicy`), не по age кэша.
- Опрос «ничего не менялось» с `.ifStale` при кэше `.completed` (`freshFor` 5 мин) в сеть не ходит: опрос идёт только с `.always` (условный запрос, ETag), иначе интервал в коде — фикция (LSDGM-36).

## Fastfile и CI-переменные (LSDGM-49)
- Ruby 4 `gsub` c блочным `{|line, key|}` даёт в `key` весь матч (плюс `\s*` с конец строки ловит только пустое значение): ключ брать через `Regexp.last_match(1)`, а скрипт из workflow прогонять локально на реальном файле до коммита.
- Секреты в публичном репо: имя env-переменной в коде — ок, значение — нет; lane обязан отказывать credential-файлу внутри репо (`start_with?(PROJECT_ROOT)`).
- Build number запекается в архив при `gym`: инкремент от `latest_testflight_build_number` ставить **до** `build_app`, не после.
- `create_keychain` — `name` и `path` взаимоисключающие (conflicting_options): передавать только полный `path`; bundle id из профиля парсить с явным префиксом team id, иначе жадный `[^<]*\.` съедает всё до последней точки (останется «widgets» вместо полного id).
- `security cms -D` без `-k` берёт default keychain: на self-hosted ранере default-keychain — data-protection директория (UUID-папка), и `cms` падает `UNIX[Is a directory]`. Temp-ключницу передавать явно (`-k <path>`) (LSDGM-52).
- Не-ephemeral ранер: temp-ключницу удалять в `ensure` после установки подписи — `delete_keychain` убирает и запись из search list; иначе записи копятся между прогонами (LSDGM-52, 2026-12-05).

## xcconfig и URL (`https://`)
- В `.xcconfig` всё после `//` — комментарий: литеральный `https://…` обрезается до `https:`. Обход — `https:/$()/host/…` (`$()` раскрывается в пустую строку при сборке и даёт `//`). Это РАБОЧИЙ трюк, не мусор: не «чинить» обратно на литеральные слеши (инцидент 2026-12-04 — relay URL в Secrets.xcconfig).
- Для CI это прозрачно: секрет уже содержит нормальный `https://…`, хак нужен только в локальном Secrets.xcconfig.

## Self-hosted runner (LSDGM-50)
- Первый прогон job на свежем раннере ставит `bundle install` сам (берёт Gemfile из checkout) — несколько минут; последующие прогоны переиспользуют bundle. Не «чинить» это в workflow.
- Системный Ruby macOS (2.6) не годится для fastlane: и workflow, и `ci/runner/setup.sh` проверяют >= 3.1 и падают с подсказкой `brew install ruby`, а не молча.
- Раннер регистрируется вне репо (`~/actions-runner/…`), регистрационный токен одноразовый (~1 ч) и никогда не коммитится; инвариант безопасности: `release.yml` триггерится ТОЛЬКО на `push: tags: v*` этого репо — форк-PR секретов и self-hosted не видят.
- Лог идущей джобы: статус джобы в `GitLabJobTraceContext` — снимок на момент тапа. Живой статус и шаги берёт `JobTraceLoading.loadProgress` (GitHub: `GET …/actions/jobs/{id}`); после терминального статуса нужен ещё один reload лога — иначе в кэше остаётся хвост «до завершения».
- Подмена документа лога (`replaceDocument`) не должна сбрасывать скролл в 0 — иначе автоподхват каждые N секунд выкидывает читателя в начало. Держим offset, а у конца лога — липнем к концу.

## Keychains: delete-keychain удаляет файл (инцидент 2026-12-05)
- `security delete-keychain <path>` удаляет САМ ФАЙЛ ключницы, а не только запись из search list. Чистка мусорных записей списка — только `security list-keychains -s <минимальный набор>` (перечитать желаемый список). Никогда не смешивать.
- Никогда не запускать `security list-keychains | xargs security delete-keychain` и вообще пакетное удаление ключниц: вместе с мусорными попадает login. Утрата — irreversible: identities (dist-ключ подписи), пароли, сертификаты.
- Root cause накопления мусора в search list: Fastfile `setup_signing` вызывает `create_keychain`, но не `delete_keychain` после сборки — каждая локальная Signing-сборка оставляла temp-ключницу в списке. Фикс: после `build_app` в signing-пути добавлять `delete_keychain(keychain_path: ...)` (в ensure), либо не делать `login_keychain: true`-подобных добавлений.
- Восстановление identity после утраты: `security import ~/.appstoreconnect/certs/distribution.p12 -k <login-keychain-UUID> -P '<пароль p12>' -T /usr/bin/codesign` — ключи и сертификаты хранить при `~/.appstoreconnect/certs/` (сработало: p12/профили/ASC-ключи пережили инцидент).
- Дефолтную/login-ключницу macOS хранит как UUID-папку (`~/Library/Keychains/<UUID>/keychain-2.db`); `login.keychain-db` может не существовать, это не признак поломки. Диагностика: `security list-keychains`, `security default-keychain`.

## Runner security (LSDGM-53)
- Любой self-hosted job на PR (не только release) обязан нести fork-guard `if: github.event_name == 'push' || github.event.pull_request.head.repo.full_name == github.repository` — форк-PR не должен исполняться на маке владельца.
- `svc.sh` у actions-runner — per-user LaunchAgent (`~/Library/LaunchAgents`), НЕ демон: на daily-driver Mac он крутится под залогиненным юзером. Реальная изоляция — отдельный non-admin юзер + LaunchDaemon с `UserName` (шаблон через `GITHUB_ACTIONS_RUNNER_SERVICE_TEMPLATE`); `setup.sh --dedicated-user` это только печатает, не автоматизирует.


## Условные ETag-запросы GitHub REST (LSDGM-48)
- Swift не выводит «порядковый» словарь для LRU: `Dictionary.keys.first` — произвольный элемент, eviction шумит. Для реального LRU порядок вести явно (массив ключей или linked list).
- `#expect(throws:)` без `perform` требует `async throws`-замыкания: обычный `try await` внутри — ошибка компиляции, не теста.
- 304 у условного запроса не несёт Link-заголовков: пагинационные метаданные из not-modified ответа читать нельзя — возвращать nil и отдавать кэшированный body.

## CI codesign hang (LSDGM-54)
- `import_certificate` без `keychain_password:` не может поставить `set-key-partition-list`, и `codesign` на раннере виснет на GUI-диалоге доступа к ключу (0% CPU, рядом `SecurityAgent`). Всегда передавать пароль temp-ключницы; шаг archive/upload ограничен `timeout-minutes: 45`.
- Temp-ключница должна переживать `setup_signing`: `ensure` внутри метода удалял её до `build_app`, и `codesign` брал identity из закрытой login-ключницы (`errSecInternalComponent`, LSDGM-56). Удаление — в `ensure` лейна после `build_app`/upload (`cleanup_signing_keychain`), в `setup_signing` — только на error-пути. Для CI в `xcargs` ставить `OTHER_CODE_SIGN_FLAGS=--keychain <temp>`, иначе codesign обходит весь search list и натыкается на копию identity в login.
- `OTHER_CODE_SIGN_FLAGS` не действует на `xcodebuild -exportArchive`: он переподписывает через `codesign -f -s` без возможности передать `--keychain`, и codesign снова уходит в login. Фикс (LSDGM-57): после создания temp-ключницы ставить её ПЕРВОЙ в user search list (`security list-keychains -d user -s <temp> <старые…>`), исходный список снапшотить ДО `create_keychain` (и без самого temp-пути) и восстанавливать в cleanup.

## Права воркера: dontAsk + allowlist (LSDGM-55)
- В git worktree Claude Code читает `.claude/settings.local.json` и из корня main-чекаута, и из стартовой директории: правила мержатся, скаляры (`defaultMode`) берутся от main. Local-файл в main-дереве достаётся всем воркерам — держать его пустым.
- `defaultMode` `auto`/`bypassPermissions` из project/local settings игнорируется, `dontAsk` — применяется (проверено `claude -p`: init `permissionMode: dontAsk`).
- Списки `permissions.allow` мержатся между файлами: allow общего `.claude/settings.json` (`orca *`, `git worktree remove *`) достаются воркеру — закрывать deny в профиле и хуком, а не надеяться на «строгий» allow.
- В dontAsk запись в `.claude/**` (protected paths) отклоняется всегда, allow не помогает: тикеты по `.claude/**` — `--bypass` или координатор в main.
- guard-bash матчит текст команды: `git push`/`rm ~/…` внутри heredoc или сообщения коммита тоже deny. Длинный текст с такими словами — файлом через Write, не heredoc.
