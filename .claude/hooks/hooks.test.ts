import { describe, expect, test } from 'bun:test';
import { isAllowedInMain, decideEdit } from './guard-edit';
import { isFullXcodebuildTest, decideBash } from './guard-bash';
import { decideAgentBash } from './guard-agent-bash';
import { decideAgentLaunch } from './guard-agent-launch';

const input = (command: string, overrides: Record<string, unknown> = {}) =>
  ({ tool_input: { command, ...overrides } }) as never;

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
    expect(decideEdit({ cwd: '/tmp', tool_input: { file_path: '/tmp/x.swift' } })).toEqual({ kind: 'allow' });
    expect(
      decideEdit(
        { cwd: '/tmp/anywhere', tool_input: { file_path: '/Users/andrei/orca/workspaces/glab-ios/w1/GitMobile/X.swift' } },
        () => undefined,
      ),
    ).toEqual({ kind: 'allow' });
  });

  test('decideEdit: код в main-дереве — deny', () => {
    const d = decideEdit({ cwd: '/Users/andrei/orca/glab-ios', tool_input: { file_path: '/Users/andrei/orca/glab-ios/GitMobile/X.swift' } }, () => '/Users/andrei/orca/glab-ios');
    expect(d.kind).toBe('deny');
    if (d.kind === 'deny') {
      expect(d.reason).toContain('GITMOBILE_HOOKS=off');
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
