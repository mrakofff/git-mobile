# Задача: GitHub web-flow sign-in (Authorization Code + PKCE + client secret)

**Статус:** влито в main (c26f222), приёмка на устройстве
**Работа:** коммит c26f222 в main (web flow); worktree `.claude/worktrees/agent-webflow` может быть удалён
**База:** main @ 6d7644d
**Linear:** LSDPL-791 (Unify sign-in) — частный шаг; после приёмки отчитаться в комментарии.

## Контекст (уже готово на main)

- GitHub App пересоздан пользователем: Client ID `Iv23liii7FphGl2FwVnd`,
  client secret — в локальном (git-ignored)
  `Configuration/Secrets.xcconfig` → `GITHUB_COM_OAUTH_CLIENT_SECRET`,
  резолвится в Info.plist `GitHubComOAuthClientSecret`.
  Reader: `GitHubDeviceFlowRuntimeConfiguration.githubComClientSecret()`
  (GitMobile/Providers/GitHub/Authentication/GitHubDeviceFlowRuntimeConfiguration.swift).
- Redirect URI `git-mobile://oauth/callback` зарегистрирован в App и в
  Info.plist (URL scheme `git-mobile`). Константы:
  `GitLabOAuthConfiguration.callbackScheme` / `.redirectURIString`.
- Expire user authorization tokens ENABLED: дов refresh-конвейер уже
  работает (`GitHubOAuthTokenClient.refresh`,
  `GitLabOAuthRefreshCoordinator`, `GitHubAuthorizationBox` в
  GitHubRESTClient). НЕ трогать.
- Обёртка `ASWebAuthenticationSession` переиспользуема:
  GitMobile/Providers/GitLab/Authentication/GitLabOAuthWebAuthentication.swift
  (`GitLabOAuthWebAuthenticating`, протоколы нейтральны по названию).
- PKCE-генератор: `GitLabOAuthPKCE` (найти рядом с конфигом).
- Документация процесса: docs/OAUTH_SETUP.md секция «GitHub sign-in».

## Что сделать

1. **`GitHubOAuthConfiguration`** (новый файл в
   GitMobile/Providers/GitHub/Authentication/, по образцу
   GitLabOAuthConfiguration):
   - init(clientID:clientSecret:) + валидация (оба non-empty).
   - `authorizationURL(pkce:)` →
     `https://github.com/login/oauth/authorize` c query:
     `client_id`, `redirect_uri=git-mobile://oauth/callback`,
     `response_type=code`, `state`, `code_challenge`,
     `code_challenge_method=S256`, `allow_signup=false`.
     ВНИМАНИЕ: GitHub App НЕ использует параметр scope.
   - `authorizationCodeTokenRequest(code:codeVerifier:)` →
     `POST https://github.com/login/oauth/access_token`, form-fields:
     `client_id`, `client_secret`, `code`, `code_verifier`,
     `grant_type=authorization_code`,
     `redirect_uri=git-mobile://oauth/callback`,
     Accept: application/json.
   - Парсер callback: scheme/host(/path) сверка + `state` match +
     `error` → `access_denied` и прочие (переиспользовать shape
     GitLabOAuthCallbackError, но kendi тип с GitHub-текстами).
2. **Расширение `GitHubOAuthTokenClient`**: реализовать
   `exchangeAuthorizationCode` (сейчас unreachable `.invalidRequest`):
   выполнить token request, распарсить
   `access_token` + `refresh_token` + `expires_in` (+ возможно
   `refresh_token_expires_in` — игнорировать, если нет) →
   `GitLabCredential.oauth(accessToken:refreshToken:expiresAt:)`.
   Пустой refresh_token или expires_in ≤ 0 → `.unsupportedResponse`
   (сессия без expiring tokens в web flow не принимается).
   Endpoint-ошибки: `incorrect_client_credentials` → `.invalidApplication`,
   `access_denied` → topic-level (маппить консистентно с refresh-веткой).
   Секрет отсутствует → early throw `.invalidRequest`-подобный
   (форма ошибки: no secret — которая UI-ветка переводит в Device Flow).
3. **Композиция sign-in** (GitMobile/Features/Authentication/) —
   ПРАВКА от пользователя: web flow — это ЗАМЕНА текущего GitHub-входа,
   НЕ новая секция; поля общие → одна форма/экран на провайдера.
   - GitHub-пилл на landing ведёт в ОДИН GitHub sign-in экран
     (замена текущего Device Flow экрана), где варианты в приоритете:
     a) Web flow (client ID + secret доступны) — primary кнопка
        «Sign in with GitHub»: строим PKCE, `ASWebAuthenticationSession`
        (переиспользуя `ASWebAuthenticationSessionGitLabOAuthAuthenticator`),
        парсим callback, обмениваем код, получаем сессию → `GET /user`
        (тот же post-token validation) → establish.
     b) Access token — та же единая PAT-форма
        `PersonalAccessTokenSignInScene` с селектором провайдера
        (уже существует, `PatSignInProvider.github`); НЕ создавать
        параллельный GitHub-PAT экран. Инструкция-ссылка под формой —
        уже провайдер-специфичная (`personalAccessTokenSetupURL`).
     c) Device Flow — tertiary fallback-ссылка («Use the code-based
        sign-in instead»), нужен для GHE/без секрета; не отдельная
        секция на landing.
   - Только client ID (нет секрета) → web-кнопка скрыта, Device Flow
     остаётся доступным на том же экране.
   - Отмена/`access_denied`/state mismatch → тихий возврат на landing
     (уже как в GitLab flow).
4. **Тесты** (GitMobileTests, mock-транспорт, без сети):
   - authorizationURL: все параметры, S256, порядок неважен.
   - Token request: form-fields, метод, Accept.
   - exchangeAuthorizationCode: happy path (с refresh/expires),
     отсутствие refresh → unsupportedResponse,
     `incorrect_client_credentials` → invalidApplication.
   - Callback parser: good, state mismatch, error=access_denied,
     мусорный URL.
   - Композиционный гейт: без секрета → Device Flow; с секретом → web
     flow (unit через runtime-конфиг).

## Ограничения

- НЕ трогать refresh-конвейер (GitHubAuthorizationBox, coordinator).
- Device Flow не деградировать: существующие тесты должны остаться
  зелёными (focused запуск только по затронутым файлам, потом один
  полный прогон перед докладом).
- Писать хвосты как для GitHub App (client secret — в
  Secrets.xcconfig, читать только через runtime-конфиг; в тесты
  секрет не вставлять, мокать конфиг).
- Проверка в симуляторе обязательна: реальный web flow вход с Client
  ID пользователя (значения уже в Secrets.xcconfig worktree — они
  git-ignored, при создании worktree НЕ скопировались; скопировать
  Configuration/Secrets.xcconfig из main-репо вручную).
- Коммит — после приёмки пользователем, не самостоятельно.

## Критерии приёмки

- [ ] GitHub-пилл с секретом → один sign-in экран, primary web flow:
      страница Authorize, тап → возврат в приложение, Home
      GitHub-аккаунта.
- [ ] С того же экрана доступен PAT-вход (общая
      `PersonalAccessTokenSignInScene`, provider = .github) и
      Device Flow fallback.
- [ ] Без секрета web-кнопка скрыта, Device Flow работает как раньше.
- [ ] Refresh-конвейер не изменился (этот файл-набор тестов зелёный).
- [ ] Focused тесты зелёные; полный прогон один перед докладом.
- [ ] симулятор-скриншоты: страница authorize, возврат, landing-fallback.
