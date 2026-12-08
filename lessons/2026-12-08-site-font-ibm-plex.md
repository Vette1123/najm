# Site body font: Geist to IBM Plex Sans

## What

Najm's website (`web/`) dropped Geist, which the design detector lists as an
overused face, for self-hosted IBM Plex Sans (variable, latin subset, 40 KB).
`build.mjs` preloads it, the OFL licence ships beside it, and a site test
checks that every preloaded font and every `@font-face` file exists in the
build and that Geist stays out.

## Mistakes

- The first screenshot came from a `file://` load and showed an unstyled page:
  the pages link `/assets/...` from the site root. Serve `web/_site` over HTTP
  before judging a render.
- `git checkout web/build.mjs`, used to undo the red-test edit, also undid the
  real preload change, because that change was not yet committed. Undo a probe
  with the inverse edit, not a checkout of an uncommitted file.
- Segoe UI Variable was the first pick (native Windows). The craft floor bans
  the platform sans as a page's voice, so it was dropped before any edit.

## What worked

- Scoping by the docs: `.impeccable.md` and `site/` belong to Noctty's site and
  were left alone; only `web/` changed.
- Running the new test red against the Geist preload before calling it a check.

## Rules

- `web/` builds need `NAJM_VERSION=x.y.z` set: `NAJM_VERSION=1.0.19 node web/build.mjs`.
- Arabic glyphs still come from Segoe UI/Tahoma (Plex Sans has no Arabic); IBM
  Plex Sans Arabic is the pairing if `ar/` ever gets its own face.
