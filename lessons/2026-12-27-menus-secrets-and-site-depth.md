# 1.0.23: menus, secrets in the history, and the site's depth

## What

- Duplicate Tab, and Zoom Pane, Read-Only and Copy Last Output in the pane menu.
  `window-inherit-font-size` works. A read-only pane has a banner.
- `suggest.zig` told a secret only by a word such as `password`. It now also reads what is assigned
  (`OPENAI_KEY=`), where it sits (a login in a URL, `curl -u`) and how it starts (`ghp_`, `sk-`).
- The site has a config guide, a comparison of the three Windows builds, and two pages rewritten for the
  queries Search Console shows. `/ar/` reads its code left to right.

## Mistakes

- 1.0.22 shipped a history file that kept `set OPENAI_KEY=...`. The rule had a test, but only for the
  words the rule already knew. Test a secrets filter with commands as people type them. The fix also had
  to clean the file an older version wrote: a rule for new lines leaves the old ones on disk.
- On `/ar/`, the Copy button covered the start of every command, and `%LOCALAPPDATA%` lost its first `%`
  to the far end of the line. Both were live, and every site test passed, because no test looks at a
  rendered page. `direction` belongs on the box that holds the button, not only on the `pre` inside it.
- The CSS test read the file with `\n` and stayed red after the fix, because this checkout has CRLF.
- The Windows Terminal page mapped `historySize` to an option name that had since changed, and the
  capability matrix listed `background-blur` as having no effect when it works. Check each option a page
  names against `Config.zig` on the day, and date what a page says about another project.
- The two CI captures were meant for the home page. They show test text and the runner's renderer
  message, so they are evidence and not pictures for a page.

## What worked

- The app build and its live checks run in their own CI job. They passed 10 minutes in, while the suite
  still had most of its run left.
- Search Console's own numbers picked the pages: impressions with a position past 10 first.

## Rules

- A filter for secrets has a test with real commands, and a pass over what was saved before it.
- After an edit to a page or to `web/styles.css`, look at `/ar/` as well, at 1280 and 500 pixels.
- `code`, `kbd` and `.code` carry `direction: ltr`. Do not move it back to the `pre`.
