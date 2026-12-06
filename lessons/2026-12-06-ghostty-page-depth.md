# Ghostty for Windows page: depth for a real search

## What

`/ghostty-for-windows/` gets the site's search demand ("ghostty windows", "ghostty for windows", "install ghostty windows") but ranked at position 16 with 377 words in `<main>`. It now covers install steps, the hash check, renderer needs, what a Windows user sees, how it differs from Ghostty on macOS and Linux, and has 7 FAQs: 950 words. The title, description, h1 and lede are unchanged, so Search Console keeps tracking the same snippet. `web/tests/site.test.mjs` holds the page to 700 words; it failed at 377 before the copy and passes after.

## Mistakes

- `docs/getting-started.md` is Noctty's upstream text (WinGet, Scoop, Chocolatey, ARM64). Najm ships x64 only, from GitHub releases, so copying from there would have put four false claims on the page. README.md is the source for what Najm ships.
- The first draft used a relative link and a hard-coded repo URL; pages use the `{{base}}` and `{{repo}}` tokens.

## What worked

- Every claim was copied from README.md: requirements, SmartScreen steps, signing, renderer fallback, no telemetry, shell discovery.

## Rules

- A page that ranks 10-20 for its own query needs more answer in `<main>`, not a new title.
- In this fork, `docs/` describes upstream. Najm facts come from README.md.
