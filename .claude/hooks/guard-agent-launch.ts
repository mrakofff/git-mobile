import { ALLOW, type Decision, type HookInput, runHook } from './lib';

/**
 * PreToolUse Agent: кодо-пишущий воркер не запускается in-process (Agent tool) —
 * только через /start в воркспейсе (workspaces.md, инцидент LSDGM-33). Ловит
 * универсальные типы агентов, чей промпт говорит о воркспейсе и правке кода.
 * Ресёрч-роли (.claude/agents/*, Explore, Plan) не затрагиваются.
 */

const GENERIC_TYPES = new Set(['', 'general-purpose', 'claude', 'fork']);
const WORKSPACE = /\/orca\/workspaces\/|воркспейс|worktree/i;
const CODE_WORK = /коммит|commit|реализу|implement|правк[аиу]|исправ|\bfix\b|\bedit\b/i;

export function decideAgentLaunch(input: HookInput): Decision {
  const type = String(input.tool_input?.subagent_type ?? '').trim().toLowerCase();
  const prompt = String(input.tool_input?.prompt ?? '');
  if (!GENERIC_TYPES.has(type) || !WORKSPACE.test(prompt) || !CODE_WORK.test(prompt)) {
    return ALLOW;
  }
  return {
    kind: 'deny',
    reason:
      'Кодо-пишущего воркера нельзя запускать через Agent tool: он повиснет раннером в этой сессии, а не в воркспейсе. ' +
      'Запусти его через /start: bun .claude/scripts/agent/start.ts LSDGM-N --model <id> (workspaces.md, coordinator.md §2.0). ' +
      'Ресёрч без правок файлов — Agent tool без упоминания воркспейса/коммитов в промпте. ' +
      'Ручная работа владельца: GITMOBILE_HOOKS=off.',
  };
}

if (import.meta.main) {
  await runHook((input) => decideAgentLaunch(input));
}
