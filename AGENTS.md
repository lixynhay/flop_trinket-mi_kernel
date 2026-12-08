## Обязательные правила работы с кодом

Это не рекомендации, а обязательный порядок действий для любого агента
(включая субагентов) в этом репозитории.

### 1. Перед чтением кода — Graphify

**ПЕРЕД тем как читать исходные файлы (`.c`, `.h`), ОБЯЗАТЕЛЬНО используй Graphify
(`graphify query` или `graphify explain`), чтобы понять архитектуру и связи.
Не читай файлы целиком, если можно получить контекст из графа.**

Порядок:

1. `graphify query "<вопрос>"` — обзор подграфа по теме.
2. `graphify explain "<символ>"` — узел, его сообщество и связи.
3. `graphify path "<A>" "<B>"` — как связаны две сущности.
4. Только после этого — `read` / `grep`, и только тех строк, на которые указал граф.

Граф: `graphify-out/graph.json` (126 МБ, локальный, в git не коммитится —
см. `.gitignore`). Покрытие графа ограничено подсистемами:

- `drivers/net/wireless/` — Wi-Fi драйверы (mt76, rt2800, ath9k, rtl8xxxu,
  rtl8812au/88XXau, rtl8188eu)
- `net/mac80211/`, `net/wireless/` — ядро Wi-Fi
- `drivers/kernelsu/` — KernelSU Next
- `fs/` — SUSFS и файловые операции

Если вопрос про код **вне** этих подсистем, граф по нему пуст — тогда обычный
поиск, без имитации graphify-запроса.

### 2. Перед работой с внешним API — Context7

**ПЕРЕД тем как писать или модифицировать код, который использует внешние API
(KernelSU Next, SUSFS, метеорологические библиотеки), ОБЯЗАТЕЛЬНО используй
Context7 (`resolve-library-id` и `query-docs`), чтобы получить актуальную
документацию. Не полагайся на данные из твоего обучения.**

Порядок:

1. `resolve-library-id` — получить Context7 ID вида `/org/project`.
2. `query-docs` — задать конкретный вопрос (не более 3 вызовов на один вопрос).
3. Если Context7 недоступен, не нашёл библиотеку или вернул ошибку — сказать
   об этом прямо и указать, что именно не проверено. Не выдумывать API по памяти.

Уточнение по границам: для кода, который лежит **в этом дереве** (KSU, SUSFS,
драйверы), источник истины — сам код и его заголовки. Context7 применяется к
внешним/версионируемым API и к вопросам «как это должно работать по документации».

### 3. Документация — только проверенные факты

**[СТРОГОЕ ПРАВИЛО]** Любое техническое утверждение в документации (README,
`docs/`, отчёты) должно быть подтверждено выводом команды (`grep`, `nm`,
`objdump`, `file:line`). Запрещено писать «по памяти» о том, как работает код в
этом репозитории. Если факт не проверен командой — его нельзя включать в
документацию.

Практически это значит: цитата `file:line` берётся из вывода команды, а не
набирается руками; утверждение вида «X не трогает Y» проверяется чтением
файла, а не памятью; при переносе факта из старого отчёта он перепроверяется,
потому что код с тех пор мог измениться.

## graphify

This project has a knowledge graph at graphify-out/ with god nodes, community structure, and cross-file relationships.

When the user types `/graphify`, use the installed graphify skill or instructions before doing anything else.

Rules:
- When graphify-out/graph.json exists, run `graphify query "<question>"` before your first grep, search or source-file read for a codebase question, and put this rule in every subagent prompt that explores code. Read raw files only for lines the graph or an earlier read already located. Use `graphify path "<A>" "<B>"` for relationships and `graphify explain "<concept>"` for focused concepts. When the answer is under a Markdown heading, `graphify section "<heading>"` prints that section's text, so the .md need not be opened. These return a scoped subgraph, usually much smaller than GRAPH_REPORT.md or raw grep output.
- Dirty graphify-out/ files are expected after hooks or incremental updates; dirty graph files are not a reason to skip graphify. Only skip graphify if the task is about stale or incorrect graph output, or the user explicitly says not to use it.
- If graphify-out/wiki/index.md exists, use it for broad navigation instead of raw source browsing.
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context.
- After modifying code, run `graphify update .` to keep the graph current (AST-only, no API cost).
- graphify-out/graph.json is intentionally NOT committed: at 126 MB it exceeds
  GitHub's 100 MB per-file limit and is rebuilt from source in ~1 minute. Do not
  try to add it to git and do not treat its absence as a missing graph.
