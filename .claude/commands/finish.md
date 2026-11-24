# Сдача воркера

Как сдать работу (воркеру; чек-лист, детали —
`.claude/docs/process/worker.md`).

1. Номер тикета и путь отчёта: $ARGUMENTS
2. Временные файлы задачи убрать из воркспейса.
3. **Один** completion-комментарий в тикет через файл:
   `orca linear comment add <ID> --body-file <файл>` (суть первой,
   детали в `+++ ### Детали`; readback — `orca linear issue <ID>
   --comments --json`).
4. Тикет → In Review: `orca linear status set <ID> --to "In Review"`.
5. Карточка воркспейса → in-review (`orca worktree set …
   --workspace-status in-review`).
6. Доложить координатору в канал запуска дублем.
7. Коммит не делать — финальный коммит за координатором.
