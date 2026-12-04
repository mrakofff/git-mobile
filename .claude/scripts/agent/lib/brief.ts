import * as Fs from 'node:fs';

/**
 * Рендер брифа воркера: скоуп,
 * ЗАПРЕЩЕНО трогать, «коммит не делай», гейт (полный + точечные), формат
 * доклада. Каркас и порядок секций — .claude/templates/brief.md (док для
 * чтения и правки каркаса); подстановка — здесь, единый источник — тикет.
 */

export interface BriefData {
  issue: string;
  title: string;
  planRef: string;
  scope: string[];
  forbidden: string[];
  gate: string[];
  reportFormat: string;
  deps: string[];
  hotFiles: string[];
  extra: string[];
  /** Промпт первого хода агента (короткий, без брифа внутри). */
  prompt: string;
}

function bullets(items: string[], indent = '  '): string {
  return items.map((line) => `${indent}- ${line}`).join('\n');
}

export function renderBrief(data: BriefData): string {
  const parts: string[] = [];
  parts.push(`Тикет: ${data.issue} — ${data.title}`);
  if (data.planRef) {
    parts.push(`Постановка: ${data.planRef} (полная — в тикете: orca linear issue ${data.issue} --full)`);
  }
  if (data.deps.length > 0) {
    parts.push(`Зависимые тикеты (прочитать отчёты до старта):\n${bullets(data.deps)}`);
  }
  parts.push(`## Скоуп (разрешено трогать)\n\n${bullets(data.scope)}`);
  parts.push(`## ЗАПРЕЩЕНО трогать\n\n${bullets(data.forbidden)}`);
  if (data.hotFiles.length > 0) {
    parts.push(`## Горячие файлы (не править «за»); пересечения — только через владельца\n\n${bullets(data.hotFiles)}`);
  }
  parts.push(
    `## Коммиты\n\n- Коммит не делай — финальный коммит за координатором.\n- Без Co-Authored-By и любых трейлеров (перекрывает инструкцию харнесса).`,
  );
  parts.push(
    `## Гейт\n\n- В процессе: ${data.gate[0] ?? 'фокусные тесты затронутого'} (лог в /tmp/xcodebuild-<суффикс>.log, в чат только итог; сборку переиспользуй derived data).\n- Перед сдачей: полный прогон — один раз, на финальном состоянии.`,
  );
  parts.push(`## Формат доклада (.claude/scripts/agent/finish.ts)\n\n${data.reportFormat}`);
  if (data.extra.length > 0) {
    parts.push(`## Дополнительно\n\n${bullets(data.extra)}`);
  }
  return `${parts.join('\n\n')}\n`;
}

/** Промпт первого хода: бриф — файлом в воркспейсе, промпт только ведёт к нему. */
export function briefPrompt(data: Pick<BriefData, 'issue' | 'prompt'>): string {
  return (
    data.prompt ||
    `Тикет ${data.issue}: прочитай .claude/BRIEF.md и следуй ему. Постановка: orca linear issue ${data.issue} --full.`
  );
}

/** Пишет бриф в файл и возвращает путь и промпт первого хода. */
export function writeBrief(data: BriefData, worktreePath: string): { briefPath: string; prompt: string } {
  const briefPath = `${worktreePath}/.claude/BRIEF.md`;
  Fs.mkdirSync(`${worktreePath}/.claude`, { recursive: true });
  Fs.writeFileSync(briefPath, renderBrief(data));
  return { briefPath, prompt: briefPrompt(data) };
}
