# Text changes skip the Zig suite

## What
Najm CI ran the whole Zig suite for changes that only touched `lessons/`, `plans/`, `docs/` or
`release-notes/`. Those paths are now ignored on pushes and PRs. No Zig code or build file reads
them. `upload-artifact` moved to v7.

## Mistakes
- The first suspect was the Zig cache: setup-zig empties it above 2 GB, and a full run ends at
  2,147,909,095 bytes, 425 KB over. It looked like the cause of every slow run. It is not: over
  12 runs the suite took 6.5-8.3 times as long as the build step on an empty cache and 6.8-7.6
  times on a warm one. The gap between runs is the speed of the runner. The cache stays as it is.

## What worked
Dividing by a second step of the same job, which cancels out a slow or fast runner.

## Rules
- Compare CI times as a ratio inside one job, never as seconds between two runs.
- A new folder of text goes into both `paths-ignore` lists of `najm-ci.yml`.
