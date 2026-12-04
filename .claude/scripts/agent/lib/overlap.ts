import * as ChildProcess from 'node:child_process';
import { scopeSection, fetchIssue, stateClass } from './linear';
import { listWorktrees } from './worktree';

/**
 * Пересечение скоупов перед запуском воркера (перенос из platform; горячие
 * файлы — из git log -300). Скоуп нового тикета
 * сравнивается со скоупами тикетов In Progress живых воркспейсов и с топом
 * горячих файлов репо. Пересечение — предупреждение с перечнем; без явного
 * --allow-overlap запуск не идёт (решение — за владельцем, не у скрипта).
 */

/** Путь/файл, упомянутый в строке скоупа: код в бэктиках или маркеры вида path/*.ts. */
export function pathsInLine(line: string): string[] {
  const found = new Set<string>();
  for (const m of line.matchAll(/`([^`]+)`/g)) {
    found.add(m[1]);
  }
  // Явные пути без бэктиков — вида GitMobile/..., relay/..., docs/....
  for (const m of line.matchAll(
    /(?:^|[\s(])((?:GitMobile|GitMobileTests|GitMobileWidgets|Shared|relay|Configuration|docs|\.claude)\/[\w./-]*[\w*.-]*(?:\.\w+)?)/g,
  )) {
    found.add(m[1]);
  }
  return [...found];
}

/** Коммиты шире порога (релизы, массовые замены, переносы) не считаются: они «греют» все файлы разом. */
const MASS_COMMIT_FILES = 50;

/** Горячие файлы: топ-N по числу правок в последних 300 коммитах (массовые коммиты не в счёт). */
export function hotFiles(repoRoot: string, topN = 30): string[] {
  const proc = ChildProcess.spawnSync('git', ['log', '-300', '--name-only', '--pretty=format:@@'], {
    cwd: repoRoot,
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
  });
  if (proc.status !== 0) {
    return [];
  }
  return topHotFiles(proc.stdout ?? '', topN);
}

/** Разбор вывода `git log --name-only --pretty=format:@@` (`@@` — начало коммита). */
export function topHotFiles(gitLog: string, topN: number): string[] {
  const counts = new Map<string, number>();
  for (const commit of gitLog.split('@@')) {
    const files = commit
      .split('\n')
      .map((line) => line.trim())
      .filter((line) => line.length > 0);
    if (files.length > MASS_COMMIT_FILES) {
      continue;
    }
    for (const file of files) {
      counts.set(file, (counts.get(file) ?? 0) + 1);
    }
  }
  return [...counts.entries()]
    .sort((a, b) => b[1] - a[1])
    .slice(0, topN)
    .map(([file]) => file);
}

export interface ScopeOverlap {
  file: string;
  against: string;
}

/** Пересечение строк скоупа нового тикета со скоупами чужих In Progress. */
export async function scopeOverlaps(issue: string, scopeLines: string[], repoRoot: string): Promise<ScopeOverlap[]> {
  const overlaps: ScopeOverlap[] = [];
  const ownPaths = scopeLines.flatMap(pathsInLine).map(normalizePath);
  if (ownPaths.length === 0) {
    return overlaps;
  }
  // Живые воркспейсы: скоуп их тикетов (In Progress — работа реально идёт).
  const worktrees = await listWorktrees();
  for (const w of worktrees) {
    const linked = w.linkedLinearIssue;
    if (!linked || linked.toUpperCase() === issue.toUpperCase() || w.workspaceStatus !== 'in-progress') {
      continue;
    }
    // Последовательно, не Promise.all: щадим рейтинг Linear API.
    // oxlint-disable-next-line no-await-in-loop -- последовательные запросы Linear ради рейт-лимита
    const other = await fetchIssue(linked);
    if (stateClass(other.state) !== 'started') {
      continue;
    }
    const otherPaths = scopeSection(other.description).flatMap(pathsInLine).map(normalizePath);
    for (const a of ownPaths) {
      for (const b of otherPaths) {
        if (pathsIntersect(a, b)) {
          overlaps.push({ file: a, against: `${linked} (воркспейс ${w.displayName})` });
        }
      }
    }
  }
  // Горячие файлы: топ git log -300.
  const hot = hotFiles(repoRoot);
  for (const a of ownPaths) {
    for (const h of hot) {
      if (pathsIntersect(a, normalizePath(h))) {
        overlaps.push({ file: a, against: `горячий файл ${h}` });
      }
    }
  }
  return dedupeOverlaps(overlaps);
}

function normalizePath(p: string): string {
  return p.replace(/^\.\//, '').replace(/\/$/, '');
}

/** Строчное пересечение путей: точное совпадение, вложенность или glob-суффикс `/**`/`*`. */
export function pathsIntersect(a: string, b: string): boolean {
  if (a === b) {
    return true;
  }
  const globAt = (p: string) => p.replace(/\/?\*\*?$/, '');
  const ga = globAt(a);
  const gb = globAt(b);
  if (ga !== a && (b.startsWith(`${ga}/`) || b === ga)) {
    return true;
  }
  if (gb !== b && (a.startsWith(`${gb}/`) || a === gb)) {
    return true;
  }
  return a.startsWith(`${b}/`) || b.startsWith(`${a}/`);
}

function dedupeOverlaps(list: ScopeOverlap[]): ScopeOverlap[] {
  const seen = new Set<string>();
  const out: ScopeOverlap[] = [];
  for (const o of list) {
    const key = `${o.file}\u0000${o.against}`;
    if (!seen.has(key)) {
      seen.add(key);
      out.push(o);
    }
  }
  return out;
}

/** Скоуп тикета — строки секции «Скоуп» (загружает тикет). */
export async function fetchScope(issue: string): Promise<string[]> {
  const ticket = await fetchIssue(issue);
  return scopeSection(ticket.description);
}
