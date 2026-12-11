# Keyboard navigation on Mac

`Super` is Command. `Alt` is Option. Directions follow `H` left, `J` down, `K` up, `L` right. A slash between keys carries the modifier through each key. A dash leaves the app’s usual shortcuts in place.

| Action | Ghostty + Herdr | VS Code | Chrome · Vimium | Slack | Finder |
|---|---|---|---|---|---|
| Focus desktop window | Super+H/J/K/L | Super+H/J/K/L | Super+H/J/K/L | Super+H/J/K/L | Super+H/J/K/L |
| Move desktop window | Super+Alt+H/J/K/L | Super+Alt+H/J/K/L | Super+Alt+H/J/K/L | Super+Alt+H/J/K/L | Super+Alt+H/J/K/L |
| Previous tab | Alt+H/K | Alt+H/K | Alt+H/K | Alt+H/K | Alt+H/K |
| Next tab | Alt+L/J | Alt+L/J | Alt+L/J | Alt+L/J | Alt+L/J |
| Focus pane | Ctrl+H/J/K/L | Ctrl+H/J/K/L | — | Ctrl+H/K previous conversation · Ctrl+J/L next | — |
| Split side-by-side / top-to-bottom | Ctrl+Alt+B/V | Ctrl+Alt+B/V | — | — | — |
| Zoom / restore pane | Ctrl+Alt+F | Ctrl+Alt+F | — | — | — |
| Swap pane | Ctrl+Alt+H/J/K/L | — | — | — | — |
| Resize pane | Ctrl+Alt+Shift+Arrow | — | — | — | — |
| **Close tab** | **Alt+Q** | **Alt+Q** | **Alt+Q** | — | **Alt+Q** |
| **Close pane** | **Ctrl+Alt+Q** | **Ctrl+Alt+Q** | — | — | — |
| **Close desktop window** | **Super+Alt+Q** | **Super+Alt+Q** | **Super+Alt+Q** | **Super+Alt+Q** | **Super+Alt+Q** |

- **Herdr** owns the inner tabs. Closing a Herdr tab closes its panes. Ctrl+Tab cycles outer Ghostty tabs.
- **VS Code** cycles tabs in display order within the active editor group. Ctrl+H/J/K/L stops at the edge and does nothing with one group. Closing a pane closes its group and tabs, with the usual unsaved-file prompts. The sole group stays open. The integrated terminal keeps its own keys. Claude Code’s editor mention shortcut is Alt+Shift+K.
- **Slack** uses Alt for navigation tabs such as Home and DMs, and Ctrl for conversations in sidebar order. Finder and Slack use app-specific Hammerspoon mappings.
- **Chrome** uses Vimium in normal mode on supported pages. Chezmoi generates `~/.config/vimium/vimium-options.json` from the [tab mappings](../../private_dot_config/vimium/key-mappings) and [Gmail rule](../../private_dot_config/vimium/vimium-options.json.tmpl) on both platforms. In the Chrome profile that has Vimium, open **Vimium Options → Backup and Restore → Restore**, then choose that file to restore it. On Mac, press **⌘⇧G** in the file picker and paste the path. Import again after changing the source. The import replaces custom key mappings and exclusion rules, so merge any profile-specific entries you want to keep first.
- **Gmail** keeps its letter, digit, and common punctuation shortcuts. Reload Gmail after the import. From the inbox, `j` moves to an older conversation when Gmail shortcuts are enabled, and Option+J switches to the next browser tab. While composing, click outside the text field first.
