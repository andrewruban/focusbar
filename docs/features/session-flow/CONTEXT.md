---
status: Living
updated_at: "2026-09-16"
---

# Domain Context — session-flow

## Glossary

- Chained focus — focus-сесія, розпочата через startNext() або autoStartNextFocus/autoStartBreak (не вручну start() з .idle); успадковує focus intent від попереднього focus на app-шарі, бо заморожений startNext() не приймає title безпосередньо. NOT manually-started focus (з .idle через start(), отримує title безпосередньо від движка).
- Focus intent — опційна однорядкова назва завдання, яку користувач може вказати перед початком focus-сесії; зберігається як FocusSession.title та Snapshot.title в замороженому FocusCore. NOT post-session note (той записується після завершення й описує результат, а не намір).
- Live completion — FocusSession, емітований поки додаток активно працював у реальному часі (звичайний шлях). NOT reconciled completion.
- Post-session note — опційний однорядковий текст про те, що виконано, який користувач може додати після завершення focus-сесії; зберігається в app+persistence-шарі, НЕ в замороженому FocusCore. NOT focus intent (той вводиться до старту й описує намір, а не результат).
- Reconciled completion — FocusSession, матеріалізований заднім числом через TimerEngine.reconcile() при relaunch або wake-from-sleep, для сесії, яка завершилась поки додаток її не спостерігав. За нею НЕ взагалі не спрацьовують сповіщення/звук. NOT live completion.
- Recent-task history — локальний, обмежений 20-ма останніми унікальними (case-insensitive) записами список назв focus intent, що живить автодоповнення при вводі нового intent. NOT session history / worklog (повний журнал завершених сесій з Today view, Місяць 5 — цей термін лише список текстових назв для autocomplete).

