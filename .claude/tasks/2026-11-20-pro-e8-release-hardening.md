# Задача: E8 — релизная подготовка Pro и extensions

**Статус:** frozen (личное использование, платный Apple-аккаунт недоступен)
**Создана:** 2026-11-20
**План:** .claude/plans/2026-11-20-extensions-and-pro.md

+++ ### Цель

Привести проект в состояние, проходящее App Review с подпиской и extension-ами.

+++ ### Скоуп

- Privacy: `PrivacyInfo.xcprivacy` приложения и **каждого extension**
  (required-reason API: UserDefaults, file timestamp и т.д.); `PRIVACY.md`
  (данные, App Group, push-бэкенд если есть).
- Paywall-соответствие: цена/период, авто-продление, Terms и Privacy
  ссылки, Restore, «Управление подпиской»; описание подписки в
  метаданных.
- App Store Connect: product IDs, группа подписок, локализации (рус/англ),
  review notes с тестовым аккаунтом/PAT для ревьюера (GitLab-токен —
  выдаёт пользователь).
- Размер/запуск: extension-ы не раздувают приложение необоснованно;
  deployment target extension-ов = 26.0.
- Self-review (AGENTS.md): глубокое ревью всех изменений серии E1–E7.
- `docs/LESSONS_LEARNED.md`: дописать найденные грабли (App Group, keychain
  group, StoreKit в extension).
- Полный тест-сьют **один раз** на финальном состоянии.

+++ ### ЗАПРЕЩЕНО трогать

- Отправку билда в App Store/TestFlight без явного слова пользователя.
- Создание сущностей в App Store Connect от имени пользователя.

+++ ### Критерии приёмки

- Полный сьют зелёный без нового негатива к базе (7 perf-бюджетов — известная
  база).
- Чек-лист App Review закрыт (privacy, paywall, restore, demo-доступ).
- LESSONS_LEARNED обновлён.

+++ ### Порядок / Связи / Открытые вопросы

- Последняя; зависит от E1–E5 (и E7, если реализуется).
- Открыто: вопрос 1 плана (публикация) — без него задача не стартует.
