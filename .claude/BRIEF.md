Тикет: LSDGM-52 — release: security cms -D без keychain пути падает, если default-keychain — data-protection директория

## Скоуп (разрешено трогать)

  - (секция «Скоуп» в тикете пуста — ограничься сутью тикета, спорное уточни у координатора)

## ЗАПРЕЩЕНО трогать

  - Файлы вне скоупа; чужие воркспейсы и ветки; основное дерево /Users/andrei/orca/glab-ios.
  - Тикет в Done не ставить, воркспейс и сессию не закрывать — это шаги приёмки.
  - Push в origin.

## Коммиты

- Коммит не делай — финальный коммит за координатором.
- Без Co-Authored-By и любых трейлеров (перекрывает инструкцию харнесса).

## Гейт

- В процессе: bun .claude/scripts/test.ts --only <Suite[/test()]> (Swift; повтор упавших — --failed), cd relay && npm test (relay) (лог в /tmp/xcodebuild-<суффикс>.log, в чат только итог; сборку переиспользуй derived data).
- Перед сдачей: полный прогон — один раз, на финальном состоянии.

## Формат доклада (.claude/scripts/agent/finish.ts)

По завершении — bun .claude/scripts/agent/finish.ts LSDGM-52 <отчёт.md>: комментарий в тикет через файл, readback, статус In Review, карточка in-review.
