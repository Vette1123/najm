# A built-in Arabic font, tabs named after their folder, and what startup is made of

## What

- Najm carries its own Arabic and Hebrew font, turns Arabic round in full-screen programs that write
  it as typed, and names a tab "najm - pwsh" when its shell set no title.
- `src/os/startup_marks.zig` times each step of a launch, and `scripts/najm-startup-bench.ps1` compares
  builds. CI uploads a release build (`najm-release-build`) to measure on a PC with a GPU.
- Startup itself did not get faster: about 200 of 330 ms is the graphics driver loading.
  Details: `docs/agents/log/renderer.md`, NAJM-STARTUP-DRIVER-01.

## Mistakes

- The driver was moved to a second thread because a small probe showed 20 to 40 ms saved. The real
  build saved nothing: another step waited for the same loader lock. A probe finds the cost, only the
  real build shows the gain.
- The first bench runs had 11 launches on a busy PC and read about twice the real time. Use 25 or more,
  and compare medians of builds launched in turn.
- The timing step was put in CI without asking whether a hosted runner has a GPU. It has none.
- The Arabic screenshots set Cascadia as the font, so they passed as evidence for a font they never drew.
- The warm-up first ignored the log's #810 rule. Search the log for the symbol before writing the code.

## What worked

- Timing every step from process creation: it named the slow one at once and showed the time move from
  one step to another.
