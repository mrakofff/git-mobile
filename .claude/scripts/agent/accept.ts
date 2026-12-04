import * as ChildProcess from 'node:child_process';
import { orcaRun, runInherited, printCommand } from './lib/exec';
import { checkCommitShallow } from './lib/duplicates';
import { fetchIssue } from './lib/linear';
import { issuePattern, listWorktrees, parseTicketKey, terminalHandles } from './lib/worktree';

/**
 * Приёмка воркспейса координатором одной командой (перенос из platform;
 * coordinator.md §3). До мержа: тикет In Review, main-дерево чистое, дерево
 * воркспейса чистое, нет живых терминалов, коммиты по конвенции без ИИ-трейлеров.
 * Дальше: rebase + ff-мерж в main без merge-коммитов → гейт main-дерева по
 * диффу мержа (relay: npm test; Swift: xcodebuild build; при красном main
 * откатывается на preMerge) → тикет Done → глушение сессии и удаление
 * воркспейса одним шагом. Push в origin скрипт НЕ делает — только по слову
 * владельца.
 *
 *   bun .claude/scripts/agent/accept.ts <LSDGM-N> [--dry-run] [--yes]
 *
 * Ревью диффа по существу и соло-прогоны тестов — не автоматизация: делаются
 * координатором до запуска (§3.1).
 */

const MAIN_TREE = process.env.GITMOBILE_MAIN_TREE ?? '/Users/andrei/orca/glab-ios';
const DERIVED_DATA = process.env.GITMOBILE_DERIVED_DATA ?? '/Users/andrei/orca/glab-ios-derived-main';

interface AcceptOptions {
  issue: string;
  dryRun: boolean;
  yes: boolean;
}

function printUsage(): void {
  console.log('Использование: bun .claude/scripts/agent/accept.ts <LSDGM-N> [--dry-run] [--yes]');
}

function parseArgs(argv: string[]): AcceptOptions {
  const opts: AcceptOptions = { issue: '', dryRun: false, yes: false };
  for (const arg of argv) {
    if (arg === '--dry-run') {
      opts.dryRun = true;
    } else if (arg === '--yes') {
      opts.yes = true;
    } else if (arg === '--help' || arg === '-h') {
      printUsage();
      process.exit(0);
    } else if (!arg.startsWith('-') && opts.issue === '') {
      opts.issue = arg;
    } else {
      console.error(`accept: неизвестный аргумент ${arg}`);
      printUsage();
      process.exit(2);
    }
  }
  const issue = parseTicketKey(opts.issue);
  if (issue === null) {
    printUsage();
    process.exit(2);
  }
  opts.issue = issue;
  return opts;
}

function fail(message: string, hints: string[] = []): never {
  console.error(`accept: ${message}`);
  for (const hint of hints) {
    console.error(`  - ${hint}`);
  }
  console.error('Приёмка отменена; воркспейс не тронут.');
  process.exit(1);
}

function git(cwd: string, args: string[]): { code: number; out: string } {
  const proc = ChildProcess.spawnSync('git', args, { cwd, encoding: 'utf8' });
  return { code: proc.status ?? 1, out: `${proc.stdout ?? ''}${proc.stderr ?? ''}` };
}

/** Гейт по диффу мержа: relay → npm test, Swift/проект → xcodebuild build (ярус 0). */
function gateCommands(changed: string[]): { label: string; cmd: string[]; cwd: string }[] {
  const gates: { label: string; cmd: string[]; cwd: string }[] = [];
  if (changed.some((f) => f.startsWith('relay/'))) {
    gates.push({ label: 'relay: npm ci && npm test', cmd: ['sh', '-c', 'npm ci && npm test'], cwd: `${MAIN_TREE}/relay` });
  }
  if (changed.some((f) => /^(GitMobile|GitMobileTests|GitMobileWidgets|Shared|Configuration)\//.test(f) || f.startsWith('GitMobile.xcodeproj'))) {
    gates.push({
      label: 'xcodebuild build (iOS Simulator)',
      cmd: [
        'xcodebuild',
        '-project',
        'GitMobile.xcodeproj',
        '-scheme',
        'GitMobile',
        '-destination',
        'generic/platform=iOS Simulator',
        '-derivedDataPath',
        DERIVED_DATA,
        'build',
      ],
      cwd: MAIN_TREE,
    });
  }
  return gates;
}

async function main(): Promise<void> {
  const opts = parseArgs(process.argv.slice(2));
  const { issue } = opts;
  const ctx = { dryRun: opts.dryRun };

  const ticket = await fetchIssue(issue).catch((error: Error) => {
    console.error(`accept: тикет ${issue} не читается: ${error.message}`);
    process.exit(1);
  });
  if (ticket.state.name !== 'In Review') {
    fail(`тикет ${issue} в состоянии «${ticket.state.name}», ожидается In Review (сначала воркер сдаёт finish)`);
  }

  const pattern = issuePattern(issue);
  const worktree = (await listWorktrees()).find((w) => pattern.test(w.linkedLinearIssue ?? ''));
  if (!worktree) {
    fail(`воркспейс с linked issue ${issue} не найден`);
  }

  const branch = worktree.branch.replace('refs/heads/', '');
  // BRIEF.md пишет start.ts в воркспейс, это не изменение воркера.
  const wtDirty = git(worktree.path, ['status', '--porcelain'])
    .out.split('\n')
    .filter((line) => line.trim() !== '' && !line.endsWith('.claude/BRIEF.md'))
    .join('\n')
    .trim();
  if (wtDirty.length > 0) {
    fail('в воркспейсе есть незакоммиченные изменения', [
      `${wtDirty.split('\n').length} строк: закоммить (за координатором) или убери`,
    ]);
  }
  // При красном гейте/неудачном ff ниже main откатывается reset --hard: чужое
  // незакоммиченное в main-дереве пропало бы безвозвратно.
  const mainDirty = git(MAIN_TREE, ['status', '--porcelain']).out.trim();
  if (mainDirty.length > 0) {
    fail('в main-дереве есть незакоммиченные изменения — приёмка снесла бы их при откате', [
      ...mainDirty.split('\n').slice(0, 10),
      'спроси владельца: ждать коммита либо stash -u → приёмка → stash pop',
    ]);
  }
  console.log(`Приёмка ${issue}: ${worktree.path} (ветка ${branch})`);

  // in-review ≠ агент остановился: живая сессия могла продолжить правки.
  const handles = await terminalHandles(worktree.path);
  if (handles.length > 0 && !opts.yes) {
    fail(`в воркспейсе живы терминалы (${handles.length}) — агент мог продолжить правки после доклада`, [
      'если агент точно остановлен: перезапусти с --yes; иначе дождись завершения',
    ]);
  }

  const mainHead = git(MAIN_TREE, ['rev-parse', 'main']).out.trim();
  const commitCheck = checkCommitShallow(`${mainHead}..HEAD`, worktree.path);
  if (!commitCheck.ok) {
    fail('коммиты ветки нарушают конвенцию:', commitCheck.problems.slice(0, 5));
  }
  const commitCount = git(worktree.path, ['rev-list', '--count', `${mainHead}..HEAD`]).out.trim();
  if (commitCount === '0') {
    fail('в ветке нет коммитов сверх main — нечего принимать (коммит за координатором, commits.md)');
  }
  console.log(`Коммиты: ${commitCount} шт., формат ок`);

  const isFresh = git(worktree.path, ['merge-base', 'main', 'HEAD']).out.trim() === mainHead;
  console.log(`База ветки: ${isFresh ? 'актуальный main' : 'отстала от main'}`);

  const changedFiles = git(worktree.path, ['diff', '--name-only', `${mainHead}...HEAD`]).out.trim().split('\n').filter(Boolean);
  const gates = gateCommands(changedFiles);

  if (opts.dryRun) {
    console.log('\n[dry-run] Шаги приёмки, которые были бы выполнены:');
    if (!isFresh) {
      printCommand(['git', 'rebase', 'main'], worktree.path);
    }
    printCommand(['git', 'merge', '--ff-only', branch], MAIN_TREE);
    for (const g of gates) {
      printCommand(g.cmd, g.cwd);
    }
    if (gates.length === 0) {
      console.log('  [dry-run] # гейт: дифф не затрагивает relay/ и Swift — только доки/процесс');
    }
    printCommand(['orca', 'linear', 'status', 'set', issue, '--to', 'Done']);
    printCommand(['orca', 'terminal', 'close', '--worktree', `id:${worktree.id}`, '--all']);
    printCommand(['orca', 'worktree', 'rm', '--worktree', `id:${worktree.id}`, '--force']);
    console.log('\nPush в origin НЕ выполняется — только по слову владельца.');
    process.exit(0);
  }

  if (!isFresh) {
    console.log('Rebase ветки на main...');
    if (runInherited(ctx, ['git', 'rebase', 'main'], worktree.path) !== 0) {
      fail('rebase упал — конфликты чинятся руками в воркспейсе, не скриптом');
    }
  }

  const preMerge = git(MAIN_TREE, ['rev-parse', 'HEAD']).out.trim();
  if (runInherited(ctx, ['git', 'merge', '--ff-only', branch], MAIN_TREE) !== 0) {
    git(MAIN_TREE, ['reset', '--hard', preMerge]);
    fail('ff-мерж невозможен: main ушёл вперёд во время приёмки — перезапусти accept');
  }
  console.log(`Мерж: main → ${git(MAIN_TREE, ['rev-parse', 'HEAD']).out.trim().slice(0, 10)}`);

  // Гейт после мержа, в main-дереве: воркспейс-гейт зелёный по ложной причине
  // (без Secrets.xcconfig, чужой derived data).
  for (const g of gates) {
    console.log(`Гейт main-дерева: ${g.label} ...`);
    const code = ChildProcess.spawnSync(g.cmd[0], g.cmd.slice(1), { cwd: g.cwd, stdio: 'inherit' }).status ?? 1;
    if (code !== 0) {
      git(MAIN_TREE, ['reset', '--hard', preMerge]);
      console.log(`main откачен на ${preMerge.slice(0, 10)} — мерж не подтверждён гейтом.`);
      fail(`гейт «${g.label}» красный — чинить в воркспейсе и перезапустить accept`);
    }
  }

  orcaRun(ctx, ['linear', 'status', 'set', issue, '--to', 'Done']);
  // Глушение сессии и удаление воркспейса — ОДНИМ шагом (§3.1).
  orcaRun(ctx, ['terminal', 'close', '--worktree', `id:${worktree.id}`, '--all']);
  orcaRun(ctx, ['worktree', 'rm', '--worktree', `id:${worktree.id}`, '--force']);
  console.log(`Воркспейс закрыт и удалён: ${worktree.path}`);
  console.log(`Готово: ${issue} Done. Push — по слову владельца.`);
}

await main();
