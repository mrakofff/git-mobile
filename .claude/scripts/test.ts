import * as ChildProcess from 'node:child_process';
import * as Fs from 'node:fs';
import * as Os from 'node:os';
import * as Path from 'node:path';

/**
 * Прогон Swift-тестов с защитой от зависаний и читаемым итогом:
 * явный simulator id (имя «iPhone 17 Pro» неоднозначно — два устройства,
 * xcodebuild висел часами), свой derivedData на воркспейс, жёсткие таймауты
 * тестов и общий wall-clock, result bundle и лог в известном месте, итог из
 * xcresult — упавшие тесты с текстом ошибки, повторный прогон только упавших.
 *
 *   bun .claude/scripts/test.ts --only PipelineActivityTrackerTests [--only Suite/test()] ...
 *   bun .claude/scripts/test.ts --failed          # только упавшие прошлого прогона
 *   bun .claude/scripts/test.ts                   # весь сьют (один раз на PR)
 *   bun .claude/scripts/test.ts --build           # build-for-testing без запуска
 *   bun .claude/scripts/test.ts --summarize <x.xcresult>
 *
 * Env: GITMOBILE_SIM_ID, GITMOBILE_DERIVED_DATA.
 */

const MAIN_TREE = process.env.GITMOBILE_MAIN_TREE ?? '/Users/andrei/orca/glab-ios';
const SIM_ID = process.env.GITMOBILE_SIM_ID ?? '4488644D-0A9F-4AEE-A15D-DE4EFC6ADE3B';
const TARGET = 'GitMobileTests';

interface Failure {
  id: string;
  message: string;
}

interface Node {
  name?: string;
  nodeType?: string;
  nodeIdentifier?: string;
  result?: string;
  children?: Node[];
}

function parseArgs(argv: string[]) {
  const opts = { only: [] as string[], failed: false, build: false, timeoutMin: 25, summarize: '' };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--only') opts.only.push(argv[++i]);
    else if (arg === '--failed') opts.failed = true;
    else if (arg === '--build') opts.build = true;
    else if (arg === '--timeout-min') opts.timeoutMin = Number(argv[++i]);
    else if (arg === '--summarize') opts.summarize = argv[++i];
    else {
      console.error(`test: неизвестный аргумент ${arg}`);
      process.exit(2);
    }
  }
  return opts;
}

function git(args: string[]): string {
  return ChildProcess.spawnSync('git', args, { encoding: 'utf8' }).stdout?.trim() ?? '';
}

function collectFailures(node: Node, messages: Map<string, string>, out: Failure[]): void {
  if (node.nodeType === 'Test Case' && node.result === 'Failed' && node.nodeIdentifier) {
    const message =
      (node.children ?? [])
        .filter((c) => c.nodeType === 'Failure Message')
        .map((c) => c.name ?? '')
        .join(' | ')
        .replace(/\s*\n\s*/g, ' ⏎ ') || '(без текста)';
    out.push({ id: `${TARGET}/${node.nodeIdentifier}`, message });
  }
  for (const child of node.children ?? []) collectFailures(child, messages, out);
}

function summarize(bundle: string): { passed: number; failed: number; failures: Failure[] } | null {
  const run = (kind: string) =>
    ChildProcess.spawnSync('xcrun', ['xcresulttool', 'get', 'test-results', kind, '--path', bundle], {
      encoding: 'utf8',
      maxBuffer: 256 * 1024 * 1024,
    });
  const summary = run('summary');
  const tests = run('tests');
  if (summary.status !== 0 || tests.status !== 0) return null;
  const totals = JSON.parse(summary.stdout) as { passedTests?: number; failedTests?: number };
  const failures: Failure[] = [];
  for (const node of (JSON.parse(tests.stdout) as { testNodes?: Node[] }).testNodes ?? []) {
    collectFailures(node, new Map(), failures);
  }
  return { passed: totals.passedTests ?? 0, failed: totals.failedTests ?? 0, failures };
}

function report(bundle: string, log: string, failedFile: string): number {
  const result = summarize(bundle);
  if (!result) {
    console.error(`test: result bundle не прочитан (сборка упала до тестов?). Лог: ${log}`);
    const errors = Fs.existsSync(log)
      ? Fs.readFileSync(log, 'utf8')
          .split('\n')
          .filter((l) => /error:/.test(l))
          .slice(0, 10)
      : [];
    for (const line of errors) console.error(`  ${line.slice(0, 220)}`);
    return 1;
  }
  if (result.passed + result.failed === 0) {
    console.error(`test: ни один тест не запущен — фильтр --only не совпал (имя сьюта/теста, не display name). Лог: ${log}`);
    return 2;
  }
  console.log(`Тесты: ${result.passed} passed, ${result.failed} failed. Лог: ${log}`);
  for (const f of result.failures) console.log(`  FAIL ${f.id}\n       ${f.message.slice(0, 300)}`);
  Fs.writeFileSync(failedFile, JSON.stringify(result.failures.map((f) => f.id)));
  if (result.failed > 0) console.log('Повторить только упавшие: bun .claude/scripts/test.ts --failed');
  return result.failed > 0 ? 1 : 0;
}

async function main(): Promise<void> {
  const opts = parseArgs(process.argv.slice(2));
  const root = git(['rev-parse', '--show-toplevel']);
  const tag = Path.basename(root);
  const stateDir = Path.join(Os.tmpdir(), 'gitmobile-test', tag);
  Fs.mkdirSync(stateDir, { recursive: true });
  const failedFile = Path.join(stateDir, 'failed.json');

  if (opts.summarize) {
    process.exit(report(opts.summarize, '(не применимо)', failedFile));
  }

  let only = opts.only.map((o) => (o.startsWith(`${TARGET}/`) ? o : `${TARGET}/${o}`));
  if (opts.failed) {
    if (!Fs.existsSync(failedFile)) {
      console.error('test: нет списка упавших — сначала обычный прогон');
      process.exit(2);
    }
    only = JSON.parse(Fs.readFileSync(failedFile, 'utf8')) as string[];
    if (only.length === 0) {
      console.log('Упавших тестов в прошлом прогоне не было.');
      return;
    }
  }

  const derived =
    process.env.GITMOBILE_DERIVED_DATA ??
    (root === MAIN_TREE ? `${MAIN_TREE}-derived-main` : `${MAIN_TREE}-derived-${tag}`);
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const bundle = Path.join(stateDir, `run-${stamp}.xcresult`);
  const log = Path.join(stateDir, `run-${stamp}.log`);
  for (const old of Fs.readdirSync(stateDir).filter((n) => n.startsWith('run-')).sort().slice(0, -6)) {
    Fs.rmSync(Path.join(stateDir, old), { recursive: true, force: true });
  }

  const args = [
    opts.build ? 'build-for-testing' : 'test',
    '-project',
    'GitMobile.xcodeproj',
    '-scheme',
    'GitMobile',
    '-destination',
    `platform=iOS Simulator,id=${SIM_ID}`,
    '-derivedDataPath',
    derived,
    '-resultBundlePath',
    bundle,
    '-test-timeouts-enabled',
    'YES',
    '-default-test-execution-time-allowance',
    '60',
    '-maximum-test-execution-time-allowance',
    '120',
    ...only.flatMap((o) => ['-only-testing', o]),
  ];
  console.log(`test: ${only.length > 0 ? `${only.length} фильтр(ов)` : 'весь сьют'}, лимит ${opts.timeoutMin} мин, derived ${derived}`);

  const logFd = Fs.openSync(log, 'w');
  const proc = ChildProcess.spawn('xcodebuild', args, { cwd: root, stdio: ['ignore', logFd, logFd] });
  let timedOut = false;
  const timer = setTimeout(() => {
    timedOut = true;
    proc.kill('SIGTERM');
    setTimeout(() => proc.kill('SIGKILL'), 5000);
  }, opts.timeoutMin * 60_000);
  const code: number = await new Promise((resolve) => proc.on('exit', (c) => resolve(c ?? 1)));
  clearTimeout(timer);

  if (timedOut) {
    console.error(`test: прогон убит по wall-clock ${opts.timeoutMin} мин — зависание. Лог: ${log}`);
    ChildProcess.spawnSync('pkill', ['-f', `derivedDataPath ${derived}`]);
    process.exit(124);
  }
  if (opts.build) {
    console.log(code === 0 ? `Сборка для тестов ок. Лог: ${log}` : `Сборка упала (код ${code}). Лог: ${log}`);
    process.exit(code === 0 ? 0 : 1);
  }
  process.exit(report(bundle, log, failedFile));
}

await main();
