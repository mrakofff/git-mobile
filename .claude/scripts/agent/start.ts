import * as Fs from 'node:fs';
import { orcaJson, orcaRun, runInherited, printCommand } from './lib/exec';
import { renderBrief, writeBrief, type BriefData } from './lib/brief';
import { findDuplicates } from './lib/duplicates';
import { fetchIssue, scopeSection } from './lib/linear';
import { scopeOverlaps } from './lib/overlap';
import { protectedScopeLines, WORKER_SETTINGS, WORKER_SETTINGS_PATH, writeWorkerSettings } from './lib/permissions';
import {
  agentLaunchCommand,
  byIssue,
  claudeWorkerCommand,
  createCommand,
  issueSlug,
  launchSurface,
  listWorktrees,
  parseTicketKey,
  terminalCreateCommand,
  terminalHandles,
  terminalSendPromptCommand,
  type AgentLaunchResult,
} from './lib/worktree';

/**
 * Запуск воркера одной командой (перенос из platform; coordinator.md §2.0):
 * дубли → пересечения скоупа → create от свежего main (без агента) → статусы →
 * Secrets.xcconfig → бриф файлом → сессия воркера В воркспейсе. Воркер с
 * правкой кода — только так, не Agent tool (workspaces.md).
 *
 * Поверхность по умолчанию — terminal через `agent launch --surface terminal`;
 * режим — строгий профиль воркера (dontAsk + allowlist) в незакоммиченном
 * `.claude/settings.local.json` воркспейса (lib/permissions.ts). `--bypass` —
 * отдельный терминал с `claude --permission-mode bypassPermissions` и
 * промптом через terminal send, без профиля (фул-доступ, только по решению
 * владельца; нужен и для тикетов по `.claude/**` — их dontAsk не пускает).
 *
 * Модель — параметр (--model opus), не решение скрипта: выбор за владельцем.
 *
 *   bun .claude/scripts/agent/start.ts LSDGM-N [--model <id>] [--base <ref>] [--bypass] [--dry-run] [--allow-overlap]
 */

const MAIN_TREE = process.env.GITMOBILE_MAIN_TREE ?? '/Users/andrei/orca/glab-ios';

interface StartOptions {
  issue: string;
  model?: string;
  base?: string;
  bypass: boolean;
  dryRun: boolean;
  allowOverlap: boolean;
}

function printUsage(): void {
  console.log(`Использование: bun .claude/scripts/agent/start.ts <LSDGM-N> [--model <id>] [--base <ref>] [--bypass] [--dry-run] [--allow-overlap]

Шаги: дубли (воркспейсы/ветки/статус тикета) → пересечения скоупа → create от
main (или --base <ref>) → статусы воркспейса и тикета → копия Secrets.xcconfig →
бриф в .claude/BRIEF.md → профиль воркера (dontAsk + allowlist) в
${WORKER_SETTINGS_PATH} → сессия воркера в воркспейсе (agent launch, terminal).
--bypass: терминал с «claude --permission-mode bypassPermissions», без профиля.
Модель воркера — параметр; выбор за владельцем.`);
}

function parseArgs(argv: string[]): StartOptions {
  const opts: StartOptions = { issue: '', bypass: false, dryRun: false, allowOverlap: false };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--model') {
      opts.model = argv[++i];
    } else if (arg === '--base') {
      opts.base = argv[++i];
    } else if (arg === '--bypass') {
      opts.bypass = true;
    } else if (arg === '--dry-run') {
      opts.dryRun = true;
    } else if (arg === '--allow-overlap') {
      opts.allowOverlap = true;
    } else if (arg === '--help' || arg === '-h') {
      printUsage();
      process.exit(0);
    } else if (!arg.startsWith('-') && opts.issue === '') {
      opts.issue = arg;
    } else {
      console.error(`start: неизвестный аргумент ${arg}`);
      printUsage();
      process.exit(2);
    }
  }
  const issue = parseTicketKey(opts.issue);
  if (issue === null) {
    console.error('start: укажи тикет: bun .claude/scripts/agent/start.ts LSDGM-N');
    process.exit(2);
  }
  opts.issue = issue;
  return opts;
}

async function main(): Promise<void> {
  const opts = parseArgs(process.argv.slice(2));
  const { issue } = opts;
  const ticket = await fetchIssue(issue).catch((error: Error) => {
    console.error(`start: тикет ${issue} не читается: ${error.message}`);
    process.exit(1);
  });
  console.log(`Тикет ${issue}: «${ticket.title}», состояние «${ticket.state.name}»`);

  const dupes = await findDuplicates(issue);
  if (dupes.length > 0) {
    console.error(`start: найдены дубли по ${issue} — запуск отменён:`);
    for (const d of dupes) {
      console.error(`  - [${d.kind}] ${d.detail}`);
    }
    console.error('Решение о существующем воркспейсе/ветке — за владельцем, скрипт их не трогает.');
    process.exit(1);
  }

  const scopeLines = scopeSection(ticket.description);
  const overlaps = await scopeOverlaps(issue, scopeLines, MAIN_TREE);
  if (overlaps.length > 0 && !opts.allowOverlap) {
    console.error(`start: скоуп ${issue} пересекается — запуск отменён (решение владельца или --allow-overlap):`);
    for (const o of overlaps) {
      console.error(`  - ${o.file} ↔ ${o.against}`);
    }
    process.exit(1);
  }
  if (overlaps.length > 0) {
    console.log('start: пересечения скоупа (пройдены флагом --allow-overlap):');
    for (const o of overlaps) {
      console.log(`  - ${o.file} ↔ ${o.against}`);
    }
  }

  const data = briefData(ticket, issue, overlaps);
  if (!opts.bypass) {
    warnStrictProfile(scopeLines);
  }

  if (opts.dryRun) {
    console.log('\n[dry-run] Шаги, которые были бы выполнены:');
    printCommand(['orca', ...createCommand({ issue, base: opts.base })]);
    printCommand(['orca', 'worktree', 'set', '--worktree', '<id>', '--workspace-status', 'in-progress']);
    printCommand(['orca', 'linear', 'status', 'set', issue, '--to', 'In Progress']);
    console.log('  [dry-run] # копия Configuration/Secrets.xcconfig из main-дерева (если есть)');
    console.log('  [dry-run] # бриф: .claude/BRIEF.md в воркспейсе');
    if (opts.bypass) {
      printCommand([
        'orca',
        ...terminalCreateCommand({
          worktreePath: '<воркспейс>',
          title: `агент: ${issue}`,
          command: claudeWorkerCommand({ model: opts.model }),
        }),
      ]);
      printCommand(['orca', 'terminal', 'wait', '--terminal', '<handle>', '--for', 'tui-idle', '--timeout-ms', '60000']);
      printCommand(['orca', ...terminalSendPromptCommand({ handle: '<handle>', prompt: '<промпт>' })]);
    } else {
      console.log(`  [dry-run] # профиль воркера: ${WORKER_SETTINGS_PATH} в воркспейсе:`);
      console.log(JSON.stringify(WORKER_SETTINGS, null, 2));
      printCommand(['orca', ...agentLaunchCommand({ worktreePath: '<воркспейс>', model: opts.model, prompt: '<промпт>' })]);
    }
    console.log('\nБриф, который будет записан в воркспейс:\n');
    console.log(renderBrief(data));
    process.exit(0);
  }

  if (runInherited({ dryRun: false }, ['orca', ...createCommand({ issue, base: opts.base })]) !== 0) {
    console.error('start: create воркспейса упал');
    process.exit(1);
  }

  // create дублируется при повторе — найденный воркспейс сверяем по имени.
  const created = byIssue(await listWorktrees(), issue).find((w) => w.displayName === issueSlug(issue));
  if (!created) {
    console.error(`start: воркспейс ${issueSlug(issue)} после create не найден — проверь orca worktree list`);
    process.exit(1);
  }
  console.log(`Создан: ${created.path} (${created.id})`);

  // Статусы до запуска агента: сбой launch не оставляет тикет в Todo при готовом воркспейсе.
  orcaRun({ dryRun: false }, ['worktree', 'set', '--worktree', `id:${created.id}`, '--workspace-status', 'in-progress']);
  orcaRun({ dryRun: false }, ['linear', 'status', 'set', issue, '--to', 'In Progress']);

  copySecrets(created.path);

  const { briefPath, prompt } = writeBrief(data, created.path);
  console.log(`Бриф: ${briefPath}`);

  if (opts.bypass) {
    await launchBypassTerminal(created.path, issue, opts.model, prompt, briefPath);
  } else {
    console.log(`Профиль воркера (dontAsk + allowlist): ${writeWorkerSettings(created.path)}`);
    await launchAgent(created.path, issue, opts.model, prompt, briefPath);
  }
  console.log(`\nГотово: воркспейс ${created.path}, бриф ${briefPath}.`);
}

/**
 * Что строгий профиль не покрывает — до create, чтобы владелец решил про --bypass:
 * правки `.claude/**` (dontAsk их отклоняет) и local-файл в main-дереве (его
 * allow мержатся в профиль воркера, его defaultMode перекрывает dontAsk).
 */
function warnStrictProfile(scope: string[]): void {
  const protectedLines = protectedScopeLines(scope);
  if (protectedLines.length > 0) {
    console.log('start: ВНИМАНИЕ — скоуп правит .claude/**, в dontAsk воркер это не сможет (protected paths Claude Code):');
    for (const line of protectedLines) {
      console.log(`  - ${line}`);
    }
    console.log('  Нужен --bypass (решение владельца) или правка координатором в main.');
  }
  if (Fs.existsSync(`${MAIN_TREE}/${WORKER_SETTINGS_PATH}`)) {
    console.log(
      `start: ВНИМАНИЕ — есть ${MAIN_TREE}/${WORKER_SETTINGS_PATH}: его allow достаются воркеру, а defaultMode перекрывает dontAsk. Проверь или убери.`,
    );
  }
}

/** Secrets.xcconfig git-ignored и в новый воркспейс не копируется (workspaces.md). */
function copySecrets(worktreePath: string): void {
  const src = `${MAIN_TREE}/Configuration/Secrets.xcconfig`;
  if (!Fs.existsSync(src)) {
    console.log('Secrets.xcconfig в main-дереве нет — копировать нечего.');
    return;
  }
  Fs.copyFileSync(src, `${worktreePath}/Configuration/Secrets.xcconfig`);
  console.log('Secrets.xcconfig скопирован в воркспейс.');
}

async function launchAgent(
  worktreePath: string,
  issue: string,
  model: string | undefined,
  prompt: string,
  briefPath: string,
): Promise<void> {
  const launchCmd = agentLaunchCommand({ worktreePath, model, prompt });
  let launch: AgentLaunchResult;
  try {
    launch = await orcaJson<AgentLaunchResult>([...launchCmd, '--json']);
  } catch (error) {
    console.error(`start: agent launch упал: ${(error as Error).message}`);
    console.error(`start: воркспейс готов, бриф записан (${briefPath}). Доставь промпт вручную:`);
    console.error(`  orca ${shellLine(launchCmd)}`);
    process.exit(1);
  }
  console.log(`Агент запущен; промпт: ${prompt}`);

  const surface = launchSurface(launch);
  if (surface.kind === 'terminal') {
    const handle = surface.handle ?? (await terminalHandles(worktreePath))[0]?.handle;
    if (handle) {
      orcaRun({ dryRun: false }, ['terminal', 'rename', '--terminal', handle, '--title', `агент: ${issue}`]);
    }
    console.log(`Мониторинг: orca terminal wait --terminal ${handle ?? '<handle>'} --for tui-idle (в фоне)`);
    return;
  }
  // Запуск не доказан: сессия обязана быть видна в воркспейсе (инцидент LSDGM-33).
  console.error(`start: поверхность запуска не terminal (${surface.kind}, ${surface.detail ?? 'нет деталей'}).`);
  if ((await terminalHandles(worktreePath)).length === 0) {
    console.error('start: в воркспейсе нет терминала воркера — проверь orca agent list / terminal list');
    process.exit(1);
  }
}

async function launchBypassTerminal(
  worktreePath: string,
  issue: string,
  model: string | undefined,
  prompt: string,
  briefPath: string,
): Promise<void> {
  const command = claudeWorkerCommand({ model });
  const createCmd = terminalCreateCommand({ worktreePath, title: `агент: ${issue}`, command });
  let handle: string;
  try {
    handle = (await orcaJson<{ terminal: { handle: string } }>(createCmd)).terminal.handle;
  } catch (error) {
    console.error(`start: terminal create упал: ${(error as Error).message}`);
    console.error(`start: воркспейс готов, бриф записан (${briefPath}). Запусти вручную:`);
    console.error(`  orca ${shellLine(createCmd)}`);
    process.exit(1);
  }
  console.log(`Терминал агента: ${handle} (${command})`);

  const wait = await orcaJson<{ wait: { satisfied: boolean } }>([
    'terminal', 'wait', '--terminal', handle, '--for', 'tui-idle', '--timeout-ms', '60000', '--json',
  ]);
  if (!wait.wait.satisfied) {
    console.error(`start: TUI не вышел на ожидание за 60 с — промпт не отправлен (бриф: ${briefPath}). Проверь:`);
    console.error(`  orca terminal read --terminal ${handle} --limit 40`);
    process.exit(1);
  }
  const sendCmd = terminalSendPromptCommand({ handle, prompt });
  try {
    await orcaJson<unknown>(sendCmd);
  } catch (error) {
    console.error(`start: отправка промпта упала: ${(error as Error).message}`);
    console.error(`  orca ${shellLine(sendCmd)}`);
    process.exit(1);
  }
  console.log(`Агент запущен (фул-доступ); промпт: ${prompt}`);
  console.log(`Мониторинг: orca terminal wait --terminal ${handle} --for tui-idle (в фоне)`);
}

function briefData(
  ticket: { title: string; description: string | null },
  issue: string,
  overlaps: { file: string; against: string }[],
): BriefData {
  const scope = scopeSection(ticket.description);
  return {
    issue,
    title: ticket.title,
    planRef: planRefFromDescription(ticket.description),
    scope: scope.length > 0 ? scope : ['(секция «Скоуп» в тикете пуста — ограничься сутью тикета, спорное уточни у координатора)'],
    forbidden: [
      'Файлы вне скоупа; чужие воркспейсы и ветки; основное дерево /Users/andrei/orca/glab-ios.',
      'Тикет в Done не ставить, воркспейс и сессию не закрывать — это шаги приёмки.',
      'Push в origin.',
    ],
    gate: ['bun .claude/scripts/test.ts --only <Suite[/test()]> (Swift; повтор упавших — --failed), cd relay && npm test (relay)'],
    reportFormat: `По завершении — bun .claude/scripts/agent/finish.ts ${issue} <отчёт.md>: комментарий в тикет через файл, readback, статус In Review, карточка in-review.`,
    deps: dependenciesFromDescription(ticket.description, issue),
    hotFiles: overlaps.map((o) => `${o.file} (пересечение с ${o.against})`),
    extra: [],
    prompt: '',
  };
}

function planRefFromDescription(description: string | null): string {
  const first = description?.split('\n')[0] ?? '';
  return /\.claude\/plans\/[\w./-]+\.md/.exec(first)?.[0] ?? '';
}

function dependenciesFromDescription(description: string | null, own: string): string[] {
  if (!description) {
    return [];
  }
  return [...description.matchAll(/\bLSDGM-(\d+)\b/g)]
    .map((m) => `LSDGM-${m[1]}`)
    .filter((key, i, all) => key !== own && all.indexOf(key) === i)
    .slice(0, 5);
}

function shellLine(cmd: string[]): string {
  return cmd.map((arg) => (/[\s"'$`]/.test(arg) ? `'${arg.replaceAll("'", `'\\''`)}'` : arg)).join(' ');
}

await main();
