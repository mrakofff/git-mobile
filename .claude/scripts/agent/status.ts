import { runCapture } from './lib/exec';
import { fetchComments, fetchIssue } from './lib/linear';
import { byIssue, listWorktrees, parseTicketKey } from './lib/worktree';

/**
 * Состояние воркера по первоисточникам, read-only: тикет, воркспейс, ящик.
 * ListAgents и имя сессии — не доказательство (имя меняется, idle — снимок).
 *
 *   bun .claude/scripts/agent/status.ts LSDGM-N
 */

async function main(): Promise<void> {
  const issue = parseTicketKey(process.argv[2] ?? '');
  if (issue === null) {
    console.log('Использование: bun .claude/scripts/agent/status.ts <LSDGM-N>');
    process.exit(2);
  }

  const ticket = await fetchIssue(issue);
  const comments = await fetchComments(issue);
  console.log(`${issue}: ${ticket.state.name}, комментариев: ${comments.length}`);
  const last = comments[comments.length - 1];
  if (last) {
    console.log(
      `  последний (${last.createdAt}): ${(last.body.split('\n').find((line) => line.trim() !== '' && !line.startsWith('<!--')) ?? '').slice(0, 120)}`,
    );
  }

  const worktrees = byIssue(await listWorktrees(), issue);
  if (worktrees.length === 0) {
    console.log('Воркспейсов нет.');
  }
  for (const w of worktrees) {
    console.log(`Воркспейс ${w.path} (${w.workspaceStatus})`);
    const status = runCapture(['git', 'status', '--short'], w.path).stdout.trim();
    console.log(status === '' ? '  дерево чистое' : `  изменения:\n${indent(status)}`);
    const commits = runCapture(['git', 'log', '--oneline', 'main..HEAD'], w.path).stdout.trim();
    console.log(commits === '' ? '  коммитов сверх main нет' : `  коммиты сверх main:\n${indent(commits)}`);
  }

  const inbox = runCapture(['orca', 'orchestration', 'check', '--all']).stdout.trim();
  console.log(`Ящик оркестрации: ${inbox === '' ? 'пусто' : inbox.split('\n')[0]}`);
}

function indent(text: string): string {
  return text
    .split('\n')
    .map((line) => `    ${line}`)
    .join('\n');
}

await main();
