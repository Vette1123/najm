# Every suggestion in the list, and the Noctty sync onto Zig 0.17.1

## What

- Typing in PowerShell lists every matching history entry (up to 50, the most
  PSReadLine holds) in as many rows as the pane fits. Before: 10.
- Merged Noctty main 1f9dd7642, which moves the tree to Zig 0.17.1. Najm's own
  files (bidi, the menus, the theme editor, the pane label) were ported.
- Details: `docs/agents/log/shell-integration.md`, SUGGESTION-LIST-01.

## Mistakes

- The predictor's registration sat in a silent `catch`, so the first red test
  only said "10 rows". The cause was a missing `netstandard` reference. Print
  the swallowed exception first.
- The first warm-up called the matcher before PSReadLine had read a line, when
  its history is still null.
- The merge compiled in my head, not in CI: a duplicate `const alloc`, a name
  upstream had removed (`bg`) and an array `**` that 0.17 no longer parses all
  sat in lines the merge took from both sides without a conflict. After a
  merge, read each Najm hunk against the new upstream function around it.

## What worked

- A test that drives a real pwsh under ConPTY, with stock PSReadLine as the
  negative control, and matches spread among 20,000 other history lines.
