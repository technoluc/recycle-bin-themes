# Test status and manual acceptance tests

## What has been tested

| Area | How | Status |
| --- | --- | --- |
| Theme folders, `theme.json`, icons, `index.json` | Pester (Linux, and Windows in CI) | Automated |
| `.ico` validation (valid, text, truncated, tiny, missing) | Pester | Automated |
| Backup and restore logic (types, missing values, missing key, no overwrite, v3 themes) | Pester with an in-memory registry | Automated |
| Active theme detection (default, theme, v3 theme, foreign icon) | Pester with an in-memory registry | Automated |
| Import, random, command-line parameters and exit codes | Pester | Automated |
| Real registry writes, types and restore on a **test key** (`HKCU\Software\RecycleBinThemesTests`) | Pester on GitHub Actions Windows runners | Automated (CI) |
| Shell refresh helpers compile (`Add-Type`) | Pester on Windows runners | Automated (CI) |
| GUI XAML loads and all controls exist; every theme icon decodes in WPF | Pester on Windows runners | Automated (CI) |
| Portable ZIP lists all themes offline | GitHub Actions smoke test | Automated (CI) |
| PSScriptAnalyzer, syntax compatible with PowerShell 5.1 and 7.4 | GitHub Actions | Automated (CI) |

## What has NOT been tested

The CI runners have no interactive desktop, and no real Windows 11 PC was used. Not verified yet:

- The real Recycle Bin icon on the desktop changing.
- Whether the Explorer-free refresh works (see [EXPLORER-REFRESH.md](EXPLORER-REFRESH.md)).
- The GUI on screen: layout, DPI scaling, keyboard use, dialogs.
- The terminal menu interactively.
- The one-liners (`irm ... | iex`) and `get.technoluc.nl/bin`.
- Persistence after signing out and restarting.

## Manual acceptance tests (Windows 11)

Use a test PC, a VM with a snapshot, or at least close important File Explorer windows first. Tick each box.

Before you start, note your current icons: open **Settings > Personalization > Themes > Desktop icon settings**.

### Installation and start

- [ ] 1. Portable ZIP: unzip, double-click **Recycle Bin Themes.cmd**. The GUI opens without a console window and shows 11 themes with icons.
- [ ] 2. Double-click **Recycle Bin Themes (terminal).cmd**. The menu shows the logo, "Active: ..." and the themes.
- [ ] 3. One-liner GUI: `irm https://raw.githubusercontent.com/technoluc/recycle-bin-themes/<branch-or-tag>/RecycleBinThemesGUI.ps1 | iex` opens the GUI.
- [ ] 4. One-liner terminal: `iwr -useb https://raw.githubusercontent.com/technoluc/recycle-bin-themes/<branch-or-tag>/RecycleBinThemes.ps1 | iex` opens the menu. Choosing **Q** returns to the prompt and does **not** close the PowerShell window.
- [ ] 5. Works in Windows PowerShell 5.1 (`powershell`) and in PowerShell 7 (`pwsh`).

### Icon refresh (most important)

Run each test twice: once with "Restart Explorer after a change" **off** (to test the Explorer-free refresh) and once **on**. Note for each: did the desktop icon change without restarting Explorer? Yes / No / only after F5.

- [ ] 6. Windows default -> theme (Kirby).
- [ ] 7. Theme -> other theme (Kirby -> Pop Cat).
- [ ] 8. With a theme active: delete a file. The icon switches from empty to full.
- [ ] 9. Empty the Recycle Bin. The icon switches from full to empty.
- [ ] 10. Restore > My original settings. Your original icons are back (compare with your note).
- [ ] 11. Restore > Windows default icons. The standard Windows icons are back.
- [ ] 12. With "Restart Explorer" on: Explorer restarts once, taskbar comes back, status says "Explorer was restarted".

### Persistence

- [ ] 13. Apply a theme, sign out and back in: the theme is still active and the GUI shows it as Active.
- [ ] 14. Restart the PC: same result.

### Features

- [ ] 15. Random picks a different theme each time and never the active one.
- [ ] 16. Import: choose two `.ico` files and a name. The theme appears with "Your own theme", can be applied, and survives a restart of the app.
- [ ] 17. Import a renamed `.png` or text file as `.ico`: a clear error, nothing changes.
- [ ] 18. Offline: disconnect from the internet and start from the portable ZIP: everything works. Start the one-liner-downloaded script offline after it was used once: previously used themes still work, with a notice.
- [ ] 19. Upgrade from version 3: with a theme applied by version 3 active, start version 4. The GUI shows that theme as Active. Restore > My original settings sets the Windows default icons.
- [ ] 20. Command line: `-List`, `-Current`, `-Apply kirby`, `-Random`, `-Restore`, `-Restore -WindowsDefault`, `-Json`, and `-RestartExplorer` behave as documented in the README; wrong combinations return exit code 2.

### GUI quality

- [ ] 21. Keyboard only: Tab, arrow keys, Enter (Apply), Alt+R (Random), Alt+I (Import), Alt+S (Restore) work.
- [ ] 22. Display scaling 100%, 150% and 200%: text and icons are sharp, nothing is cut off. Resize the window to its minimum.
- [ ] 23. Screen reader or Narrator reads theme names.

### Afterwards

- [ ] 24. Take real screenshots of the GUI and terminal for the README.
- [ ] 25. Record which refresh steps were needed; update [EXPLORER-REFRESH.md](EXPLORER-REFRESH.md) and, if the Explorer-free refresh is reliable, change the defaults.
