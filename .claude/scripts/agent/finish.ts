import * as Fs from 'node:fs';
import * as Os from 'node:os';
import * as Path from 'node:path';
import { orcaRun } from './lib/exec';
import { fetchComments, ownComment } from './lib/linear';
import { currentWorktree, parseTicketKey } from './lib/worktree';

/**
 * Сдача воркера одной командой:
 * completion-комментарий в тикет через файл (апостроф в --body рвёт строку,
 * прецедент 2026-10-10) → readback сохранённого (обрезанный комментарий —
 * провал сдачи) → статус In Review → карточка in-review → доклад координатору.
 * Тикет в Done не ставится — Done после ревью ставит координатор.
 *
 *   bun .claude/scripts/agent/finish.ts LSDGM-N <отчёт.md> [--dry-run]
 *
 * Адрес координатора: @worktree:<repoId>::<путь> из parentWorktreeId
 * карточки текущего воркспейса; env GITMOBILE_PARENT_WORKTREE переопределяет.
 */

interface FinishOptions {
  issue: string;
  reportPath: string;
  dryRun: boolean;
}

function parseArgs(argv: string[]): FinishOptions {
  const opts: FinishOptions = { issue: '', reportPath: '', dryRun: false };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--dry-run') {
      opts.dryRun = true;
    } else if (arg === '--help' || arg === '-h') {
      printUsage();
      process.exit(0);
    } else if (!arg.startsWith('-') && opts.issue === '') {
      opts.issue = arg;
    } else if (!arg.startsWith('-') && opts.reportPath === '') {
      opts.reportPath = arg;
    } else {
      console.error(`finish: неизвестный аргумент ${arg}`);
      printUsage();
      process.exit(2);
    }
  }
  const issue = parseTicketKey(opts.issue);
  if (issue === null || opts.reportPath === '') {
    printUsage();
    process.exit(2);
  }
  opts.issue = issue;
  return opts;
}

function printUsage(): void {
  console.log('Использование: bun .claude/scripts/agent/finish.ts <LSDGM-N> <отчёт.md> [--dry-run]');
}

async function main(): Promise<void> {
  const opts = parseArgs(process.argv.slice(2));
  const { issue } = opts;
  let report: string;
  try {
    report = Fs.readFileSync(opts.reportPath, 'utf8');
  } catch (error) {
    console.error(`finish: отчёт ${opts.reportPath} не читается: ${(error as Error).message}`);
    process.exit(1);
  }
  if (report.trim().length === 0) {
    console.error(`finish: отчёт ${opts.reportPath} пуст`);
    process.exit(1);
  }

  // Readback ДО отправки: файл отчёта мог перезатереться (инцидент 2026-10-28).
  // Контрольная копия — в уникальном mkdtemp-каталоге (общий /tmp между сессиями перезатирают).
  const marker = `<!-- finish ${issue} ${new Date().toISOString()} -->\n`;
  const body = `${marker}${report}`;
  const tmpDir = Fs.mkdtempSync(Path.join(Os.tmpdir(), 'gitmobile-finish-'));
  const tmpPath = Path.join(tmpDir, `${issue.toLowerCase()}-report.md`);
  Fs.writeFileSync(tmpPath, body);
  const written = Fs.readFileSync(tmpPath, 'utf8');
  if (written !== body) {
    console.error(`finish: контрольная перезапись ${tmpPath} не совпала — файл кем-то тронут, сдача отменена`);
    process.exit(1);
  }

  const worktree = await currentWorktree();
  const subject = `${issue}: готов к ревью`;

  if (opts.dryRun) {
    console.log(`[dry-run] Шаги сдачи ${issue} (отчёт ${opts.reportPath}, ${report.length} символов):`);
    console.log(`  [dry-run] orca linear comment add ${issue} --body-file <tmp>   # тело: ${body.length} символов`);
    console.log(
      `  [dry-run] # readback: orca linear issue ${issue} --comments --json → свой комментарий по маркеру = отправленному`,
    );
    console.log(`  [dry-run] orca linear status set ${issue} --to In Review`);
    console.log(
      `  [dry-run] orca worktree set --worktree current --workspace-status in-review --comment "готов к ревью"`,
    );
    console.log(
      `  [dry-run] orca orchestration send --to ${resolveParentTarget(worktree)} --subject "${subject}" --body <тело, ${body.length} символов>`,
    );
    console.log('\nТело комментария:\n');
    console.log(body);
    process.exit(0);
  }

  // 1. Комментарий — только через файл.
  const comment = await orcaRun({ dryRun: false }, ['linear', 'comment', 'add', issue, '--body-file', tmpPath]);
  if (comment !== 0) {
    console.error('finish: comment add упал');
    process.exit(1);
  }

  // 2. Readback: свой комментарий (по маркеру запуска) обязан совпасть с отправленным (не короче).
  const saved = ownComment(await fetchComments(issue), marker.trim());
  if (!saved) {
    console.error(
      `finish: свой комментарий с маркером ${marker.trim()} не найден — проверь orca linear issue --comments`,
    );
    process.exit(1);
  }
  if (saved.body.length < body.length) {
    console.error(
      `finish: комментарий сохранился обрезанным (${saved.body.length} из ${body.length} символов) — ретрай вручную: ` +
        `orca linear comment add ${issue} --body-file ${tmpPath}`,
    );
    process.exit(1);
  }
  console.log(`Комментарий сохранён (${saved.body.length} символов), readback совпал.`);

  // 3. Статусы.
  orcaRun({ dryRun: false }, ['linear', 'status', 'set', issue, '--to', 'In Review']);
  if (worktree) {
    orcaRun({ dryRun: false }, [
      'worktree',
      'set',
      '--worktree',
      `id:${worktree.id}`,
      '--workspace-status',
      'in-review',
      '--comment',
      'готов к ревью',
    ]);
  }

  // 4. Доклад координатору — дубль нотификации (не только текст в сессии).
  //    orchestration send не принимает --body-file (квирка только linear
  //    comment add); тело через --body. spawnSync передаёт аргументы напрямую,
  //    без shell — апострофы безопасны (ломаются только в shell-строке).
  const to = resolveParentTarget(worktree);
  if (to.endsWith('UNKNOWN_PARENT')) {
    console.log('Родительский воркспейс неизвестен — доклад координатору не отправлен (источник правды — комментарий тикета).');
    console.log('Сдача завершена: жди ревью координатора; тикет в Done не ставить.');
    Fs.unlinkSync(tmpPath);
    return;
  }
  const send = orcaRun({ dryRun: false }, [
    'orchestration',
    'send',
    '--to',
    to,
    '--type',
    'status',
    '--subject',
    subject,
    '--body',
    body,
  ]);
  if (send !== 0) {
    console.error(`finish: orchestration send не прошёл (${to}) — комментарий в тикете сохранён, координатор найдёт его там.`);
  }
  console.log(`Доклад отправлен: ${to}`);
  console.log('Сдача завершена: жди ревью координатора; тикет в Done не ставить.');
  Fs.unlinkSync(tmpPath);
}

/** Адрес родительского воркспейса: @worktree:<repoId>::<путь>. */
function resolveParentTarget(worktree: { parentWorktreeId: string | null } | null): string {
  if (process.env.GITMOBILE_PARENT_WORKTREE) {
    return process.env.GITMOBILE_PARENT_WORKTREE;
  }
  // parentWorktreeId = "<repoId>::<path>" → @worktree:<repoId>::<path>.
  if (worktree?.parentWorktreeId) {
    return `@worktree:${worktree.parentWorktreeId}`;
  }
  return '@worktree:UNKNOWN_PARENT';
}

await main();
