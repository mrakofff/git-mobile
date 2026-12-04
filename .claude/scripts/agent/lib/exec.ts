import * as ChildProcess from 'node:child_process';

/**
 * Исполнение внешних команд для agent-скриптов (перенос из platform).
 * Dry-run скриптов устроен так: факты собираются read-only вызовами, мутации
 * идут через run() — в dry-run он печатает команду и возвращает успех.
 */

export interface RunContext {
  /** true — команды печатаются и не исполняются (мутирующие шаги). */
  dryRun: boolean;
}

/** Прогон команды с наследованием stdio. Возвращает exit-код. */
export function runInherited(ctx: RunContext, cmd: string[], cwd?: string): number {
  if (ctx.dryRun) {
    printCommand(cmd, cwd);
    return 0;
  }
  const proc = ChildProcess.spawnSync(cmd[0], cmd.slice(1), { stdio: 'inherit', cwd });
  if (proc.error) {
    console.error(`agent: ${cmd[0]} не запустился: ${proc.error.message}`);
    return 1;
  }
  return proc.status ?? 1;
}

/** Команда с capture stdout/stderr. */
export function runCapture(cmd: string[], cwd?: string): { code: number; stdout: string; stderr: string } {
  const proc = ChildProcess.spawnSync(cmd[0], cmd.slice(1), {
    encoding: 'utf8',
    cwd,
  });
  return { code: proc.status ?? (proc.error ? 1 : 0), stdout: proc.stdout ?? '', stderr: proc.stderr ?? '' };
}

/** orca-команда, парсящая `--json`-ответ ({ ok, result, ... }). Бросает при ok: false. */
export function orcaJson<T>(cmd: string[]): T {
  const out = runCapture(['orca', ...cmd]);
  let parsed: { ok?: boolean; result?: T; error?: { code?: string; message?: string } };
  try {
    parsed = JSON.parse(out.stdout) as typeof parsed;
  } catch {
    throw new Error(`orca ${cmd.join(' ')}: не-JSON вывод (код ${out.code})\n${out.stderr || out.stdout}`);
  }
  if (out.code !== 0 || parsed.ok === false) {
    const message = parsed.error?.message ?? out.stderr ?? out.stdout;
    throw new Error(`orca ${cmd.join(' ')}: ${parsed.error?.code ?? `код ${out.code}`}: ${message}`);
  }
  return parsed.result as T;
}

/** orca-команда без ожидания JSON (send/rename/close и т.п.) с наследованием вывода. */
export function orcaRun(ctx: RunContext, cmd: string[]): number {
  return runInherited(ctx, ['orca', ...cmd]);
}

export function printCommand(cmd: string[], cwd?: string): void {
  const line = cmd.map((arg) => (/[\s"'$`]/.test(arg) ? `'${arg.replaceAll("'", `'\\''`)}'` : arg)).join(' ');
  console.log(`  [dry-run] ${cwd ? `cd ${cwd} && ` : ''}${line}`);
}
