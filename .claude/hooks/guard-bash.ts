import * as Os from 'node:os';
import * as Path from 'node:path';
import { ALLOW, type Decision, type HookInput, isWorkerWritable, runHook, workerRoot } from './lib';

/**
 * PreToolUse Bash: механические запреты вместо правил в тексте. Ловит
 * трейлер атрибуции до коммита (перекрывает напоминание харнесса, см.
 * .claude/docs/process/commits.md) и неправильную базу воркспейса
 * ( stalls при мерже — .claude/docs/process/workspaces.md). Воркеру
 * (сессия в orca-воркспейсе) сверх того — без push, orca кроме чтения и
 * rm вне своего воркспейса (LSDGM-55).
 */

const GIT_COMMIT = /\bgit\b[^\n;&|]*\bcommit\b/;
/** `git` с глобальными опциями до подкоманды (`git -C dir`, `git -c k=v`, `git --no-pager`). */
const GIT = String.raw`\bgit\s+(?:-[Cc]\s+\S+\s+|--?[\w-]+(?:=\S+)?\s+)*`;
/** Начало команды: начало строки или после разделителя/подстановки (не слово в тексте). */
const COMMAND_START = String.raw`(?:^|[;&|(\x60\n])\s*`;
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
  // Потеря незакоммиченного/спрятанного без следа (LSDGM-55).
  new RegExp(`${GIT}stash\\s+(drop|clear)\\b`),
  new RegExp(`${GIT}checkout\\b[^\\n;&|]*\\s\\.\\/?(?=\\s|$|[;&|])`),
  new RegExp(`${GIT}switch\\b[^\\n;&|]*\\s(-f|--force|--discard-changes)(?=\\s|$|[;&|])`),
  new RegExp(`${COMMAND_START}unlink(?=\\s|$)`),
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

// --- Только воркер (сессия в orca-воркспейсе): координатор пушит по слову
// владельца и убирает воркспейсы приёмкой, ему эти запреты не нужны.
const GIT_PUSH = new RegExp(`${GIT}push\\b`);
const ORCA_CALL = new RegExp(`${COMMAND_START}orca\\s+(\\S+)(?:\\s+(\\S+))?`, 'g');
/** orca, доступные воркеру: только чтение тикета и своего воркспейса. */
const ORCA_WORKER_READS = new Set(['linear issue', 'linear list', 'linear search', 'worktree current', 'worktree list', 'worktree show']);
/** Обёртки, чей аргумент — сама команда (как стрипает Claude Code). */
const WRAPPERS = new Set(['sudo', 'command', 'builtin', 'nohup', 'time', 'nice', 'noglob', 'env', 'xargs']);
const RM_CALL = new RegExp(`${COMMAND_START}(?:(?:\\w+=\\S*|${[...WRAPPERS].join('|')})\\s+)*(?:\\S*/)?rm(?=\\s|$)`);
const SEGMENT_SPLIT = /&&|\|\||[;&|\n()`]|\$\(/;

/** Аргумент пути: кавычки срезаны, `~` — домашний каталог; с `$`/подстановкой — не разрешим. */
function resolveArg(dir: string, arg: string): string | undefined {
  const word = arg.replace(/['"]/g, '');
  if (/[$`]/.test(word)) {
    return undefined;
  }
  if (word === '~' || word.startsWith('~/')) {
    return Path.join(Os.homedir(), word.slice(1));
  }
  return Path.resolve(dir, word);
}

/**
 * Цели `rm` вне зоны записи воркера (свой воркспейс, /tmp, derived data).
 * Разбор грубый: сегменты по разделителям, `cd` сдвигает базу относительных
 * путей; неразрешимые цели (`$VAR`, `xargs rm`) считаются внешними.
 */
export function rmTargetsOutside(command: string, cwd: string, root: string): string[] {
  let dir = cwd;
  const outside: string[] = [];
  for (const segment of command.split(SEGMENT_SPLIT)) {
    const words = segment.trim().split(/\s+/).filter(Boolean);
    let i = 0;
    let viaXargs = false;
    while (i < words.length && (/^\w+=/.test(words[i] ?? '') || WRAPPERS.has(words[i] ?? ''))) {
      viaXargs ||= words[i] === 'xargs';
      i++;
    }
    const [name, ...args] = words.slice(i);
    if (name === 'cd') {
      dir = resolveArg(dir, args[0] ?? '~') ?? dir;
      continue;
    }
    if (name === undefined || Path.basename(name) !== 'rm') {
      continue;
    }
    if (viaXargs) {
      outside.push('<xargs>');
    }
    for (const arg of args.filter((a) => !a.startsWith('-'))) {
      const path = resolveArg(dir, arg);
      if (path === undefined || !isWorkerWritable(path, root)) {
        outside.push(arg);
      }
    }
  }
  return outside;
}

/** Запреты воркера; undefined — команда воркерских правил не касается. */
export function decideWorkerBash(command: string, cwd: string, root: string): Decision | undefined {
  if (GIT_PUSH.test(command)) {
    return { kind: 'deny', reason: 'git push воркеру запрещён: пуш делает координатор по слову владельца. Коммить в свою ветку.' };
  }
  for (const match of command.matchAll(ORCA_CALL)) {
    const sub = `${match[1]} ${match[2] ?? ''}`.trim();
    if (!ORCA_WORKER_READS.has(sub)) {
      return {
        kind: 'deny',
        reason:
          `orca ${sub} воркеру запрещён: доступно только чтение (${[...ORCA_WORKER_READS].map((s) => `orca ${s}`).join(', ')}). ` +
          'Статус и доклад — через bun .claude/scripts/agent/finish.ts; воркспейс и сессии — шаги координатора.',
      };
    }
  }
  if (RM_CALL.test(command)) {
    const outside = rmTargetsOutside(command, cwd, root);
    if (outside.length > 0) {
      return {
        kind: 'deny',
        reason: `rm вне своего воркспейса (${root}), /tmp и derived data запрещён воркеру: ${outside.join(', ')}.`,
      };
    }
  }
  return undefined;
}

/** Нужен ли разбор воркерских правил (дешёвый фильтр до git-вызова за корнем). */
const ORCA_ANY = new RegExp(ORCA_CALL.source);
const touchesWorkerRules = (command: string): boolean =>
  GIT_PUSH.test(command) || ORCA_ANY.test(command) || RM_CALL.test(command);

export function decideBash(
  input: HookInput,
  resolveWorkerRoot: (input: HookInput) => string | undefined = workerRoot,
): Decision {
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
  if (touchesWorkerRules(command)) {
    const root = resolveWorkerRoot(input);
    const denied = root === undefined ? undefined : decideWorkerBash(command, input.cwd ?? root, root);
    if (denied) {
      return denied;
    }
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
