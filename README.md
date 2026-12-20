<h1 align="center">
<img src="assets/bin.jpg" width="50%" height="50%"><br>
  Windows Recycle Bin Themes
</h1>

<p align="center">
Give the Windows Recycle Bin a fun new look. Pick a theme, press Apply, done.<br>
No installation, no administrator rights, and your original icons can always be restored.
</p>

<p align="center">
<span>Inspired by <a href="https://reddit.com/r/pcmasterrace/comments/uvtdbx/cat_bin/">this Reddit post</a> by <a href="https://reddit.com/user/DARKplayz_">u/DARKplayz_</a></span><br>
<span>Script extended from <a href="https://www.reddit.com/r/pcmasterrace/comments/uw2se4/comment/i9qby36/">this Reddit comment</a> by <a href="https://reddit.com/user/ur_opinion_is_wrong">u/ur_opinion_is_wrong</a></span><br>
<span>Fork of <a href="https://github.com/sdushantha/recycle-bin-themes">sdushantha/recycle-bin-themes</a> by Siddharth Dushantha, extended by TechnoLuc</span>
</p>

## Quick start

Open **PowerShell** (Windows 11) and paste one of these lines.

**Graphical interface**

```powershell
irm get.technoluc.nl/bin | iex
```

In case that link is broken:

```powershell
irm https://raw.githubusercontent.com/technoluc/recycle-bin-themes/main/RecycleBinThemesGUI.ps1 | iex
```

**Terminal menu**

```powershell
iwr -useb https://raw.githubusercontent.com/technoluc/recycle-bin-themes/main/RecycleBinThemes.ps1 | iex
```

**Offline / portable**

Download `RecycleBinThemes-<version>-portable.zip` from [Releases](https://github.com/technoluc/recycle-bin-themes/releases), unzip it anywhere and double-click **Recycle Bin Themes.cmd** (or **Recycle Bin Themes (terminal).cmd**). All themes are included, so no internet connection is needed.

> Only run scripts from sources you trust. The one-liners above download and run the script from this repository.

## What you can do

| | GUI | Terminal |
| --- | --- | --- |
| Browse themes with empty and full previews | ✓ | list |
| See which theme is active | ✓ | ✓ |
| Apply a theme | Apply / double-click / Enter | number |
| Random theme | Random | `R` |
| Import your own two `.ico` files | Import... | `I` |
| Restore your original icons | Restore... > My original settings | `O` |
| Reset to the Windows default icons | Restore... > Windows default icons | `0` |

## Command line (for scripts)

Run the script with parameters to use it from other scripts or toolkits:

```powershell
.\RecycleBinThemes.ps1 -List                 # all themes
.\RecycleBinThemes.ps1 -Current              # active theme
.\RecycleBinThemes.ps1 -Apply kirby          # apply by id or name
.\RecycleBinThemes.ps1 -Random
.\RecycleBinThemes.ps1 -Import -Name "My Bin" -Empty .\empty.ico -Full .\full.ico
.\RecycleBinThemes.ps1 -Restore              # your original settings
.\RecycleBinThemes.ps1 -Restore -WindowsDefault
.\RecycleBinThemes.ps1 -Gui
```

Extra switches:

- `-Json` prints machine-readable JSON.
- `-RestartExplorer` restarts Windows Explorer after a change so the new icon is guaranteed to show. Without it, the script asks Windows to refresh the icon and does not restart Explorer.
- `-NoRestart` never restarts Explorer and never asks.
- `-Offline` uses only themes that are bundled or already saved on this PC.

Exit codes: `0` success, `1` error, `2` wrong usage.

## How it works

1. The icons of the chosen theme are saved in `%LOCALAPPDATA%\RecycleBinThemes` and checked (valid `.ico`, expected checksum).
2. Before the very first change, your current Recycle Bin icon settings are saved to `%LOCALAPPDATA%\RecycleBinThemes\backup.json`, including the registry value types and values that did not exist yet.
3. The script changes three values in `HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\CLSID\{645FF040-5081-101B-9F08-00AA002F954E}\DefaultIcon`: `(Default)`, `empty` and `full`. Each icon path ends with `,0` (the first icon in the file), which makes Windows switch reliably between the empty and full icon.
4. Windows is asked to refresh the icon. Restarting Windows Explorer remains available as the reliable fallback; see [docs/EXPLORER-REFRESH.md](docs/EXPLORER-REFRESH.md).

Nothing else on your system is changed. Themes applied with version 2 or 3 (stored in `Pictures\RecycleBinThemes`) keep working and are recognised.

## Themes

> Click to expand

<details>
<summary><b>Bulbasaur</b> &middot; by Unknown</summary>
<img src="themes/bulbasaul/preview.gif" alt="Bulbasaur preview">
<br>
<b><a href="themes/bulbasaul">[View icons]</a></b> &middot; <code>-Apply bulbasaul</code>
</details>
<details>
<summary><b>Dachshund</b> &middot; by TechnoLuc</summary>
<img src="themes/dachshund/preview.gif" alt="Dachshund preview">
<br>
<b><a href="themes/dachshund">[View icons]</a></b> &middot; <code>-Apply dachshund</code>
</details>
<details>
<summary><b>French Fries</b> &middot; by TechnoLuc</summary>
<img src="themes/french-fries/preview.gif" alt="French Fries preview">
<br>
<b><a href="themes/french-fries">[View icons]</a></b> &middot; <code>-Apply french-fries</code>
</details>
<details>
<summary><b>Garbage Bin</b> &middot; by MrJohnDowe</summary>
<img src="themes/garbage-bin/preview.gif" alt="Garbage Bin preview">
<br>
<b><a href="themes/garbage-bin">[View icons]</a></b> &middot; <code>-Apply garbage-bin</code>
</details>
<details>
<summary><b>Kanna</b> &middot; by u/ThatHypedPerson</summary>
<img src="themes/kanna/preview.gif" alt="Kanna preview">
<br>
<b><a href="themes/kanna">[View icons]</a></b> &middot; <code>-Apply kanna</code>
</details>
<details>
<summary><b>Kirby</b> &middot; by Bradley Andrew Marques</summary>
<img src="themes/kirby/preview.gif" alt="Kirby preview">
<br>
<b><a href="themes/kirby">[View icons]</a></b> &middot; <code>-Apply kirby</code>
</details>
<details>
<summary><b>Minecraft Chest</b> &middot; by Siddharth Dushantha</summary>
<img src="themes/minecraft-chest/preview.gif" alt="Minecraft Chest preview">
<br>
<b><a href="themes/minecraft-chest">[View icons]</a></b> &middot; <code>-Apply minecraft-chest</code>
</details>
<details>
<summary><b>Patrick Star</b> &middot; by Siddharth Dushantha</summary>
<img src="themes/patrick-star/preview.gif" alt="Patrick Star preview">
<br>
<b><a href="themes/patrick-star">[View icons]</a></b> &middot; <code>-Apply patrick-star</code>
</details>
<details>
<summary><b>Pop Cat</b> &middot; by u/DARKplayz_</summary>
<img src="themes/pop-cat/preview.gif" alt="Pop Cat preview">
<br>
<b><a href="themes/pop-cat">[View icons]</a></b> &middot; <code>-Apply pop-cat</code>
</details>
<details>
<summary><b>Scooby Doo</b> &middot; by MrJohnDowe</summary>
<img src="themes/scooby-doo/preview.png" alt="Scooby Doo preview">
<br>
<b><a href="themes/scooby-doo">[View icons]</a></b> &middot; <code>-Apply scooby-doo</code>
</details>
<details>
<summary><b>Sword Kirby</b> &middot; by crazypotato3610</summary>
<img src="themes/sword-kirby/preview.gif" alt="Sword Kirby preview">
<br>
<b><a href="themes/sword-kirby">[View icons]</a></b> &middot; <code>-Apply sword-kirby</code>
</details>

Theme makers and rights: see [CREDITS.md](CREDITS.md).

## Add a theme

1. Create a folder in `themes/` named after your theme, using lowercase letters, digits and dashes, for example `themes/your-theme`.
2. Add these files:

```
your-theme/
├── your-theme-empty.ico   (icon for the empty Recycle Bin)
├── your-theme-full.ico    (icon for the full Recycle Bin)
├── preview.gif            (or preview.png)
└── theme.json
```

`theme.json`:

```json
{
  "name": "Your Theme",
  "author": "Who made the icons",
  "addedBy": "Your name",
  "source": "https://link-to-the-original (optional)"
}
```

3. Include at least a 256x256 image in each `.ico` (16, 32, 48 and 256 pixels is ideal). For the preview GIF, use a solid-colour wallpaper so all previews look alike.
4. Run `pwsh ./tools/Build-ThemeIndex.ps1` to update `themes/index.json`.
5. Only submit icons you made yourself or are allowed to share, and credit the original maker.
6. Send a pull request :)

## Development

```powershell
pwsh ./tools/Invoke-Tests.ps1        # Pester tests
pwsh ./tools/Build-ThemeIndex.ps1    # regenerate themes/index.json
pwsh ./tools/Build-Release.ps1       # build the portable ZIP in dist/
```

GitHub Actions runs PSScriptAnalyzer and the tests on Windows PowerShell 5.1 and PowerShell 7 for every push. What has and has not been tested on a real Windows desktop is listed in [docs/ACCEPTANCE-TESTS.md](docs/ACCEPTANCE-TESTS.md).

See [CHANGELOG.md](CHANGELOG.md) for the version history.
