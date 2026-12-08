# Noctty sync to bb74e9ece (Ghostty 1.4.0 core), Right/Middle click in Settings

## What

Merged 1167 Noctty commits (PR #32), 14 conflicted files. Added Settings >
Terminal rows for `right-click-action` and the new `middle-click-action`
(PR #33). Release notes for 1.0.19.

## Mistakes

- The first draft of the `Surface.zig` resolution kept Najm's
  `linkOpensOnRelease(self.mouse.mods, self.hasSelection())` inside upstream's
  new `released:` block. That block holds `renderer_state.mutex`, and
  `hasSelection()` takes the same lock, which is not recursive, so every left
  release over a link would have deadlocked. Caught by reading
  `hasSelection` before committing. The gate now reads
  `self.io.terminal.screens.active.selection != null` directly.
- The middle-click help text first said "pastes the clipboard", which would
  have added a hit to the Settings search test that counts `"clipboard"`
  matches. Reworded before pushing.

## What worked

- Checking `git show HEAD:` and `MERGE_HEAD:` hashes of `integration.ps1`
  against the two pins showed the merged script matches neither, so the pin
  took the merged file's hash, not either side's.
- Date-sorting the conflicting log entries instead of a blind union kept the
  logs' newest-first order.

## Rules

- A resolution that moves Najm code into an upstream locked block checks
  every call in it for a lock of its own.
- New Settings keywords and help text are checked against the
  `typeSearch(settings, "...")` queries the tests count.
