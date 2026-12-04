import { orcaJson, runCapture } from './exec';

/**
 * orca-воркспейсы: чтение состояния для дубли-проверок и приёмки.
 * Селекторы — по квиркам CLI: селектор обязателен и принимает полный id
 * `id:<repoId>::<путь>` или branch:/path:; голые имена не резолвятся
 * (workspaces.md).
 */

export interface WorktreeEntry {
  id: string;
  path: string;
  branch: string;
  displayName: string;
  linkedLinearIssue: string | null;
  workspaceStatus: string;
  parentWorktreeId: string | null;
}

const TICKET_KEY = /^lsdgm-(\d+)$/i;

/** Канонический ключ `LSDGM-N` (регистр любой); иначе null. */
export function parseTicketKey(input: string): string | null {
  const match = TICKET_KEY.exec(input);
  return match ? `LSDGM-${match[1]}` : null;
}

/** Номер тикета из канонического ключа:  → 798. */
export function ticketNumber(key: string): string {
  return key.replace(/^LSDGM-/, '');
}

/** Имя тикета `lsdgm-N` в имени/ветке/пути; граница не даёт 3 совпасть с 33. */
export function issuePattern(key: string): RegExp {
  return new RegExp(`\\blsdgm-${ticketNumber(key)}(?!\\d)`, 'i');
}

export async function listWorktrees(): Promise<WorktreeEntry[]> {
  const result = await orcaJson<{ worktrees: WorktreeEntry[] }>(['worktree', 'list', '--json']);
  return result.worktrees ?? [];
}

/** Все воркспейсы, связанные с тикетом (linkedIssue/имя/ветка по `lsdgm-N`). */
export function byIssue(entries: WorktreeEntry[], issue: string): WorktreeEntry[] {
  const pattern = issuePattern(issue);
  return entries.filter(
    (w) => pattern.test(w.linkedLinearIssue ?? '') || pattern.test(w.path) || pattern.test(w.branch),
  );
}

export interface CreateCommand {
  issue: string;
  /** Тайтл вкладки воркспейса — ставится terminal rename'ом после create. */
  title: string;
}

/** Команда create от свежего main (--base-branch main обязателен: Orca не делает fetch).
 *  Без --agent и --prompt: агент стартует отдельным шагом ПОСЛЕ брифа —
 *  `create --agent` без промпта оставляет воркспейс без сессии (инцидент LSDGM-33). */
export function createCommand(opts: { issue: string; base?: string }): string[] {
  return [
    'worktree',
    'create',
    '--name',
    issueSlug(opts.issue),
    '--linear-issue',
    opts.issue,
    '--setup',
    'skip',
    '--base-branch',
    opts.base ?? 'main',
  ];
}

/** Команда сессии воркера. Режим — флагом: `permissions.defaultMode:
 *  bypassPermissions` из settings.json/settings.local.json Claude Code не
 *  применяет (сессия стартует в Manual), действует только флаг. */
export function claudeWorkerCommand(opts: { model?: string }): string {
  const parts = ['claude', '--permission-mode', 'bypassPermissions'];
  if (opts.model) {
    parts.push('--model', `'${opts.model.replaceAll("'", `'\\''`)}'`);
  }
  return parts.join(' ');
}

/** Терминал воркера с запущенной в нём сессией (`terminal create --command`);
 *  промпт отправляется отдельно, когда TUI готов (terminalSendPromptCommand). */
export function terminalCreateCommand(opts: { worktreePath: string; title: string; command: string }): string[] {
  return [
    'terminal',
    'create',
    '--worktree',
    `path:${opts.worktreePath}`,
    '--title',
    opts.title,
    '--command',
    opts.command,
    '--json',
  ];
}

export function terminalSendPromptCommand(opts: { handle: string; prompt: string }): string[] {
  return [
    'terminal',
    'send',
    '--terminal',
    opts.handle,
    '--text',
    opts.prompt,
    '--enter',
    '--wait-submit',
    '10',
    '--json',
  ];
}

export type LaunchSurfaceKind = 'chat' | 'terminal';

/** Запасной путь `--surface chat`: `agent launch` режим разрешений
 *  не принимает, а chat-поверхность его не применяет — воркер стартует в
 *  дефолтном режиме Orca. Фул-доступ даёт только терминальный путь
 *  (claudeWorkerCommand). Поверхность ответа разбирает launchSurface(). */
export function agentLaunchCommand(opts: {
  worktreePath: string;
  model?: string;
  prompt: string;
  surface?: LaunchSurfaceKind;
}): string[] {
  const cmd = [
    'agent',
    'launch',
    '--agent',
    'claude',
    '--worktree',
    `path:${opts.worktreePath}`,
    '--surface',
    opts.surface ?? 'terminal',
    '--prompt',
    opts.prompt,
  ];
  if (opts.model) {
    cmd.push('--model', opts.model);
  }
  return cmd;
}

/** Разбор `--json`-ответа agent launch: свежие хосты кладут outcome top-level,
 * старые — в result.launch.outcome; ещё более старые — голый agentTerminalHandle. */
export interface AgentLaunchResult {
  outcome?: { kind?: string; handle?: string };
  launch?: { outcome?: { kind?: string; handle?: string }; receipt?: { detail?: string } };
  /** Ещё более старые хосты: хендл терминального агента без result.launch. */
  agentTerminalHandle?: string;
}

/** Поверхность запуска: для chat terminal-операции (rename/wait) недоступны. */
export function launchSurface(result: AgentLaunchResult): {
  kind: 'chat' | 'terminal' | 'unknown';
  handle?: string;
  detail?: string;
} {
  const outcome = result.outcome ?? result.launch?.outcome;
  const kind = (outcome?.kind ?? '').toLowerCase();
  const handle = outcome?.handle ?? result.agentTerminalHandle;
  const detail = result.launch?.receipt?.detail;
  if (kind.includes('chat')) {
    return { kind: 'chat', handle, detail };
  }
  if (kind.includes('terminal') || (kind === '' && handle !== undefined)) {
    return { kind: 'terminal', handle, detail };
  }
  return { kind: 'unknown', handle, detail };
}

export function issueSlug(issue: string): string {
  return `lsdgm-${ticketNumber(issue)}-work`;
}

/** Воркспейс текущей директории (для finish/accept). */
export async function currentWorktree(): Promise<WorktreeEntry | null> {
  const result = await orcaJson<{ worktree: WorktreeEntry | null }>(['worktree', 'current', '--json']);
  return result.worktree;
}

/** Хендлы живых терминалов воркспейса. */
export async function terminalHandles(worktreePath: string): Promise<{ handle: string; title: string }[]> {
  const result = await orcaJson<{ terminals: { handle: string; title: string }[] }>([
    'terminal',
    'list',
    '--worktree',
    `path:${worktreePath}`,
    '--json',
  ]);
  return (result.terminals ?? []).map((t) => ({ handle: t.handle, title: t.title }));
}

/** Локальные ветки (включая remote) тикета по `lsdgm-N`. */
export function gitBranches(issue: string, cwd?: string): string[] {
  const out = runCapture(['git', 'branch', '-a', '--format', '%(refname:short)'], cwd);
  if (out.code !== 0) {
    return [];
  }
  const pattern = issuePattern(issue);
  return out.stdout.split('\n').filter((b) => pattern.test(b));
}
