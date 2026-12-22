# Najm's own suggestion list and the first launch

## What

- `src/apprt/win32/suggest.zig` matches, `suggest_popup.zig` draws, `scripts/najm-suggest-shot.ps1`
  types into cmd and Git Bash in CI and checks that the chosen command really ran.
- The first launch writes a config with a Ctrl+V binding and opens Settings on Appearance.

## Mistakes

- The live check pressed Up once more than Down. The extra Up reached bash, recalled an old command, and
  the keys after it cut that to an unclosed quote. It looked like the list had failed. Read the pane's
  own screenshot before the code.
- The popup used the window theme's colours. The default terminal is dark under a light window, so the
  list was a white slab on it. What lies on the terminal takes the terminal's colours
  (`terminalPopupTheme`), as the active tab does.
- An empty `lfFaceName` with `FIXED_PITCH` was thought to give a good fixed font. GDI gives Courier New.

## What worked

- A check that looks for the file the chosen command writes, not for a visible window.
