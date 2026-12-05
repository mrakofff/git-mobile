import * as ChildProcess from 'node:child_process';
import * as Fs from 'node:fs';
import * as Os from 'node:os';
import * as Path from 'node:path';

/**
 * Общая часть hooks harness'а Claude Code (перенос из platform): разбор входа
 * PreToolUse, выключатель, решения deny/warn. Решения — чистые функции от
 * входа, чтобы проверка шла на фикстурах без запуска claude.
 */

export interface HookInput {
  cwd?: string;
  tool_name?: string;
  tool_input?: Record<string, unknown>;
}

export type Decision = { kind: 'allow' } | { kind: 'deny'; reason: string } | { kind: 'warn'; message: string };

export const ALLOW: Decision = { kind: 'allow' };

/** Выключатель владельца: GITMOBILE_HOOKS=off (в env). */
export function hooksDisabled(env: Record<string, string | undefined> = process.env): boolean {
  const value = env.GITMOBILE_HOOKS?.trim().toLowerCase();
  return value === 'off' || value === '0' || value === 'false';
}

export function emit(decision: Decision): void {
  if (decision.kind === 'deny') {
    process.stdout.write(
      JSON.stringify({
        hookSpecificOutput: {
          hookEventName: 'PreToolUse',
          permissionDecision: 'deny',
          permissionDecisionReason: decision.reason,
        },
      }),
    );
  } else if (decision.kind === 'warn') {
    process.stdout.write(
      JSON.stringify({
        hookSpecificOutput: { hookEventName: 'PreToolUse', additionalContext: decision.message },
      }),
    );
  }
}

/** Точка входа hook-скрипта: stdin → решение → stdout. Сбой hook'а не блокирует работу. */
export async function runHook(decide: (input: HookInput) => Decision): Promise<void> {
  if (hooksDisabled()) {
    return;
  }
  let input: HookInput;
  try {
    input = JSON.parse(await Bun.stdin.text()) as HookInput;
  } catch {
    return;
  }
  emit(decide(input));
}

/** Ближайший существующий предок пути (сам путь, если есть); undefined — до корня ничего. */
function existingAncestor(path: string): string | undefined {
  let dir = Path.resolve(path);
  while (!Fs.existsSync(dir)) {
    const parent = Path.dirname(dir);
    if (parent === dir) {
      return undefined;
    }
    dir = parent;
  }
  return dir;
}

/** Корень рабочей копии и признак main-дерева (git-dir == common-dir; у
 * воркспейса git-dir лежит в `.git/worktrees/<имя>`). Вне репозитория — undefined. */
function repoRoot(path: string): { toplevel: string; isMain: boolean } | undefined {
  let dir = existingAncestor(path);
  if (dir === undefined) {
    return undefined;
  }
  if (!Fs.statSync(dir).isDirectory()) {
    dir = Path.dirname(dir);
  }
  const out = ChildProcess.spawnSync('git', ['rev-parse', '--show-toplevel', '--absolute-git-dir', '--git-common-dir'], {
    cwd: dir,
    encoding: 'utf8',
  });
  if (out.error || out.status !== 0) {
    return undefined;
  }
  const [toplevel, gitDir, commonDir] = (out.stdout ?? '').trim().split('\n');
  if (!toplevel || !gitDir || !commonDir) {
    return undefined;
  }
  // --git-common-dir бывает относительным от cwd git (dir), а не от process.cwd хука.
  return { toplevel, isMain: Path.resolve(gitDir) === Path.resolve(dir, commonDir) };
}

/** Корень main-дерева, если путь в нём; путь вне репозитория main-деревом не считается. */
export function mainTreeRoot(path: string): string | undefined {
  const repo = repoRoot(path);
  return repo?.isMain ? repo.toplevel : undefined;
}

/** Корень orca-воркспейса (linked worktree), если путь в нём. */
export function worktreeRoot(path: string): string | undefined {
  const repo = repoRoot(path);
  return repo && !repo.isMain ? repo.toplevel : undefined;
}

/**
 * Корень сессии воркера: воркспейс, где стартовала сессия. Берётся из
 * CLAUDE_PROJECT_DIR (не меняется от `cd` в Bash), запасной — cwd входа.
 * undefined — сессия не воркерская (main-дерево или вне репозитория).
 */
export function workerRoot(
  input: HookInput,
  resolve: (path: string) => string | undefined = worktreeRoot,
  projectDir: string | undefined = process.env.CLAUDE_PROJECT_DIR,
): string | undefined {
  const start = projectDir || input.cwd;
  return start ? resolve(start) : undefined;
}

/** Путь с раскрытыми симлинками существующей части (/tmp → /private/tmp на macOS). */
export function canonicalPath(path: string): string {
  const absolute = Path.resolve(path);
  const existing = existingAncestor(absolute);
  if (existing === undefined) {
    return absolute;
  }
  return Path.join(Fs.realpathSync(existing), Path.relative(existing, absolute));
}

export function isInside(path: string, root: string): boolean {
  const rel = Path.relative(root, path);
  return rel === '' || (!rel.startsWith('..') && !Path.isAbsolute(rel));
}

/** Derived data сборок (`~/orca/glab-ios-derived*`, см. .claude/scripts/test.ts). */
const DERIVED_DATA = /^glab-ios-derived[^/]*$/;

/**
 * Куда воркеру можно писать: свой воркспейс, /tmp и derived data. Пути
 * сравниваются после раскрытия симлинков — и цель, и корни.
 */
export function isWorkerWritable(path: string, root: string, home: string = Os.homedir()): boolean {
  const target = canonicalPath(path);
  if (isInside(target, canonicalPath(root)) || isInside(target, canonicalPath('/tmp'))) {
    return true;
  }
  const orcaDir = canonicalPath(Path.join(home, 'orca'));
  const [first] = Path.relative(orcaDir, target).split(Path.sep);
  return isInside(target, orcaDir) && DERIVED_DATA.test(first ?? '');
}
