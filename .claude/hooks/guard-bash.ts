import { ALLOW, type Decision, type HookInput, runHook } from './lib';

/**
 * PreToolUse Bash: механические запреты вместо правил в тексте. Ловит
 * трейлер атрибуции до коммита (перекрывает напоминание харнесса, см.
 * .claude/docs/process/commits.md) и неправильную базу воркспейса
 * ( stalls при мерже — .claude/docs/process/workspaces.md).
 */

const GIT_COMMIT = /\bgit\b[^\n;&|]*\bcommit\b/;
/** Деструктивные команды поверх хранилищ и системных данных: необратимы и
 * не относятся к задачам репо — всегда спрашивать владельца явно. */
const DESTRUCTIVE_STORES = [
  // Хранилища секретов и их списки (инцидент 2026-12-05: xargs delete-keychain снёс login).
  /\bsecurity\s+(delete-keychain|import|create-keychain)\b/,
  /\bsecurity\s+list-keychains\b[^\n;&|]*\bxargs\b/,
  /\bxargs\b[^\n;&|]*\bsecurity\b/,
  /\bsecurity\s+\S+\s+\S*\bxargs\b/,
  // Файловое удаление без корзины: rm с флагами рекурсии/силы и find -delete.
  /\brm\s+(-[a-zA-Z]*[rf][a-zA-Z]*\s)+/,
  /\brm\s+-[a-zA-Z]*f[a-zA-Z]*[a-zA-Z]*\s+-[a-zA-Z]*[rf]/,
  /\bfind\b[^\n;&|]*\s-delete\b/,
  /\bshred\b|\bsrm\b/,
  // Ключницы/удаление профилей и сертификатов мимо явного запроса.
  /\bdiskutil\s+erase\b/,
  /\btmutil\s+delete\b/,
  // Необратимые git-операции над чужим состоянием (инцидент 2026-12-05:
  // принятый коммит LSDGM-51 отмотан reset --hard без вопроса).
  /\bgit\s+(-\S+\s+)*reset\s+--hard\b/,
  /\bgit\s+(-\S+\s+)*checkout\s+--\s/,
  /\bgit\s+restore\b/,
  /\bgit\s+(-\S+\s+)*clean\s+-[a-zA-Z]*[fd]/,
  /\bgit\s+(-\S+\s+)*(branch|tag)\s+(-[a-zA-Z]*[Df]|-[a-zA-Z]*[Df][a-zA-Z]*)\s/,
  /\bgit\s+push\b[^\n;&|]*(--force\b|--delete\b|:refs\/)/,
];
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
  // Деструктив к хранилищам/файлам — deny всегда (обход: только сам
  // владелец; агента не выручает и GITMOBILE_HOOKS=off для deny нет).
  if (DESTRUCTIVE_STORES.some((re) => re.test(command))) {
    return {
      kind: 'deny',
      reason:
        'Деструктивная операция над хранилищем/файлами (keychain, rm -rf, find -delete, …) запрещена хуком: необратима и вне скоупа агентских задач. ' +
        'Исполнить может только сам владелец руками в своём терминале.',
    };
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
