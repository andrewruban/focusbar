# FocusBar — Technical Report — Part 4 (code chunk 2 of 5)

> **This part carries no separate narrative.** It is one of five sized code chunks archived for
> `v0.3.0` — **"Settings presets"** — because the feature's full diff (43 files, +8,314/−113) was
> too large to read as a single ~15–20-page chunk. The complete narrative — executive summary,
> acceptance criteria, architecture, testing, independent review, verification, release status,
> evidence index, known issues — lives in **one place**: [`../part3/exports/full-report.md`](../part3/exports/full-report.md),
> whose header indexes all five chunks (parts 3–7) with their file lists and sizes.
>
> **This chunk's content:** [`../15-patch.md`](../15-patch.md) (the patch map) and
> [`../diffs/code.diff`](../diffs/code.diff) (the raw diff, 1,618 lines / ~16 A4 pages) — the seven
> pre-existing `App/FocusBar` production files this feature extended: `FocusBarApp.swift`
> (`resolveLaunchStores`, the AC-12 fix), `SessionController.swift` (the AC-06/AC-07 freeze group),
> `SessionPersistenceCoordinator.swift` (the AC-02/AC-04b/AC-10 settings extension), and three
> smaller popover-side hooks.
>
> Why split this way rather than duplicate the narrative five times: a report repeated five times
> with only its code section swapped would drift (the AC table, review-round account, and release
> status are already accurate once, in `part3`) and would violate `docs/conventions/part-reports.md`
> §"§5 is the point" — curated code is meant to be read alongside its narrative, not detached from
> it. Splitting only the **archived, complete** diff — while keeping the **curated, narrative**
> reading in one report — keeps both halves honest: `part3`'s §5 still embeds the actual highlights
> from every chunk, and each chunk here is the complete record for its slice, not a redundant copy.
