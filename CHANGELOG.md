# Changelog

## 4.0.0 (release candidate)

One script, one shared engine for the terminal menu and the GUI.

**New**
- Your original Recycle Bin icon settings are saved before the first change and can be restored exactly, including registry value types and values that did not exist yet.
- Separate options for "restore my original settings" and "reset to Windows default icons".
- The active theme is detected and shown (also themes applied with version 2 or 3).
- Random theme.
- Import your own two `.ico` files as a theme in a local collection.
- Icons are validated (real `.ico`, sane size, checksum from `themes/index.json`) before they are used.
- Icons are stored in `%LOCALAPPDATA%\RecycleBinThemes` with a unique file name per version, so updated icons actually arrive and Windows does not show an old cached image.
- Works offline with themes that are already saved, or fully offline with the portable ZIP.
- Command-line parameters for scripts and toolkits (`-List`, `-Current`, `-Apply`, `-Random`, `-Import`, `-Restore`, `-Json`, exit codes).
- Windows is asked to refresh the icon without restarting Explorer (shell notifications). Restarting Explorer stays available as the reliable fallback: a checkbox in the GUI (on by default), a question in the terminal menu, and `-RestartExplorer` for scripts.
- New GUI: theme tiles with icons, empty and full previews at two sizes, active badge, status bar, keyboard support.
- New themes: Garbage Bin and Scooby Doo (by MrJohnDowe, from the `patch-1` branch).
- Theme metadata with credits (`theme.json`), `CREDITS.md` with a note on rights.
- Pester tests, PSScriptAnalyzer and GitHub Actions on Windows PowerShell 5.1 and PowerShell 7; draft release workflow with portable ZIP.

**Fixed**
- The GUI "Default" button did not reset the `(Default)` value.
- Cached icons were never updated after a theme changed.
- The app did not start without internet or when the GitHub API rate limit was reached (the theme list now comes from `themes/index.json`).
- French Fries preview was a still image; the animated preview is now used. Removed the old Dachshund preview.
- Choosing "Quit" closed the whole PowerShell window when the script was started with `irm ... | iex`.

**Changed**
- Windows 11 is the supported platform (Windows PowerShell 5.1 or PowerShell 7).
- The GUI shows the real icons instead of the preview GIFs (WPF cannot animate GIFs).
- `RecycleBinThemesGUI.ps1` is now a small launcher for `RecycleBinThemes.ps1 -Gui`; existing one-liners keep working.
- The `BinUtil.exe` launcher from 3.0.0 is no longer provided.

## 3.0.0 (RecycleBinThemesGUI.ps1)
- Graphical user interface (WPF) with image previews, theme selection and Apply/Default buttons.
- Themes fetched dynamically from the GitHub repository.

## 2.0.0 (RecycleBinThemes.ps1)
- Customised by TechnoLuc: themes fetched dynamically from GitHub, colourful looping console menu, input validation, better feedback.

## 1.0.1 (original)
- Original release by Siddharth Dushantha: static theme list, console menu, icon download and registry change.
