import { runCapture } from './exec';
import { fetchIssue, stateClass } from './linear';
import { byIssue, gitBranches, listWorktrees } from './worktree';

/**
 * Проверка дублей перед запуском воркера (coordinator.md §2.4): воркспейсы
 * всех хостов, ветки, статус тикета. Нашёлся дубль — запуск отказывается,
 * решение о чужом воркспейсе у владельца.
 */

export interface DuplicateFinding {
  kind: 'worktree' | 'branch' | 'ticket-state';
  detail: string;
}

export async function findDuplicates(issue: string): Promise<DuplicateFinding[]> {
  const findings: DuplicateFinding[] = [];
  for (const w of byIssue(await listWorktrees(), issue)) {
    findings.push({
      kind: 'worktree',
      detail: `воркспейс ${w.displayName} (${w.path}, статус карточки ${w.workspaceStatus}, linear-issue=${w.linkedLinearIssue ?? '—'})`,
    });
  }
  for (const branch of gitBranches(issue)) {
    findings.push({ kind: 'branch', detail: `ветка ${branch}` });
  }
  const ticket = await fetchIssue(issue);
  const cls = stateClass(ticket.state);
  if (cls === 'started') {
    findings.push({ kind: 'ticket-state', detail: `тикет в состоянии «${ticket.state.name}» (started)` });
  } else if (cls === 'completed') {
    findings.push({ kind: 'ticket-state', detail: 'тикет уже Done' });
  } else if (cls === 'canceled') {
    findings.push({ kind: 'ticket-state', detail: 'тикет отменён' });
  }
  return findings;
}

const AI_MENTION = /co-authored-by|generated with|\bclaude\b/i;
const SUBJECT = /^[a-z]+(\([^)]+\))?: \S/;

/** Коммиты диапазона: формат темы (≤100) и отсутствие ИИ-трейлеров (commits.md). */
export function checkCommitShallow(range: string, cwd?: string): { ok: boolean; problems: string[] } {
  const out = runCapture(['git', 'log', range, '--format=%B%n--8<--'], cwd);
  if (out.code !== 0) {
    return { ok: false, problems: [`git log не отработал: ${out.stderr}`] };
  }
  const problems: string[] = [];
  for (const message of out.stdout.split('\n--8<--\n').filter((m) => m.trim().length > 0)) {
    const subject = message.split('\n')[0];
    const errors: string[] = [];
    if (!SUBJECT.test(subject)) errors.push('тема не по формату «тип(скоуп): действие»');
    if (subject.length > 100) errors.push('тема длиннее 100 символов');
    if (AI_MENTION.test(message)) errors.push('упоминание ИИ/трейлер атрибуции запрещены');
    if (errors.length > 0) problems.push(`${subject}: ${errors.join('; ')}`);
  }
  return { ok: problems.length === 0, problems };
}
