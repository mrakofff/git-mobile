# Задача: диплинк на джобу GitLab + системная share-кнопка

**Статус:** in-progress (2026-11-22). Повод: ссылка вида
`gitlab.com/low-skilled-developers/platform/domains/media/-/jobs/18239677668`
сейчас открывается как unsupported.
**Создана:** 2026-11-22

+++ ### Часть 1: диплинк `/-/jobs/<id>`

- Парсер (`SharedDeepLink`/`GitLabDeepLinkParser`): новый target
  `.job(pathWithNamespace, jobID)` для `/-/jobs/<id>` (id положительный).
- Resolver: загрузить проект, затем джобу `GET /projects/:id/jobs/:id`
  (модель уже есть: `GitLabPipelineJob`; эндпоинт добавить рядом с
  `jobPath`) → `GitLabNativeRoute.pipeline` на пайплайн этой джобы
  (`job.pipeline.id`) c авто-открытием джобы. Механизм передачи: минимальный
  (например `GitLabPipelineRoute` + focus-jobID как в `focusStageIndex`,
  который уже доезжает до `GitLabPipelineDetailView`). Экран джобы —
  существующий `GitLabJobTraceView`, открыть той же навигацией, что и по
  тапу. Если джоба не найдена/пайплайн удалён — понятная ошибка, а не падение.
- Учесть: у GitHub такая форма ссылок не существует (там свой парсер);
  тесты парсера/resolver'а/сборки.

+++ ### Часть 2: системный share ссылок

Share-кнопка — системный шэр (`ShareLink(item: url)`, иконка
`square.and.arrow.up`), не копирование в буфер. Добавить там, где есть
`safeWebURL`/`webURL` и share ещё нет (никаких дублей):
- деталь пайплайна (`GitLabPipelineDetailView`, там есть внешняя ссылка,
  share отсутствует);
- экран джобы (`GitLabJobTraceView`, `model.context.webURL`);
- issue и MR — через общий `GitLabResourceDetailToolbarActions`
  (добавить share внутрь компонента, чтобы не дублировать в двух местах);
- экран группы (`GitLabGroupView`), если есть webURL и share нет.
Проект/репо/файл/юзер уже имеют share — не трогать.

+++ ### ЗАПРЕЩЕНО трогать
- GitLab-поведение и тесты; токены из keychain в симулятор; push.

+++ ### Критерии приёмки
- Ссылка на джобу открывает пайплайн с этой джобой (юнит-тесты парсера +
  resolver; по возможности симулятор через DEBUG-фикстуру).
- Share-кнопкиcompile; скриншоты в симуляторе на пайплайне/джобе.
- Точечные тесты; один полный сьют перед вливанием — по готовности.
