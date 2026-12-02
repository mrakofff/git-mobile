import { ALLOW, type Decision, type HookInput, runHook } from './lib';

/**
 * PreToolUse Bash для субагентов-ролей (.claude/agents/*): read-only
 * allowlist — исследователь/аналитик/архитектор код не правят, воркспейс
 * им не нужен (см. .claude/docs/team.md).
 */

const BASH_READONLY_PATTERNS = [
  '^ls\\b',
  '^cat\\b',
  '^head\\b',
  '^tail\\b',
  '^wc\\b',
  '^grep\\b',
  '^rg\\b',
  '^find\\b',
  '^sed\\s+-n\\b',
  '^awk\\b',
  '^file\\b',
  '^stat\\b',
  '^du\\b',
  '^df\\b',
  '^tree\\b',
  '^which\\b',
  '^git (status|log|diff|show|rev-parse|blame|ls-files|describe|grep)\\b',
  '^echo\\b',
  '^pwd\\b',
  '^date\\b',
  '^env\\b',
  '^ps\\b',
  '^uname\\b',
  '^xcrun simctl list\\b',
  '^xcodebuild -version\\b',
];

// Перенаправление/tee — запись файла даже «читающей» командой (echo x > f).
const WRITES = /(^|\s)>+|\btee\b/;
// Мутирующие режимы читающих команд: find -delete/-exec, git branch -D и т.п.
const MUTATING_FLAGS = /\s(-delete|-exec\b|-execdir\b|\bd\b|\bD\b|\bdd\b|--prune\b)\b/;

const isReadOnly = (command: string): boolean =>
  !WRITES.test(command) &&
  !MUTATING_FLAGS.test(command) &&
  BASH_READONLY_PATTERNS.some((pattern) => new RegExp(pattern).test(command.trim()));

export function decideAgentBash(input: HookInput): Decision {
  const command = input.tool_input?.command;
  if (typeof command !== 'string') {
    return ALLOW;
  }
  if (isReadOnly(command)) {
    return ALLOW;
  }
  return {
    kind: 'deny',
    reason:
      'Субагенту-роли доступен только read-only Bash (ls/cat/grep/rg/find/git log|diff|show и т.п.). ' +
      'Мутирующие команды (запись файлов, коммиты, сборка, orca-вызовы, установка пакетов) — не роль субагента.',
  };
}

if (import.meta.main) {
  await runHook(decideAgentBash);
}
