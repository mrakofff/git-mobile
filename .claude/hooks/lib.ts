import * as ChildProcess from 'node:child_process';
import * as Fs from 'node:fs';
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

/**
 * Main-дерево — рабочая копия, чей git-dir совпадает с common-dir (у воркспейса
 * git-dir лежит в `.git/worktrees/<имя>`). Путь вне репозитория main-деревом не считается.
 */
export function mainTreeRoot(path: string): string | undefined {
  let dir = Path.resolve(path);
  while (!Fs.existsSync(dir)) {
    const parent = Path.dirname(dir);
    if (parent === dir) {
      return undefined;
    }
    dir = parent;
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
  return Path.resolve(gitDir) === Path.resolve(dir, commonDir) ? toplevel : undefined;
}
