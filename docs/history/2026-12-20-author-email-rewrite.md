# 2026-12-20 — author e-mail rewrite

Before this repository was made public, its whole history was rewritten with `git filter-repo` so
that no commit, tag or file carries a personal or work e-mail address: every author, committer and
tagger address, and every occurrence inside file contents (the `From:` lines of the part-report
patches), became `16754503+andrewruban@users.noreply.github.com`. Names, dates, messages, trees and
the order of commits are unchanged; only the addresses — and therefore every commit hash — differ.

- **Every commit hash changed.** [`commit-map-2026-12-20.tsv`](commit-map-2026-12-20.tsv) maps
  each of the 550 old commits to its new one. Commit messages were rewritten by `git filter-repo`
  itself; hashes cited in tracked Markdown, TSV and Swift files were replaced afterwards with the
  new hash at the same length (only tokens that are an unambiguous prefix of an old commit). Two
  references named no commit in the rewritten history and were left as they were: `695ecb3` and a
  CI run id that looked like a hash.
- **Not rewritten:** the `From <hash>` header lines inside `reports/part*/patches/*.patch` and
  `reports/part*/diffs/*.diff`, which `git am` ignores; look them up in the map.
- **Pull requests and CI history.** The repository before the rewrite was renamed
  `andrewruban/focusbar-archive` and kept private; pull requests #1–#18, their reviews and every
  CI run live there. Links of the form "PR #N" in these documents refer to that archive. This
  repository was created new on 2026-12-20 with the rewritten branches and tags.
