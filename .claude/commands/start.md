# Запуск воркера

Чек-лист запуска (bun-скриптов нет — исполняется вручную, по порядку;
подробности — `.claude/docs/process/coordinator.md` и
`workspaces.md`).

1. Номер тикета: $ARGUMENTS
2. **Проверка дубля**: `orca worktree list`, `git branch -a | grep -i
   <номер>`, статус тикета в Linear. Дубль — остановиться, спросить.
3. **Модель воркера** — спросить пользователя пикером
   (AskUserQuestion), если не названа прямо.
4. **Создание воркспейса**: `orca worktree create --linear-issue <ID>
   --agent claude --setup skip --base-branch main`; сверить базу
   (`git log -1` vs main), скопировать `Configuration/Secrets.xcconfig`
   в воркспейс, если задача трогает секреты.
5. **Бриф** в `.claude/BRIEF.md` воркспейса (каркас — §2.1
   coordinator.md: скоуп, ЗАПРЕЩЕНО, «коммит не делай», проверки,
   формат доклада) + промпт запуска агента там же.
6. **Статусы**: тикет → In Progress, карточка → in-progress.
7. **Мониторинг**: фоновый `orca terminal wait --for tui-idle`
   (бэкграунд-команда) — запуск без мониторинга не завершён.
