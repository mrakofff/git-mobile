import { ALLOW, type Decision, type HookInput, runHook } from './lib';

/**
 * PreToolUse Bash: механические запреты вместо правил в тексте. Ловит
 * трейлер атрибуции до коммита (перекрывает напоминание харнесса, см.
 * .claude/docs/process/commits.md) и неправильную базу воркспейса
 * ( stalls при мерже — .claude/docs/process/workspaces.md).
 */

const GIT_COMMIT = /\bgit\b[^\n;&|]*\bcommit\b/;
const ORCA_WORKTREE_CREATE = /\borca\s+worktree\s+create\b/;
const BASE_BRANCH_MAIN = /--base-branch(?:\s+|=)['"]?main['"]?(?=\s|$)/;
const XCODEBUILD_TEST = /\bxcodebuild\b[^\n;&|]*\btest\b([^\n;&|]*)/;
const REDIRECT = />|\|\s*tee\b/;
// Флаги xcodebuild, принимающие значение — следующий токен не путь теста.
const VALUE_FLAGS = new Set([
  '-destination',
  '-scheme',
  '-project',
  '-workspace',
  '-derivedDataPath',
  '-resultBundlePath',
  '-xctestrun',
  '-parallel-testing-worker-count',
  '-maximum-concurrent-test-simulator-destinations',
  '-test-timeout',
]);
// Фильтры тестов: с ними прогон точечный, не полный.
const FILTER_FLAGS = ['-only-testing', '-skip-testing', '-test-name-pattern'];

/** `xcodebuild … test` без -only-testing/-skip-testing — полный прогон репо. */
export function isFullXcodebuildTest(command: string): boolean {
  const match = XCODEBUILD_TEST.exec(command);
  if (!match) {
    return false;
  }
  const tokens = (match[1] ?? '').trim().split(/\s+/).filter(Boolean);
  for (let i = 0; i < tokens.length; i++) {
    const token = tokens[i] ?? '';
    if (FILTER_FLAGS.some((flag) => token.startsWith(flag))) {
      return false;
    }
    if (token.startsWith('-')) {
      if (VALUE_FLAGS.has(token)) {
        i++;
      }
      continue;
    }
    return false;
  }
  return true;
}

export function decideBash(input: HookInput): Decision {
  const command = input.tool_input?.command;
  if (typeof command !== 'string') {
    return ALLOW;
  }
  if (GIT_COMMIT.test(command) && /co-authored-by/i.test(command)) {
    return {
      kind: 'deny',
      reason:
        'Коммит с трейлером Co-Authored-By запрещён (process/commits.md): убери трейлер и любые атрибуционные строки из сообщения. ' +
        'Ручная работа владельца: GITMOBILE_HOOKS=off.',
    };
  }
  if (ORCA_WORKTREE_CREATE.test(command) && !BASE_BRANCH_MAIN.test(command)) {
    return {
      kind: 'deny',
      reason:
        'orca worktree create без --base-branch main запрещён: без флага база — устаревший origin/main, мерж упирается в конфликты. ' +
        'Добавь --base-branch main (или используй /start).',
    };
  }
  if (isFullXcodebuildTest(command) && !REDIRECT.test(command)) {
    return {
      kind: 'warn',
      message:
        'Полный xcodebuild test без перенаправления в лог: вывод засорит контекст (тысячи строк xctest). ' +
        'Гони в лог (xcodebuild … test > /tmp/xcodebuild-<suffix>.log 2>&1, в чат — только итог;' +
        ' tail -n 20) либо точечные -only-testing:<Suite> сывиты. Полный прогон — один раз на задачу.',
    };
  }
  return ALLOW;
}

if (import.meta.main) {
  await runHook(decideBash);
}
