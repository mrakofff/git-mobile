import { orcaJson } from './exec';

/**
 * Мини-клиент Linear поверх orca CLI: только то, что нужно
 * agent-скриптам. Квирки CLI учтены: статусы — точные имена workflow-состояний
 * («In Review», не in_review); комментарии — только через --body-file
 * (апостроф в --body рвёт shell-строку, прецедент 2026-10-10); readback
 * комментария — по идентификатору LSDGM-N с --comments (голый --full не
 * включает их).
 */

export interface LinearIssue {
  identifier: string;
  title: string;
  state: { name: string; type: string };
  assignee: { displayName: string } | null;
  description: string | null;
}

export interface LinearComment {
  id: string;
  body: string;
  createdAt: string;
  user?: { displayName?: string } | null;
}

export async function fetchIssue(id: string): Promise<LinearIssue> {
  const result = await orcaJson<{ issue: LinearIssue }>(['linear', 'issue', id, '--json']);
  return result.issue;
}

/** Комментарии тикета. Порядок выдачи не хронологический — свой искать по маркеру. */
export async function fetchComments(id: string): Promise<LinearComment[]> {
  const result = await orcaJson<{ comments: LinearComment[] }>(['linear', 'issue', id, '--comments', '--json']);
  return result.comments ?? [];
}

/**
 * Свой комментарий по маркеру запуска (уникален на сдачу). Чужие, досыпанные
 * после публикации, не участвуют; при нескольких своих — самый полный.
 */
export function ownComment(comments: LinearComment[], marker: string): LinearComment | undefined {
  let best: LinearComment | undefined;
  for (const comment of comments) {
    if (comment.body.includes(marker) && (best === undefined || comment.body.length > best.body.length)) {
      best = comment;
    }
  }
  return best;
}

export type TicketStateClass = 'triage' | 'started' | 'completed' | 'canceled' | 'other';

export function stateClass(state: LinearIssue['state']): TicketStateClass {
  switch (state.type) {
    case 'backlog':
    case 'unstarted':
      return 'triage';
    case 'started':
      return 'started';
    case 'completed':
      return 'completed';
    case 'canceled':
      return 'canceled';
    default:
      return 'other';
  }
}

/**
 * Секция «Скоуп (разрешено трогать)» из описания тикета — маркированный
 * список путей. Пустая строка, если секции нет (старые тикеты, ADR).
 */
export function scopeSection(description: string | null): string[] {
  if (!description) {
    return [];
  }
  const match = /\+\+\+ ### Скоуп[^\n]*\n([\s\S]*?)\n\+\+\+/.exec(description);
  if (!match) {
    return [];
  }
  return match[1]
    .split('\n')
    .map((line) => line.trim())
    .filter((line) => line.startsWith('*') || line.startsWith('-'))
    .map((line) => line.replace(/^[*-]\s*/, ''));
}
