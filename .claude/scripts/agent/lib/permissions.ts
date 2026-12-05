import * as Fs from 'node:fs';
import * as Path from 'node:path';
import { runCapture } from './exec';

/**
 * Строгий профиль разрешений воркера (LSDGM-55): `.claude/settings.local.json`
 * в воркспейсе, режим dontAsk — всё, что не разрешено, отклоняется без
 * запроса.
 *
 * Почему так (docs Claude Code, 2.1.326):
 * - в worktree local-файл читается и из корня main-чекаута, и из стартовой
 *   директории; правила обоих мержатся, скаляры (defaultMode) — от main.
 *   В main-дереве local-файла нет и быть не должно (`claude doctor` в
 *   воркспейсе покажет, что читается);
 * - defaultMode dontAsk из local-файла применяется (auto/bypassPermissions —
 *   нет); orca agent launch флага режима не передаёт;
 * - allow из общего .claude/settings.json (`orca *`, `git worktree remove *`,
 *   `bun .claude/scripts/agent/*` …) мержатся в профиль — их перекрывают deny
 *   здесь и guard-bash (orca кроме чтения, push, rm вне воркспейса);
 * - запись в `.claude/**` в dontAsk запрещает сам Claude Code (protected
 *   paths), allow не помогает: тикеты по `.claude/**` — только --bypass.
 */

export const WORKER_SETTINGS = {
  permissions: {
    defaultMode: 'dontAsk',
    allow: [
      // Правка — в своём воркспейсе (`/` = корень сессии) и /tmp (отчёт, логи).
      'Edit(/**)',
      'Edit(//tmp/**)',
      'Edit(//private/tmp/**)',
      'Read(//tmp/**)',
      'Read(//private/tmp/**)',
      'Read(~/orca/glab-ios-derived*/**)',
      'Bash(git status *)',
      'Bash(git diff *)',
      'Bash(git log *)',
      'Bash(git show *)',
      'Bash(git add *)',
      'Bash(git commit *)',
      'Bash(bun .claude/scripts/test.ts *)',
      'Bash(bun .claude/scripts/agent/finish.ts *)',
      'Bash(xcodebuild *)',
      'Bash(xcrun simctl *)',
      'Bash(npm test *)',
      'Bash(npx tsc *)',
      'Bash(ruby -c *)',
      // Пути rm ограничивает guard-bash (воркспейс, /tmp, derived data).
      'Bash(rm *)',
      'WebFetch(domain:docs.gitlab.com)',
    ],
    deny: [
      'Read(~/.appstoreconnect/**)',
      'Read(~/.ssh/**)',
      'Read(~/Library/Keychains/**)',
      'Read(/Configuration/Secrets.xcconfig)',
      // Перекрытие allow из общего .claude/settings.json (lists merge).
      'Bash(git push *)',
      'Bash(git merge *)',
      'Bash(git worktree *)',
      'Bash(git branch -d *)',
      'Bash(git branch -D *)',
      'Bash(bun .claude/scripts/agent/start.ts *)',
      'Bash(bun .claude/scripts/agent/accept.ts *)',
      'Bash(xcrun simctl delete *)',
      'Bash(xcrun simctl erase *)',
    ],
  },
};

export const WORKER_SETTINGS_PATH = '.claude/settings.local.json';

/**
 * Пишет профиль в воркспейс. Файл не должен попасть в коммит: Claude Code
 * держит его в глобальном excludes, но на чужой машине его может не быть —
 * тогда дописываем в info/exclude репозитория (общий для всех воркспейсов).
 */
export function writeWorkerSettings(worktreePath: string): string {
  const path = Path.join(worktreePath, WORKER_SETTINGS_PATH);
  Fs.mkdirSync(Path.dirname(path), { recursive: true });
  Fs.writeFileSync(path, `${JSON.stringify(WORKER_SETTINGS, null, 2)}\n`);
  if (runCapture(['git', 'check-ignore', '-q', WORKER_SETTINGS_PATH], worktreePath).code !== 0) {
    const commonDir = runCapture(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], worktreePath).stdout.trim();
    Fs.appendFileSync(Path.join(commonDir, 'info', 'exclude'), `\n${WORKER_SETTINGS_PATH}\n`);
  }
  return path;
}

/** Строки скоупа про `.claude/**`: в dontAsk их правка отклоняется (protected paths). */
export function protectedScopeLines(scope: string[]): string[] {
  return scope.filter((line) => line.includes('.claude/'));
}
