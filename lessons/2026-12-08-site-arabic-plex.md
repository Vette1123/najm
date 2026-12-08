# Arabic pages in IBM Plex Sans Arabic

## What

`ar/` now sets Arabic in IBM Plex Sans Arabic (self-hosted, Google's arabic
subset, static 400/500/600, about 43 KB each), so both languages share the Plex
family. The face is scoped by `unicode-range` and named only in the
`html:lang(ar)` stack, and only Arabic pages preload it. The "العربية" nav link
now carries `dir="rtl"` as well as `lang="ar"`. Site tests check that Arabic
pages preload the face, English pages do not, and the stylesheet names it
nowhere outside `@font-face` and the `:lang(ar)` rule.

## Mistakes

- `impeccable font-fetch` only pulls the latin and latin-ext subsets, so its
  "IBM Plex Sans Arabic" download held no Arabic glyphs. The Arabic files came
  from the Google Fonts CSS2 API's `/* arabic */` blocks instead.
- Putting the Arabic face in the body stack would have made every English page
  download it for the one "العربية" nav word. It stays in the `:lang(ar)` rule,
  which matches `html`/`body` only, not that link.

## What worked

- A headless Chrome probe over CDP (Node's built-in WebSocket, no Playwright)
  read the downloaded font files, the loaded faces and each Arabic block's
  computed direction on `/` and `/ar/`: no Arabic files on `/`, every Arabic
  block computes `rtl` on both pages.
- Each new assertion was run red (English page preloading the face, `ar/`
  missing it, the face leaking into the body stack) before it counted.

## Rules

- Arabic web fonts come from the Google CSS2 `arabic` subset, not
  `font-fetch`.
- A new Arabic face goes in `html:lang(ar)` only; the site test enforces it.
