import * as Path from 'node:path';
import { ALLOW, type Decision, type HookInput, isWorkerWritable, mainTreeRoot, runHook, workerRoot } from './lib';

/**
 * PreToolUse Edit/Write/NotebookEdit. Воркер (сессия в orca-воркспейсе)
 * пишет только в свой воркспейс, /tmp и derived data. В main-дереве
 * разрешены только доки процесса (правка кода идёт в дочернем
 * orca-воркспейсе, см. .claude/docs/process/workspaces.md); вне
 * репозитория — без ограничений.
 */

const ALLOWED_ROOT_FILES = new Set(['README.md', 'AGENTS.md', 'CLAUDE.md']);
const ALLOWED_MAIN_PREFIX = '.claude/';

export function isAllowedInMain(relPath: string): boolean {
  if (ALLOWED_ROOT_FILES.has(relPath)) {
    return true;
  }
  // Координационная инфраструктура (хуки, шаблоны, agents, docs, settings) —
  // правится координатором в main; это не продуктовый код приложения.
  return relPath.startsWith(ALLOWED_MAIN_PREFIX);
}

export function decideEdit(
  input: HookInput,
  resolveMainRoot: (path: string) => string | undefined = mainTreeRoot,
  resolveWorkerRoot: (input: HookInput) => string | undefined = workerRoot,
): Decision {
  const target = input.tool_input?.file_path ?? input.tool_input?.notebook_path;
  if (typeof target !== 'string' || target === '') {
    return ALLOW;
  }
  const absolute = Path.resolve(input.cwd ?? process.cwd(), target);
  const worker = resolveWorkerRoot(input);
  if (worker !== undefined) {
    return isWorkerWritable(absolute, worker)
      ? ALLOW
      : {
          kind: 'deny',
          reason:
            `Запись в ${absolute} запрещена: воркер пишет только в свой воркспейс (${worker}), /tmp и ~/orca/glab-ios-derived*. ` +
            'Нужна правка вне — спроси координатора.',
        };
  }
  const root = resolveMainRoot(absolute);
  if (root === undefined) {
    return ALLOW;
  }
  const relPath = Path.relative(root, absolute);
  if (relPath.startsWith('..') || isAllowedInMain(relPath)) {
    return ALLOW;
  }
  return {
    kind: 'deny',
    reason:
      `Правка ${relPath} в main-дереве запрещена: код правит только воркер в дочернем orca-воркспейсе. ` +
      'Запусти его через /start (LSDGM-N) или правь в существующем воркспейсе. ' +
      'В main разрешены только .claude/**, README.md, AGENTS.md, CLAUDE.md. ' +
      'Ручная работа владельца: GITMOBILE_HOOKS=off.',
  };
}

if (import.meta.main) {
  await runHook((input) => decideEdit(input));
}
