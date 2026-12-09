# Window Switcher

A bar widget for the [Omarchy](https://omarchy.org) Quattro shell that opens a
centred overview of open windows and desktops on hover.

Plugin id: `shaun.window-switcher`

## What it does

- Hover the bar icon to see a live grid of all open windows across all workspaces.
- Each tile shows the window title, app icon (or class fallback), and workspace badge.
- Click a tile to focus that window on its workspace; middle-click to close it.
- Keyboard navigation: arrow keys move focus, Enter activates, Escape dismisses.
- Works across multiple monitors; respects the current screen.
- No network, no external dependencies, no telemetry.

## Install

```sh
omarchy plugin add https://github.com/a77lic7ion/omarchy-window-switcher.git --enable
```

If the button is not already on the bar, add `shaun.window-switcher` to a section of
`bar.layout` in `~/.config/omarchy/shell.json` and run `omarchy restart shell`.

## Usage

| Action | How |
| --- | --- |
| Open the overview | Hover the bar icon |
| Close | Move mouse away, or `Escape` |
| Focus a window | Click its tile |
| Close a window | Middle-click its tile |
| Navigate | Arrow keys, `Enter` to activate, `Escape` to dismiss |

## Remove

```sh
omarchy plugin disable shaun.window-switcher
omarchy plugin remove shaun.window-switcher
```

Then remove the id from `plugins[]` and `bar.layout` in
`~/.config/omarchy/shell.json` if it is still there, and restart the shell.

## Requirements

- Omarchy with the Quattro shell (bar-widget kind).
- No external packages.

## License

MIT — see [LICENSE](LICENSE).
