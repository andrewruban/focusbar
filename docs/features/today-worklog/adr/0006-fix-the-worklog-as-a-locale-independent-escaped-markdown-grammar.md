---
status: Accepted
owner: "Andrii R"
reviewers: []
updated_at: "2026-12-17"
feature_size: "M"
ticket: "today-worklog"
---

# 0006 — Fix the worklog as a locale-independent, escaped Markdown grammar

- **Status:** Accepted
- **Date:** 2026-12-17
- **Deciders:** the SAD's author, under the owner's standing instruction of 2026-12-17 to take the
  recommended option. Not individually reviewed by the owner (Andrii R).

## Context

`focusbar_v1_plan.md` R14 asks for a format that is "stable and human-readable". Spec AC-09 requires
identical bytes for identical sessions whatever the Mac's language or region; AC-11 requires that
text the Engineer typed stays on one line and reads literally once rendered; AC-06 requires the
Today view to write times and durations exactly as the worklog does. The spec shows the intended
shape and leaves the grammar to design.

## Decision drivers

- Quality goal 2 and spec §6: 0 differing bytes across 3 region settings, pinned by a snapshot test.
- Spec AC-11 and §6.1: user text must not create structure or a link with a hidden target.
- Spec AC-11: a plain web address stays as typed.
- Changing the format after release breaks whatever the Engineer has built around it, so the grammar
  is expensive to revisit.

## Considered options

1. **A fixed list grammar with backslash escaping of inline Markdown characters.**
2. **The same grammar, stripping the characters instead of escaping them** — clean as plain text,
   but the worklog no longer says what the Engineer typed.
3. **A Markdown table**, one row per session — tidy when rendered, unreadable as plain text, and a
   single unescaped pipe breaks the whole table.
4. **Locale-aware dates, times and durations** — friendlier on screen, but the text then differs
   between two Macs and cannot be pinned by one snapshot.

## Decision outcome

**Chosen:** Option 1.

```text
## Worklog — <yyyy-MM-dd>
<blank>
- Focus time: <dur>
- Sessions: <n> · Pomodoros: <n>
- Overtime: <dur> (included in focus time)        or  (not included in focus time)
- Note: today's figures may be incomplete.        only when the day is incomplete
<blank>
- <HH:mm> · <dur>[ +<dur> overtime] — <title>[ — <note>]      one per session, oldest first
```

- The text ends with a single line feed; line endings are line feeds.
- `<yyyy-MM-dd>` and `<HH:mm>` are written in the Gregorian calendar with the fixed `en_US_POSIX`
  locale and the Mac's current time zone, 24-hour, zero-padded.
- `<dur>` is whole minutes: `<m>m` below one hour, otherwise `<h>h <mm>m` with two-digit minutes
  (`1h 05m`). Zero is `0m`.
- On a session line the first `<dur>` is the focus portion; `+<dur> overtime` appears only when the
  displayed overtime is at least one minute.
- `<title>` is the trimmed focus intent, or `Untitled`. The note part is omitted when there is no
  note.
- **Escaping user text.** Every run of white space, line breaks included, becomes one space. Then
  each of these ten characters is preceded by a backslash: `` \ ` * _ [ ] < > ~ & ``. Line-start
  constructs (heading, list, quote) need no escaping because user text never starts a line.
- **Web addresses.** A white-space-delimited token that begins with `http://` or `https://` and
  contains none of `` \ ` * [ ] < > `` is written unchanged, so underscores, tildes and ampersands
  inside an address survive. A token that does contain one of those is escaped like any other text,
  which is what prevents a link with a hidden target.
- The Today view shows the same `<HH:mm>` and `<dur>` strings and the same trimmed title and note,
  without the escaping — it displays plain text, not Markdown.

## Consequences

**Positive**
- One snapshot fixture pins the whole grammar; one escaping function carries the injection defence.
- The output reads acceptably as plain text and renders as a two-part list.

**Negative**
- Backslashes are visible where the worklog is pasted as plain text (spec AC-11 accepts this).
- A fixed 24-hour time and ISO date will look foreign to an Engineer whose Mac uses another
  convention.
- If a start time is ever recorded, a line would gain a range and the grammar would change — the
  stability promise holds only for as long as the recorded data does not grow.

**Neutral**
- The ten-character set covers the inline constructs of CommonMark and the common GitHub
  extensions. A renderer with other inline syntax could still interpret something; the set can be
  extended, and extending it is a format change that the snapshot test will make visible.

## As built (amended in review, 2026-12-17)

The grammar above stands except for the two rules on user text, which the review of 2026-12-17
showed did not deliver spec AC-11. The amended rules are what `WorklogFormatter.escape` does and
what `WorklogEscapingTests` and the snapshot fixture pin.

- **Everything is decided per Unicode scalar** — folding white space, splitting the text into
  words, and escaping. Each of the ten characters is preceded by a backslash wherever
  its scalar occurs. The first implementation compared whole Swift `Character`s, and Swift joins
  `*` with a following variation selector, joiner or combining mark into one `Character` — so the
  keycap emoji `*️⃣`, or a `*` followed by an invisible joiner, went out unescaped and rendered as
  emphasis. Round 2 of the same review found the same class in white-space folding: a "prepend"
  character (U+0600) is joined with the space after it, the space was not folded or split on, and
  it ended up inside an address's brackets.
- **A plain web address is written between angle brackets: `<https://…>`.** Not unchanged, as
  "Web addresses" above says. A bare address reads as typed only where the renderer links bare
  addresses; elsewhere `…/blob/main/__init__.py` renders "init" in bold. Between angle brackets
  no emphasis and no backslash escape is read, nothing inside is changed (the address stays usable when the text is
  pasted as plain text), and the link's target is its visible text. The decision driver "a plain
  web address stays as typed" is met for the rendered text; spec AC-11 was reworded accordingly.
- **What counts as a plain address** gained three exclusions besides `` \ ` * [ ] < > ``: a control
  character, white space (which word-splitting already rules out), and anything shaped like a character reference (`&copy;`, `&#42;`, `&#x2A;`), which a
  renderer decodes even inside a link. A token with any of them is escaped like any other text.
- **Trailing sentence punctuation** — a run of `. , ; : ! ?` at the end of the token — is written
  after the closing bracket, so "see https://a.test/x." links to the address.

The "Neutral" note above, that the ten characters cover CommonMark's inline constructs, held only
with these amendments. This is a format change made before the first release of the format; the
snapshot fixture changed with it.

Not checked: the output was not run through a Markdown renderer. The rules follow from the
CommonMark specification's definitions of backslash escapes and autolinks.

## Links

- Spec: [[../spec.md]] US-03, US-07; AC-06, AC-07, AC-09, AC-11, AC-13, AC-14; §8 (rounding)
- SAD: [[../sad.md]] §8
- Related ADR: [[0005-keep-aggregation-and-formatting-as-pure-app-layer-types]]
