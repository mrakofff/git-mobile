import { describe, expect, test } from 'bun:test';
import * as Os from 'node:os';
import * as Path from 'node:path';
import { isAllowedInMain, decideEdit } from './guard-edit';
import { isFullXcodebuildTest, decideBash } from './guard-bash';
import { decideAgentBash } from './guard-agent-bash';
import { decideAgentLaunch } from './guard-agent-launch';

const input = (command: string, overrides: Record<string, unknown> = {}) =>
  ({ tool_input: { command, ...overrides } }) as never;

/** Воркспейс воркера в тестах (корень подставляется, git не нужен). */
const WORKER = Path.join(Os.homedir(), 'orca/workspaces/glab-ios/lsdgm-99-work');
const notWorker = () => undefined;
const asWorker = () => WORKER;
const workerEdit = (file_path: string) => decideEdit({ cwd: WORKER, tool_input: { file_path } }, undefined, asWorker);
const workerBash = (command: string, cwd = WORKER) => decideBash({ cwd, tool_input: { command } }, asWorker).kind;
const coordinatorBash = (command: string) => decideBash(input(command), notWorker).kind;

describe('guard-edit', () => {
  test('разрешены корневые доки и весь .claude/ в main', () => {
    expect(isAllowedInMain('README.md')).toBe(true);
    expect(isAllowedInMain('AGENTS.md')).toBe(true);
    expect(isAllowedInMain('CLAUDE.md')).toBe(true);
    expect(isAllowedInMain('.claude/docs/process/linear.md')).toBe(true);
    expect(isAllowedInMain('.claude/hooks/guard-edit.ts')).toBe(true);
    expect(isAllowedInMain('GitMobile/Features/AppShell/SignedInShellView.swift')).toBe(false);
  });

  test('decideEdit: вне репозитория и в воркспейсе — allow', () => {
    expect(decideEdit({ cwd: '/tmp', tool_input: { file_path: '/tmp/x.swift' } }, undefined, notWorker)).toEqual({ kind: 'allow' });
    expect(
      decideEdit(
        { cwd: '/tmp/anywhere', tool_input: { file_path: '/Users/andrei/orca/workspaces/glab-ios/w1/GitMobile/X.swift' } },
        () => undefined,
        notWorker,
      ),
    ).toEqual({ kind: 'allow' });
  });

  test('decideEdit: код в main-дереве — deny', () => {
    const d = decideEdit(
      { cwd: '/Users/andrei/orca/glab-ios', tool_input: { file_path: '/Users/andrei/orca/glab-ios/GitMobile/X.swift' } },
      () => '/Users/andrei/orca/glab-ios',
      notWorker,
    );
    expect(d.kind).toBe('deny');
    if (d.kind === 'deny') {
      expect(d.reason).toContain('GITMOBILE_HOOKS=off');
    }
  });

  test('воркер: свой воркспейс, /tmp, derived data — allow', () => {
    for (const file_path of [
      `${WORKER}/GitMobile/X.swift`,
      'GitMobile/New.swift',
      '/tmp/report.md',
      '/private/tmp/report.md',
      Path.join(Os.homedir(), 'orca/glab-ios-derived-55/Logs/x.log'),
    ]) {
      expect(workerEdit(file_path).kind).toBe('allow');
    }
  });

  test('воркер: всё вне зоны — deny', () => {
    for (const file_path of [
      Path.join(Os.homedir(), '.zshrc'),
      Path.join(Os.homedir(), 'Library/Keychains/login.keychain-db'),
      Path.join(Os.homedir(), 'orca/workspaces/glab-ios/lsdgm-1-work/GitMobile/X.swift'),
      Path.join(Os.homedir(), 'orca/glab-ios/GitMobile/X.swift'),
      Path.join(Os.homedir(), 'orca/glab-ios-derived-55/../glab-ios/X.swift'),
      `${WORKER}/../lsdgm-1-work/X.swift`,
      '/tmp/../etc/hosts',
    ]) {
      expect(workerEdit(file_path).kind).toBe('deny');
    }
  });
});

describe('guard-bash', () => {
  test('полный xcodebuild test распознаётся', () => {
    expect(isFullXcodebuildTest('xcodebuild -project X.xcodeproj -scheme GitMobile test')).toBe(true);
    expect(isFullXcodebuildTest('xcodebuild -scheme GitMobile -destination "platform=iOS Simulator,name=iPhone 17 Pro" test-without-building')).toBe(true);
  });

  test('точечные тесты не полный прогон', () => {
    expect(isFullXcodebuildTest('xcodebuild -scheme GitMobile test -only-testing:GitMobileTests/BitbucketRESTClientTests')).toBe(false);
    expect(isFullXcodebuildTest('xcodebuild -scheme GitMobile build')).toBe(false);
  });

  test('commit с Co-Authored-By — deny; чистый commit — allow', () => {
    expect(decideBash(input('git commit -m "feat: x" --trailer "Co-Authored-By: Claude <n@anthropic.com>"')).kind).toBe('deny');
    expect(decideBash(input('git add GitMobile/X.swift && git commit -m "feat: x"')).kind).toBe('allow');
  });

  test('worktree create без --base-branch main — deny; с флагом — allow', () => {
    expect(decideBash(input('orca worktree create lsdgm-27')).kind).toBe('deny');
    expect(decideBash(input('orca worktree create lsdgm-27 --base-branch main')).kind).toBe('allow');
  });

  test('полный test без редиректа — warn; с редиректом — allow', () => {
    expect((decideBash(input('xcodebuild -scheme GitMobile test')) as { kind: string }).kind).toBe('warn');
    expect(decideBash(input('xcodebuild -scheme GitMobile test > /tmp/xcodebuild-1.log 2>&1')).kind).toBe('allow');
  });

  test('потеря незакоммиченного — deny всем; соседние формы — allow', () => {
    for (const command of [
      'git stash drop',
      'git stash drop stash@{1}',
      'git -C /x stash clear',
      'git checkout .',
      'git checkout ./',
      'git checkout HEAD .',
      'git switch -f main',
      'git switch --force main',
      'git switch --discard-changes main',
      'unlink GitMobile/X.swift',
      'cd /tmp && unlink x',
    ]) {
      expect([command, coordinatorBash(command)]).toEqual([command, 'deny']);
    }
    for (const command of [
      'git stash',
      'git stash push -u -m "wip-55"',
      'git stash list',
      'git stash apply abc123',
      'git checkout -b feature/x',
      'git checkout feature/x',
      'git checkout v1.2',
      'git switch -c feature/x',
      'git switch main',
      'grep -rn unlink GitMobile',
      'bun -e "require(\'fs\').unlinkSync(p)"',
    ]) {
      expect([command, coordinatorBash(command)]).toEqual([command, 'allow']);
    }
  });

  test('push и orca кроме чтения — deny воркеру, allow координатору', () => {
    for (const command of [
      'git push',
      'git push origin mrakoff/lsdgm-99-work',
      'git -C . push',
      'git -c push.default=current push',
      'orca worktree rm --worktree id:x --force',
      'orca linear status set LSDGM-99 --to Done',
      'orca terminal send --terminal t1 --text hi',
      'git status && orca agent launch --agent claude',
    ]) {
      expect([command, workerBash(command)]).toEqual([command, 'deny']);
      expect([command, coordinatorBash(command)]).toEqual([command, 'allow']);
    }
  });

  test('воркеру: чтение orca, коммит и соседние формы — allow', () => {
    for (const command of [
      'orca linear issue LSDGM-99 --full',
      'orca linear issue LSDGM-98 --comments --json',
      'orca worktree current --json',
      'git commit -m "fix: orca terminal title after push"',
      'git log origin/main..HEAD',
      'git rm GitMobile/Old.swift',
      'docker run --rm image',
    ]) {
      expect([command, workerBash(command)]).toEqual([command, 'allow']);
    }
  });

  test('rm воркера: только свой воркспейс, /tmp, derived data', () => {
    for (const command of [
      'rm /tmp/xcodebuild-99.log',
      'rm build.log',
      'rm "GitMobile/Old File.swift"',
      'cd GitMobile && rm Old.swift',
      `rm ${Path.join(Os.homedir(), 'orca/glab-ios-derived-99/x.log')}`,
    ]) {
      expect([command, workerBash(command)]).toEqual([command, 'allow']);
    }
    for (const command of [
      'rm ~/.zshrc',
      'rm ../lsdgm-1-work/X.swift',
      'cd /Users && rm x',
      'cd && rm notes.txt',
      'rm $HOME/x',
      'ls *.log | xargs rm',
      '/bin/rm /etc/hosts',
      `rm ${Path.join(Os.homedir(), 'orca/glab-ios/GitMobile/X.swift')}`,
    ]) {
      expect([command, workerBash(command)]).toEqual([command, 'deny']);
    }
    expect(coordinatorBash('rm ~/notes.txt')).toBe('allow');
  });
});

describe('guard-agent-bash', () => {
  test('read-only команды разрешены', () => {
    expect(decideAgentBash(input('git log --oneline -5')).kind).toBe('allow');
    expect(decideAgentBash(input('ls GitMobile')).kind).toBe('allow');
    expect(decideAgentBash(input('grep -rn "ProviderError" GitMobile')).kind).toBe('allow');
    expect(decideAgentBash(input('xcodebuild -version')).kind).toBe('allow');
  });

  test('мутирующие команды запрещены', () => {
    expect(decideAgentBash(input('echo x > /tmp/f')).kind).toBe('deny');
    expect(decideAgentBash(input('git branch -D feature/x')).kind).toBe('deny');
    expect(decideAgentBash(input('orca linear status set LSDGM-27 --to Done')).kind).toBe('deny');
    expect(decideAgentBash(input('xcodebuild -scheme GitMobile test')).kind).toBe('deny');
  });
});

describe('guard-agent-launch', () => {
  const launch = (subagent_type: string, prompt: string) => decideAgentLaunch({ tool_input: { subagent_type, prompt } });

  test('универсальный агент с правкой кода в воркспейсе — deny', () => {
    expect(launch('general-purpose', 'Реализуй тикет в воркспейсе /Users/andrei/orca/workspaces/glab-ios/x, коммит не делай').kind).toBe('deny');
    expect(launch('', 'implement the feature in the worktree').kind).toBe('deny');
  });

  test('ресёрч и роли — allow', () => {
    expect(launch('general-purpose', 'Найди, где в проекте создаётся Live Activity').kind).toBe('allow');
    expect(launch('researcher', 'Реализуй сравнение в воркспейсе').kind).toBe('allow');
    expect(launch('Explore', 'worktree commit fix').kind).toBe('allow');
  });
});
