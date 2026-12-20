# Refreshing the Recycle Bin icon

Status: **researched and implemented, not yet verified on a real Windows 11 desktop.**
Until it is, restarting Windows Explorer stays available as the reliable fallback.

## Background

Explorer reads the Recycle Bin icons from
`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\CLSID\{645FF040-5081-101B-9F08-00AA002F954E}\DefaultIcon`:

| Value | Used for |
| --- | --- |
| `empty` | Icon when the Recycle Bin is empty |
| `full` | Icon when it contains items |
| `(Default)` | General fallback |

An icon location is `path,index`. `,0` means "the first icon in this file" (for an `.ico` the only icon group). A negative number such as `,-55` means "the icon with resource ID 55", which is how the Windows defaults point into `imageres.dll` (`-55` empty, `-54` full). Without `,0`, custom icons often do not switch between empty and full; that is a long-known quirk, which is why this project always writes `,0`.

Changing the registry alone does not update what is on screen: Explorer keeps icons in its icon cache (keyed by icon location) and in the desktop view.

## What the documentation says

- [`SHChangeNotify(SHCNE_ASSOCCHANGED)`](https://learn.microsoft.com/en-us/windows/win32/api/shlobj_core/nf-shlobj_core-shchangenotify) makes the shell invalidate its icon and thumbnail cache. Documented, broad, harmless.
- [`SHUpdateImage`](https://learn.microsoft.com/en-us/windows/win32/api/shlobj_core/nf-shlobj_core-shupdateimagea) tells the shell that one image in the system image list changed. It must be called with the **old** icon location, which we know because we read the registry before changing it.
- `SHChangeNotify(SHCNE_UPDATEITEM)` on the item itself is the targeted notification Raymond Chen recommends over the broad ASSOCCHANGED ([The Old New Thing](https://devblogs.microsoft.com/oldnewthing/20150903-00/?p=91671)).

## What practice says

In a [Microsoft Q&A thread](https://learn.microsoft.com/en-us/answers/questions/5938073/how-to-refresh-recycle-bin-after-calling-(ifileope) (December 2026), a Microsoft moderator tested on **Windows 11 25H2** that `SHUpdateRecycleBinIcon`, `SHCNE_UPDATEIMAGE`, `SHCNE_UPDATEITEM` and `SHCNE_ASSOCCHANGED` did **not** switch the desktop icon from empty to full after recycling a file, while calling `IShellView::Refresh()` on the Recycle Bin's view did. That thread is about the empty/full state, not about changing the icon file, but it confirms that a general shell refresh cannot be assumed to update this icon.

Windows' own "Desktop icon settings" dialog (`control desk.cpl,,0`) changes the Recycle Bin icon without restarting Explorer, so an Explorer-free path exists. Which calls it uses is not documented.

## Strategy in version 4

After every change, `Update-RbtShellIcon` runs these steps. Each step is independent; a failure is recorded and the next step still runs.

1. `SHUpdateImage` for each previous icon location (empty and full).
2. `SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_IDLIST | SHCNF_FLUSH)` for the Recycle Bin item.
3. `SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSH)`.
4. `IShellView::Refresh()` on the Recycle Bin's view.

Then the fallback, the method from earlier versions:

- **GUI:** "Restart Explorer after a change (most reliable)" is **on by default**. When it is off, a "Restart Explorer" button appears after a change, with a warning that open File Explorer windows will close.
- **Terminal menu:** asks after each change, default **Yes**.
- **Command line:** `-RestartExplorer` restarts; without it nothing is restarted (so scripts never close Explorer unexpectedly).

Restarting Explorer closes open File Explorer windows, interrupts file copies that run in Explorer, and makes the taskbar flicker. Version 4 waits for Explorer to come back and starts it if Windows did not.

Design rule: every icon version gets its own file name (`<id>-empty-<sha8>.ico`). The icon cache is keyed by location, so overwriting the same file with different content would keep showing the old image.

## To verify on Windows 11

See [ACCEPTANCE-TESTS.md](ACCEPTANCE-TESTS.md), section "Icon refresh". If steps 1 to 4 prove reliable, the GUI checkbox can default to off and the terminal question to No. Until then the defaults keep the old, proven behaviour.
