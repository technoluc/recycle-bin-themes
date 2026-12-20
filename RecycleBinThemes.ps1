<#
.SYNOPSIS
    Recycle Bin Themes - give the Windows Recycle Bin a fun new look.

.DESCRIPTION
    Changes the empty and full Recycle Bin icons for the current user.
    One script contains the shared theme engine, the terminal interface and the
    graphical (WPF) interface.

    Without parameters the interactive terminal menu starts. Use -Gui for the
    graphical interface, or one of the action parameters for scripting.

    Only the current user's settings (HKCU) are changed. No administrator
    rights are needed. Your original settings are saved before the first change
    and can be restored with -Restore.

    Originally created by Siddharth Dushantha
    (https://github.com/sdushantha/recycle-bin-themes), extended by TechnoLuc.

.EXAMPLE
    .\RecycleBinThemes.ps1
    Starts the interactive terminal menu.

.EXAMPLE
    .\RecycleBinThemes.ps1 -Apply kirby -RestartExplorer
    Applies the Kirby theme and restarts Windows Explorer so the icon updates.

.EXAMPLE
    .\RecycleBinThemes.ps1 -List -Json
    Lists all themes as JSON, for use from other scripts.

.EXAMPLE
    .\RecycleBinThemes.ps1 -Restore
    Restores the Recycle Bin icons you had before using this tool.
#>
[CmdletBinding()]
param(
    # Apply a theme by id or name (for example: kirby, "Pop Cat").
    [string]$Apply,
    # Apply a random theme (never the one that is active now).
    [switch]$Random,
    # List the available themes.
    [switch]$List,
    # Show the active theme.
    [switch]$Current,
    # Restore the settings you had before the first change.
    [switch]$Restore,
    # With -Restore: reset to the Windows default icons instead.
    [switch]$WindowsDefault,
    # Import two .ico files as your own theme. Use with -Name, -Empty and -Full.
    [switch]$Import,
    [string]$Name,
    [string]$Empty,
    [string]$Full,
    # Start the graphical interface.
    [switch]$Gui,
    # Restart Windows Explorer after a change (most reliable way to show the new icon).
    [switch]$RestartExplorer,
    # Never restart Windows Explorer and do not ask about it.
    [switch]$NoRestart,
    # Do not download anything; use only themes that are bundled or already cached.
    [switch]$Offline,
    # Write machine-readable JSON instead of text.
    [switch]$Json,
    # Show the version.
    [switch]$Version,
    # Only load the functions (used by tests and tools).
    [switch]$LoadOnly
)

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

$script:RbtVersion = '4.0.0-rc.1'
$script:RbtRepository = 'technoluc/recycle-bin-themes'
# The release workflow replaces 'main' with the release tag in release assets.
$script:RbtRef = 'main'
$script:RbtRegistryPath = 'Software\Microsoft\Windows\CurrentVersion\Explorer\CLSID\{645FF040-5081-101B-9F08-00AA002F954E}\DefaultIcon'
$script:RbtValueNames = @('', 'empty', 'full')
$script:RbtMaxIconBytes = 4MB
$script:RbtWindowsDefault = @{
    empty = '%SystemRoot%\System32\imageres.dll,-55'
    full  = '%SystemRoot%\System32\imageres.dll,-54'
}
$script:RbtScriptPath = $MyInvocation.MyCommand.Path
$script:RbtScriptRoot = if ($script:RbtScriptPath) { Split-Path -Parent $script:RbtScriptPath } else { $null }

# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

function Get-RbtDataRoot {
    if ($env:RBT_DATA_ROOT) { return $env:RBT_DATA_ROOT }
    return (Join-Path $env:LOCALAPPDATA 'RecycleBinThemes')
}

function Get-RbtLegacyRoot {
    # Folder used by versions 2 and 3.
    if (-not $env:USERPROFILE) { return $null }
    return (Join-Path $env:USERPROFILE 'Pictures\RecycleBinThemes')
}

function ConvertTo-RbtThemeId {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    $id = $Name.ToLowerInvariant() -replace '[^a-z0-9]+', '-'
    $id = $id.Trim('-')
    if (-not $id) { $id = 'custom' }
    return $id
}

function Get-RbtSha256 {
    param([Parameter(Mandatory)][string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $hash = $sha.ComputeHash($stream)
    }
    finally {
        $stream.Dispose()
        $sha.Dispose()
    }
    return (($hash | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Test-RbtIconFile {
    <#
    .SYNOPSIS
        Checks that a file is a usable Windows .ico file.
    #>
    param([Parameter(Mandatory)][string]$Path)

    $result = [pscustomobject]@{ IsValid = $false; Reason = $null; Sizes = @() }

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $result.Reason = 'File not found.'
        return $result
    }
    $length = (Get-Item -LiteralPath $Path).Length
    if ($length -lt 22) {
        $result.Reason = 'File is too small to be an icon.'
        return $result
    }
    if ($length -gt $script:RbtMaxIconBytes) {
        $result.Reason = "File is larger than $($script:RbtMaxIconBytes / 1MB) MB."
        return $result
    }

    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $reserved = [BitConverter]::ToUInt16($bytes, 0)
    $type = [BitConverter]::ToUInt16($bytes, 2)
    $count = [BitConverter]::ToUInt16($bytes, 4)
    if ($reserved -ne 0 -or $type -ne 1) {
        $result.Reason = 'Not an .ico file (wrong header).'
        return $result
    }
    if ($count -lt 1 -or $count -gt 64) {
        $result.Reason = "Unexpected number of images ($count)."
        return $result
    }
    if ((6 + 16 * $count) -gt $bytes.Length) {
        $result.Reason = 'Icon directory is truncated.'
        return $result
    }

    $sizes = @()
    for ($i = 0; $i -lt $count; $i++) {
        $entry = 6 + 16 * $i
        $width = [int]$bytes[$entry]; if ($width -eq 0) { $width = 256 }
        $height = [int]$bytes[$entry + 1]; if ($height -eq 0) { $height = 256 }
        $size = [BitConverter]::ToUInt32($bytes, $entry + 8)
        $offset = [BitConverter]::ToUInt32($bytes, $entry + 12)
        if ($size -lt 8 -or ([uint64]$offset + [uint64]$size) -gt [uint64]$bytes.Length) {
            $result.Reason = "Image $($i + 1) points outside the file."
            return $result
        }
        $isPng = $bytes[$offset] -eq 0x89 -and $bytes[$offset + 1] -eq 0x50 -and $bytes[$offset + 2] -eq 0x4E -and $bytes[$offset + 3] -eq 0x47
        $isBmp = [BitConverter]::ToUInt32($bytes, $offset) -eq 40
        if (-not ($isPng -or $isBmp)) {
            $result.Reason = "Image $($i + 1) has an unknown format."
            return $result
        }
        $sizes += [math]::Max($width, $height)
    }

    if (($sizes | Measure-Object -Maximum).Maximum -lt 32) {
        $result.Reason = 'Icon must contain at least one image of 32x32 pixels or larger.'
        return $result
    }

    $result.IsValid = $true
    $result.Sizes = @($sizes | Sort-Object -Unique)
    return $result
}

function Split-RbtIconLocation {
    <#
    .SYNOPSIS
        Splits an icon location such as "C:\x.ico,0" or "%SystemRoot%\System32\imageres.dll,-55".
    #>
    param([AllowNull()][AllowEmptyString()][string]$Location)
    if (-not $Location) { return $null }
    $raw = $Location.Trim()
    $index = 0
    $match = [regex]::Match($raw, '^(?<path>.*?)\s*,\s*(?<index>-?\d+)$')
    if ($match.Success) {
        $raw = $match.Groups['path'].Value
        $index = [int]$match.Groups['index'].Value
    }
    $raw = $raw.Trim().Trim('"')
    return [pscustomobject]@{
        Path         = $raw
        ExpandedPath = [Environment]::ExpandEnvironmentVariables($raw)
        Index        = $index
    }
}

function Test-RbtPathUnder {
    param([string]$Path, [string]$Root)
    if (-not $Path -or -not $Root) { return $false }
    $p = $Path.TrimEnd('\', '/')
    $r = $Root.TrimEnd('\', '/')
    return $p.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase) -or
    $p.StartsWith($r + '/', [StringComparison]::OrdinalIgnoreCase)
}

function Test-RbtLocationIsOurs {
    param([AllowNull()][AllowEmptyString()][string]$Location)
    $parsed = Split-RbtIconLocation $Location
    if (-not $parsed) { return $false }
    return (Test-RbtPathUnder $parsed.ExpandedPath (Get-RbtDataRoot)) -or
    (Test-RbtPathUnder $parsed.ExpandedPath (Get-RbtLegacyRoot))
}

function Test-RbtIsWindowsDefaultLocation {
    param([AllowNull()][AllowEmptyString()][string]$Location)
    $parsed = Split-RbtIconLocation $Location
    if (-not $parsed) { return $false }
    return ($parsed.Path -match '(^|[\\/])imageres\.dll$') -and ($parsed.Index -in @(-54, -55))
}

# ---------------------------------------------------------------------------
# Registry access (the only place that touches the registry)
# ---------------------------------------------------------------------------

function Get-RbtRegistrySnapshot {
    $snapshot = [pscustomobject]@{ KeyExists = $false; Values = @{} }
    foreach ($name in $script:RbtValueNames) {
        $snapshot.Values[$name] = [pscustomobject]@{ Exists = $false; Kind = $null; Data = $null }
    }
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:RbtRegistryPath, $false)
    if (-not $key) { return $snapshot }
    try {
        $snapshot.KeyExists = $true
        $existing = $key.GetValueNames()
        foreach ($name in $script:RbtValueNames) {
            if ($existing -contains $name) {
                $snapshot.Values[$name] = [pscustomobject]@{
                    Exists = $true
                    Kind   = $key.GetValueKind($name).ToString()
                    Data   = $key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                }
            }
        }
    }
    finally {
        $key.Dispose()
    }
    return $snapshot
}

function Set-RbtRegistryValue {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Data,
        [ValidateSet('String', 'ExpandString')][string]$Kind = 'ExpandString'
    )
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($script:RbtRegistryPath)
    try {
        $key.SetValue($Name, $Data, [Microsoft.Win32.RegistryValueKind]$Kind)
    }
    finally {
        $key.Dispose()
    }
}

function Remove-RbtRegistryValue {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:RbtRegistryPath, $true)
    if (-not $key) { return }
    try {
        $key.DeleteValue($Name, $false)
    }
    finally {
        $key.Dispose()
    }
}

function Remove-RbtRegistryKeyIfEmpty {
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:RbtRegistryPath, $false)
    if (-not $key) { return }
    $isEmpty = ($key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0)
    $key.Dispose()
    if ($isEmpty) {
        [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKey($script:RbtRegistryPath, $false)
    }
}

function Get-RbtIconLocations {
    <#
    .SYNOPSIS
        Returns the icon locations Explorer uses now (empty and full).
    #>
    param($Snapshot = (Get-RbtRegistrySnapshot))
    $default = $Snapshot.Values['']
    $emptyValue = $Snapshot.Values['empty']
    $fullValue = $Snapshot.Values['full']
    $emptyLocation = if ($emptyValue.Exists) { $emptyValue.Data } elseif ($default.Exists) { $default.Data } else { $null }
    $fullLocation = if ($fullValue.Exists) { $fullValue.Data } else { $null }
    return [pscustomobject]@{ Empty = $emptyLocation; Full = $fullLocation }
}

# ---------------------------------------------------------------------------
# Backup and restore
# ---------------------------------------------------------------------------

function Get-RbtBackupPath { Join-Path (Get-RbtDataRoot) 'backup.json' }

function Read-RbtBackup {
    $path = Get-RbtBackupPath
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Save-RbtOriginalBackup {
    <#
    .SYNOPSIS
        Saves the current Recycle Bin icon settings once, before the first change.
        An existing backup is never overwritten.
    #>
    $existing = Read-RbtBackup
    if ($existing) { return $existing }

    $snapshot = Get-RbtRegistrySnapshot
    $locations = Get-RbtIconLocations $snapshot
    $source = 'registry'
    $keyExisted = $snapshot.KeyExists
    $values = @()

    if ((Test-RbtLocationIsOurs $locations.Empty) -or (Test-RbtLocationIsOurs $locations.Full)) {
        # A theme from an older version is active. The real original is unknown,
        # so the Windows defaults are the best "original" we can offer.
        $source = 'assumed-windows-default'
        $keyExisted = $true
        $values = @(
            [pscustomobject]@{ name = ''; exists = $true; kind = 'ExpandString'; data = $script:RbtWindowsDefault.empty }
            [pscustomobject]@{ name = 'empty'; exists = $true; kind = 'ExpandString'; data = $script:RbtWindowsDefault.empty }
            [pscustomobject]@{ name = 'full'; exists = $true; kind = 'ExpandString'; data = $script:RbtWindowsDefault.full }
        )
    }
    else {
        foreach ($name in $script:RbtValueNames) {
            $v = $snapshot.Values[$name]
            $values += [pscustomobject]@{ name = $name; exists = $v.Exists; kind = $v.Kind; data = $v.Data }
        }
    }

    $backup = [pscustomobject]@{
        schemaVersion = 1
        createdAt     = (Get-Date).ToString('o')
        createdBy     = "Recycle Bin Themes $script:RbtVersion"
        source        = $source
        keyExisted    = $keyExisted
        values        = $values
    }
    $root = Get-RbtDataRoot
    if (-not (Test-Path -LiteralPath $root)) { New-Item -ItemType Directory -Path $root -Force | Out-Null }
    $backup | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Get-RbtBackupPath) -Encoding UTF8
    return $backup
}

function Restore-RbtOriginal {
    <#
    .SYNOPSIS
        Restores the settings saved before the first change: same values, same
        registry types, and values that did not exist are removed again.
    #>
    $backup = Read-RbtBackup
    if (-not $backup) {
        $locations = Get-RbtIconLocations
        if ((Test-RbtLocationIsOurs $locations.Empty) -or (Test-RbtLocationIsOurs $locations.Full)) {
            # Theme from an older version without a backup: fall back to Windows defaults.
            Set-RbtWindowsDefault -SkipBackup | Out-Null
            return [pscustomobject]@{ Restored = 'WindowsDefault'; Reason = 'No backup found; a theme from an older version was active.' }
        }
        return [pscustomobject]@{ Restored = 'Nothing'; Reason = 'No backup found and no theme is active.' }
    }

    foreach ($value in $backup.values) {
        if ($value.exists) {
            $kind = if ($value.kind -in @('String', 'ExpandString')) { $value.kind } else { 'ExpandString' }
            Set-RbtRegistryValue -Name $value.name -Data ([string]$value.data) -Kind $kind
        }
        else {
            Remove-RbtRegistryValue -Name $value.name
        }
    }
    if (-not $backup.keyExisted) { Remove-RbtRegistryKeyIfEmpty }
    return [pscustomobject]@{ Restored = 'Original'; Reason = $null }
}

function Set-RbtWindowsDefault {
    param([switch]$SkipBackup)
    if (-not $SkipBackup) { Save-RbtOriginalBackup | Out-Null }
    Set-RbtRegistryValue -Name '' -Data $script:RbtWindowsDefault.empty -Kind ExpandString
    Set-RbtRegistryValue -Name 'empty' -Data $script:RbtWindowsDefault.empty -Kind ExpandString
    Set-RbtRegistryValue -Name 'full' -Data $script:RbtWindowsDefault.full -Kind ExpandString
    return [pscustomobject]@{ Restored = 'WindowsDefault'; Reason = $null }
}

# ---------------------------------------------------------------------------
# Theme catalog
# ---------------------------------------------------------------------------

function Get-RbtRawBaseUrl {
    "https://raw.githubusercontent.com/$script:RbtRepository/$script:RbtRef"
}

function Get-RbtLocalThemesRoot {
    if (-not $script:RbtScriptRoot) { return $null }
    $candidate = Join-Path $script:RbtScriptRoot 'themes'
    if (Test-Path -LiteralPath (Join-Path $candidate 'index.json')) { return $candidate }
    return $null
}

function Enable-RbtTls12 {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    catch {
        Write-Verbose "Could not enable TLS 1.2: $_"
    }
}

function ConvertTo-RbtTheme {
    param($Entry, [string]$Kind, [string]$Origin, [string]$BaseLocation)
    [pscustomobject]@{
        Id           = [string]$Entry.id
        Name         = [string]$Entry.name
        Author       = [string]$Entry.author
        AddedBy      = [string]$Entry.addedBy
        Source       = [string]$Entry.source
        Notes        = [string]$Entry.notes
        Kind         = $Kind
        EmptyFile    = [string]$Entry.empty.file
        EmptySha256  = [string]$Entry.empty.sha256
        FullFile     = [string]$Entry.full.file
        FullSha256   = [string]$Entry.full.sha256
        Preview      = [string]$Entry.preview
        Origin       = $Origin
        BaseLocation = $BaseLocation
    }
}

function Get-RbtCatalog {
    <#
    .SYNOPSIS
        Returns all available themes: bundled or online themes plus your own imported themes.
    #>
    param([switch]$Offline)

    $themes = @()
    $warning = $null
    $dataRoot = Get-RbtDataRoot
    $cachedIndex = Join-Path $dataRoot 'index.json'
    $index = $null
    $origin = $null
    $base = $null

    $localRoot = Get-RbtLocalThemesRoot
    if ($localRoot) {
        $index = Get-Content -LiteralPath (Join-Path $localRoot 'index.json') -Raw -Encoding UTF8 | ConvertFrom-Json
        $origin = 'local'
        $base = $localRoot
    }
    elseif (-not $Offline) {
        try {
            Enable-RbtTls12
            $base = "$(Get-RbtRawBaseUrl)/themes"
            $response = Invoke-WebRequest -Uri "$base/index.json" -UseBasicParsing -TimeoutSec 20
            $content = $response.Content
            if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
            $index = $content | ConvertFrom-Json
            $origin = 'remote'
            if (-not (Test-Path -LiteralPath $dataRoot)) { New-Item -ItemType Directory -Path $dataRoot -Force | Out-Null }
            Set-Content -LiteralPath $cachedIndex -Value $content -Encoding UTF8
        }
        catch {
            $warning = "Could not download the theme list ($($_.Exception.Message)). Using themes saved on this PC."
        }
    }

    if (-not $index -and (Test-Path -LiteralPath $cachedIndex)) {
        $index = Get-Content -LiteralPath $cachedIndex -Raw -Encoding UTF8 | ConvertFrom-Json
        $origin = 'cache'
        $base = "$(Get-RbtRawBaseUrl)/themes"
    }

    if ($index) {
        foreach ($entry in $index.themes) {
            $themes += ConvertTo-RbtTheme -Entry $entry -Kind 'builtin' -Origin $origin -BaseLocation $base
        }
    }

    $customRoot = Join-Path $dataRoot 'custom'
    if (Test-Path -LiteralPath $customRoot) {
        foreach ($dir in Get-ChildItem -LiteralPath $customRoot -Directory) {
            $manifest = Join-Path $dir.FullName 'theme.json'
            if (-not (Test-Path -LiteralPath $manifest)) { continue }
            try {
                $entry = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8 | ConvertFrom-Json
                $themes += ConvertTo-RbtTheme -Entry $entry -Kind 'custom' -Origin 'custom' -BaseLocation $dir.FullName
            }
            catch {
                Write-Verbose "Skipping custom theme '$($dir.Name)': $_"
            }
        }
    }

    if ($themes.Count -eq 0 -and -not $warning) {
        $warning = 'No themes found. Connect to the internet once, or use the portable ZIP that includes all themes.'
    }

    return [pscustomobject]@{
        Themes  = @($themes | Sort-Object @{ Expression = { $_.Kind -ne 'builtin' } }, Name)
        Origin  = $origin
        Warning = $warning
    }
}

function Find-RbtTheme {
    param([Parameter(Mandatory)]$Catalog, [Parameter(Mandatory)][string]$Name)
    $wanted = $Name.Trim()
    $match = $Catalog.Themes | Where-Object { $_.Id -eq $wanted -or $_.Name -eq $wanted } | Select-Object -First 1
    if (-not $match) {
        $id = ConvertTo-RbtThemeId $wanted
        $match = $Catalog.Themes | Where-Object { $_.Id -eq $id -or (ConvertTo-RbtThemeId $_.Name) -eq $id } | Select-Object -First 1
    }
    return $match
}

function Get-RbtThemeIconPath {
    <#
    .SYNOPSIS
        Where the icon of a theme is stored on this PC. Every file version gets its
        own file name, so Windows never shows an old cached image for a new icon.
    #>
    param([Parameter(Mandatory)]$Theme, [ValidateSet('empty', 'full')][string]$Variant)
    $file = if ($Variant -eq 'empty') { $Theme.EmptyFile } else { $Theme.FullFile }
    if ($Theme.Kind -eq 'custom') { return (Join-Path $Theme.BaseLocation $file) }
    $sha = if ($Variant -eq 'empty') { $Theme.EmptySha256 } else { $Theme.FullSha256 }
    $short = if ($sha) { $sha.Substring(0, 8) } else { 'nohash' }
    return (Join-Path (Join-Path (Get-RbtDataRoot) "themes\$($Theme.Id)") "$($Theme.Id)-$Variant-$short.ico")
}

function Install-RbtTheme {
    <#
    .SYNOPSIS
        Makes sure both icons of a theme are on this PC and valid. Returns their paths.
    #>
    param([Parameter(Mandatory)]$Theme)

    $paths = @{}
    foreach ($variant in @('empty', 'full')) {
        $target = Get-RbtThemeIconPath -Theme $Theme -Variant $variant
        $expected = if ($variant -eq 'empty') { $Theme.EmptySha256 } else { $Theme.FullSha256 }
        $file = if ($variant -eq 'empty') { $Theme.EmptyFile } else { $Theme.FullFile }

        if (Test-Path -LiteralPath $target) {
            $hashOk = (-not $expected) -or ((Get-RbtSha256 $target) -eq $expected)
            if ($hashOk -and (Test-RbtIconFile $target).IsValid) {
                $paths[$variant] = $target
                continue
            }
            if ($Theme.Kind -eq 'custom') { throw "The $variant icon of '$($Theme.Name)' is damaged: $target" }
        }
        elseif ($Theme.Kind -eq 'custom') {
            throw "The $variant icon of '$($Theme.Name)' is missing: $target"
        }

        $dir = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $temp = "$target.download"
        try {
            if ($Theme.Origin -eq 'local') {
                Copy-Item -LiteralPath (Join-Path (Join-Path $Theme.BaseLocation $Theme.Id) $file) -Destination $temp -Force
            }
            elseif ($Offline) {
                throw "'$($Theme.Name)' is not saved on this PC yet and -Offline was used."
            }
            else {
                Enable-RbtTls12
                Invoke-WebRequest -Uri "$($Theme.BaseLocation)/$($Theme.Id)/$file" -OutFile $temp -UseBasicParsing -TimeoutSec 30
            }
            if ($expected -and (Get-RbtSha256 $temp) -ne $expected) {
                throw "The downloaded $variant icon of '$($Theme.Name)' does not match the expected checksum."
            }
            $check = Test-RbtIconFile $temp
            if (-not $check.IsValid) { throw "The $variant icon of '$($Theme.Name)' is not a valid icon: $($check.Reason)" }
            Move-Item -LiteralPath $temp -Destination $target -Force
        }
        finally {
            if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
        }
        $paths[$variant] = $target
    }
    return [pscustomobject]@{ EmptyPath = $paths['empty']; FullPath = $paths['full'] }
}

# ---------------------------------------------------------------------------
# Applying, detecting and importing themes
# ---------------------------------------------------------------------------

function Set-RbtTheme {
    <#
    .SYNOPSIS
        Applies a theme: saves the original settings once, then points the
        Recycle Bin icons to the theme's icons.
    #>
    param([Parameter(Mandatory)]$Theme)
    $paths = Install-RbtTheme -Theme $Theme
    $previous = Get-RbtIconLocations
    Save-RbtOriginalBackup | Out-Null
    # ",0" = first icon in the file. Without it, custom icons often do not
    # switch between empty and full.
    Set-RbtRegistryValue -Name '' -Data "$($paths.EmptyPath),0" -Kind ExpandString
    Set-RbtRegistryValue -Name 'empty' -Data "$($paths.EmptyPath),0" -Kind ExpandString
    Set-RbtRegistryValue -Name 'full' -Data "$($paths.FullPath),0" -Kind ExpandString
    return [pscustomobject]@{
        Theme             = $Theme
        EmptyPath         = $paths.EmptyPath
        FullPath          = $paths.FullPath
        PreviousLocations = @($previous.Empty, $previous.Full) | Where-Object { $_ }
    }
}

function Get-RbtActiveTheme {
    param($Catalog)
    $locations = Get-RbtIconLocations
    $state = 'Custom'
    $themeId = $null
    $themeName = $null
    $legacy = $false

    if (-not $locations.Empty -and -not $locations.Full) {
        $state = 'WindowsDefault'
    }
    elseif ((Test-RbtIsWindowsDefaultLocation $locations.Empty) -and ((-not $locations.Full) -or (Test-RbtIsWindowsDefaultLocation $locations.Full))) {
        $state = 'WindowsDefault'
    }
    elseif (Test-RbtLocationIsOurs $locations.Empty) {
        $leaf = Split-Path -Leaf (Split-RbtIconLocation $locations.Empty).ExpandedPath
        $match = [regex]::Match($leaf, '^(?<id>.+?)-empty(-[0-9a-f]{8}|-nohash)?\.ico$', 'IgnoreCase')
        if ($match.Success) {
            $state = 'Theme'
            $themeId = $match.Groups['id'].Value.ToLowerInvariant()
            $legacy = Test-RbtPathUnder (Split-RbtIconLocation $locations.Empty).ExpandedPath (Get-RbtLegacyRoot)
            if ($Catalog) {
                $theme = $Catalog.Themes | Where-Object { $_.Id -eq $themeId } | Select-Object -First 1
                if ($theme) { $themeName = $theme.Name }
            }
            if (-not $themeName) { $themeName = (Get-Culture).TextInfo.ToTitleCase($themeId.Replace('-', ' ')) }
        }
    }

    $label = switch ($state) {
        'WindowsDefault' { 'Windows default' }
        'Theme' { $themeName }
        default { 'Custom icon (not from this app)' }
    }
    return [pscustomobject]@{
        State         = $state
        ThemeId       = $themeId
        ThemeName     = $themeName
        Label         = $label
        Legacy        = $legacy
        EmptyLocation = $locations.Empty
        FullLocation  = $locations.Full
    }
}

function Get-RbtRandomTheme {
    param([Parameter(Mandatory)]$Catalog, [string]$ExcludeId)
    $choices = @($Catalog.Themes | Where-Object { $_.Id -ne $ExcludeId })
    if ($choices.Count -eq 0) { $choices = @($Catalog.Themes) }
    if ($choices.Count -eq 0) { return $null }
    return ($choices | Get-Random)
}

function Import-RbtTheme {
    <#
    .SYNOPSIS
        Adds your own two .ico files as a theme in your local collection.
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$EmptyPath,
        [Parameter(Mandatory)][string]$FullPath,
        $Catalog
    )
    foreach ($pair in @(@('empty', $EmptyPath), @('full', $FullPath))) {
        $check = Test-RbtIconFile $pair[1]
        if (-not $check.IsValid) { throw "The $($pair[0]) icon '$($pair[1])' cannot be used: $($check.Reason)" }
    }
    $Name = $Name.Trim()
    if (-not $Name) { throw 'Please give the theme a name.' }

    $customRoot = Join-Path (Get-RbtDataRoot) 'custom'
    $baseId = ConvertTo-RbtThemeId $Name
    $taken = @()
    if ($Catalog) { $taken += $Catalog.Themes | ForEach-Object { $_.Id } }
    if (Test-Path -LiteralPath $customRoot) { $taken += Get-ChildItem -LiteralPath $customRoot -Directory | ForEach-Object { $_.Name } }
    $id = $baseId
    $n = 2
    while ($taken -contains $id) { $id = "$baseId-$n"; $n++ }

    $dir = Join-Path $customRoot $id
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $manifest = [ordered]@{ id = $id; name = $Name; author = 'You'; addedBy = 'Imported on this PC' }
    foreach ($pair in @(@('empty', $EmptyPath), @('full', $FullPath))) {
        $sha = Get-RbtSha256 $pair[1]
        $file = "$id-$($pair[0])-$($sha.Substring(0, 8)).ico"
        Copy-Item -LiteralPath $pair[1] -Destination (Join-Path $dir $file) -Force
        $manifest[$pair[0]] = [ordered]@{ file = $file; sha256 = $sha }
    }
    $manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $dir 'theme.json') -Encoding UTF8
    $entry = Get-Content -LiteralPath (Join-Path $dir 'theme.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    return (ConvertTo-RbtTheme -Entry $entry -Kind 'custom' -Origin 'custom' -BaseLocation $dir)
}

# ---------------------------------------------------------------------------
# Refreshing the icon
# ---------------------------------------------------------------------------

function Initialize-RbtNative {
    if ('RecycleBinThemes.ShellRefresh' -as [type]) { return $true }
    $code = @'
using System;
using System.Runtime.InteropServices;

namespace RecycleBinThemes
{
    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellItem
    {
        [PreserveSig] int BindToHandler(IntPtr pbc, [In] ref Guid bhid, [In] ref Guid riid, out IntPtr ppv);
    }

    [ComImport, Guid("000214e3-0000-0000-c000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IShellView
    {
        [PreserveSig] int GetWindow(out IntPtr phwnd);
        [PreserveSig] int ContextSensitiveHelp(bool fEnterMode);
        [PreserveSig] int TranslateAccelerator(IntPtr pmsg);
        [PreserveSig] int EnableModeless(bool fEnable);
        [PreserveSig] int UIActivate(uint uState);
        [PreserveSig] int Refresh();
    }

    public static class ShellRefresh
    {
        [DllImport("shell32.dll")]
        static extern void SHChangeNotify(int wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "SHUpdateImageW")]
        static extern void SHUpdateImage(string pszHashItem, int iIndex, uint uFlags, int iImageIndex);

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, EntryPoint = "Shell_GetCachedImageIndexW")]
        static extern int Shell_GetCachedImageIndex(string pwszIconPath, int iIconIndex, uint uIconFlags);

        [DllImport("shell32.dll")]
        static extern int SHGetKnownFolderIDList([In] ref Guid rfid, uint dwFlags, IntPtr hToken, out IntPtr ppidl);

        [DllImport("shell32.dll")]
        static extern int SHGetKnownFolderItem([In] ref Guid rfid, uint flags, IntPtr hToken, [In] ref Guid riid, out IntPtr ppv);

        [DllImport("ole32.dll")]
        static extern void CoTaskMemFree(IntPtr pv);

        static readonly Guid FolderIdRecycleBin = new Guid("B7534046-3ECB-4C18-BE4E-64CD4CB7D6AC");
        static readonly Guid BhidSFViewObject = new Guid("3981e226-f559-11d3-8e3a-00c04f6837d5");
        const int SHCNE_UPDATEITEM = 0x00002000;
        const int SHCNE_ASSOCCHANGED = 0x08000000;
        const uint SHCNF_IDLIST = 0x0000;
        const uint SHCNF_FLUSH = 0x1000;

        // Tells the shell that a cached system image (the old icon) changed.
        public static bool UpdateImage(string path, int index)
        {
            int imageIndex = Shell_GetCachedImageIndex(path, index, 0);
            if (imageIndex < 0) return false;
            SHUpdateImage(path, index, 0, imageIndex);
            return true;
        }

        // Tells the shell that the Recycle Bin item itself changed.
        public static void NotifyRecycleBinItem()
        {
            Guid folder = FolderIdRecycleBin;
            IntPtr pidl;
            int hr = SHGetKnownFolderIDList(ref folder, 0, IntPtr.Zero, out pidl);
            if (hr != 0) Marshal.ThrowExceptionForHR(hr);
            try { SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_IDLIST | SHCNF_FLUSH, pidl, IntPtr.Zero); }
            finally { CoTaskMemFree(pidl); }
        }

        // Documented way to make the shell invalidate its icon cache.
        public static void NotifyAssociationsChanged()
        {
            SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSH, IntPtr.Zero, IntPtr.Zero);
        }

        // Refreshes the Recycle Bin's shell view.
        public static void RefreshRecycleBinView()
        {
            Guid folder = FolderIdRecycleBin;
            Guid itemIid = typeof(IShellItem).GUID;
            IntPtr itemPtr;
            int hr = SHGetKnownFolderItem(ref folder, 0, IntPtr.Zero, ref itemIid, out itemPtr);
            if (hr != 0) Marshal.ThrowExceptionForHR(hr);
            IShellItem item = (IShellItem)Marshal.GetObjectForIUnknown(itemPtr);
            Marshal.Release(itemPtr);
            try
            {
                Guid bhid = BhidSFViewObject;
                Guid viewIid = typeof(IShellView).GUID;
                IntPtr viewPtr;
                hr = item.BindToHandler(IntPtr.Zero, ref bhid, ref viewIid, out viewPtr);
                if (hr != 0) Marshal.ThrowExceptionForHR(hr);
                IShellView view = (IShellView)Marshal.GetObjectForIUnknown(viewPtr);
                Marshal.Release(viewPtr);
                try
                {
                    hr = view.Refresh();
                    if (hr < 0) Marshal.ThrowExceptionForHR(hr);
                }
                finally { Marshal.ReleaseComObject(view); }
            }
            finally { Marshal.ReleaseComObject(item); }
        }
    }
}
'@
    try {
        Add-Type -TypeDefinition $code -Language CSharp -ErrorAction Stop
        return $true
    }
    catch {
        Write-Verbose "Shell refresh helpers unavailable: $_"
        return $false
    }
}

function Update-RbtShellIcon {
    <#
    .SYNOPSIS
        Asks Windows to show the new icon without restarting Explorer.
        Not verified on a real desktop yet; the Explorer restart stays available.
    #>
    param([string[]]$PreviousLocations)
    $steps = @()
    if (-not (Initialize-RbtNative)) {
        return [pscustomobject]@{ Steps = @([pscustomobject]@{ Name = 'LoadHelpers'; Succeeded = $false; Error = 'Could not load the shell refresh helpers.' }) }
    }
    foreach ($location in $PreviousLocations) {
        $parsed = Split-RbtIconLocation $location
        if (-not $parsed) { continue }
        try {
            $ok = [RecycleBinThemes.ShellRefresh]::UpdateImage($parsed.ExpandedPath, $parsed.Index)
            $steps += [pscustomobject]@{ Name = 'UpdateImage'; Succeeded = $ok; Error = $(if ($ok) { $null } else { 'Image not in cache.' }) }
        }
        catch {
            $steps += [pscustomobject]@{ Name = 'UpdateImage'; Succeeded = $false; Error = $_.Exception.Message }
        }
    }
    $actions = [ordered]@{
        NotifyRecycleBinItem      = { [RecycleBinThemes.ShellRefresh]::NotifyRecycleBinItem() }
        NotifyAssociationsChanged = { [RecycleBinThemes.ShellRefresh]::NotifyAssociationsChanged() }
        RefreshRecycleBinView     = { [RecycleBinThemes.ShellRefresh]::RefreshRecycleBinView() }
    }
    foreach ($name in $actions.Keys) {
        try {
            & $actions[$name]
            $steps += [pscustomobject]@{ Name = $name; Succeeded = $true; Error = $null }
        }
        catch {
            $steps += [pscustomobject]@{ Name = $name; Succeeded = $false; Error = $_.Exception.Message }
        }
    }
    return [pscustomobject]@{ Steps = $steps }
}

function Restart-RbtExplorer {
    <#
    .SYNOPSIS
        Restarts Windows Explorer: the reliable fallback from earlier versions.
        Open File Explorer windows close and file copies in progress are interrupted.
    #>
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    # Windows normally restarts Explorer by itself. Start it if it did not.
    for ($i = 0; $i -lt 10; $i++) {
        Start-Sleep -Milliseconds 500
        if (Get-Process -Name explorer -ErrorAction SilentlyContinue) { return }
    }
    Start-Process -FilePath 'explorer.exe'
}

# ---------------------------------------------------------------------------
# Terminal interface
# ---------------------------------------------------------------------------

function Write-RbtLogo {
    Write-Host @"
 ___                _       ___ _        _____ _
| _ \___ __ _  _ __| |___  | _ |_)_ _   |_   _| |_  ___ _ __  ___ ___
|   / -_) _| || / _| / -_) | _ \ | ' \    | | | ' \/ -_) '  \/ -_|_-<
|_|_\___\__|\_, \__|_\___| |___/_|_||_|   |_| |_||_\___|_|_|_\___/__/
            |__/ v$script:RbtVersion by TechnoLuc

"@ -ForegroundColor Magenta
}

function Read-RbtYesNo {
    param([string]$Question, [bool]$Default = $true)
    $hint = if ($Default) { '[Y/n]' } else { '[y/N]' }
    $answer = Read-Host "$Question $hint"
    if (-not $answer) { return $Default }
    return $answer.Trim().ToLowerInvariant().StartsWith('y')
}

function Invoke-RbtAfterChange {
    <#
    .SYNOPSIS
        Refreshes the icon after a change and, when chosen, restarts Explorer.
    #>
    param([string[]]$PreviousLocations, [ValidateSet('Ask', 'Always', 'Never')][string]$RestartMode = 'Ask', [switch]$Quiet)
    $refresh = Update-RbtShellIcon -PreviousLocations $PreviousLocations
    $restart = $false
    switch ($RestartMode) {
        'Always' { $restart = $true }
        'Ask' {
            Write-Host 'Windows was asked to refresh the icon.' -ForegroundColor DarkGray
            $restart = Read-RbtYesNo 'Restart Windows Explorer to make sure the new icon shows? Open File Explorer windows will close.' $true
        }
    }
    if ($restart) {
        if (-not $Quiet) { Write-Host 'Restarting Windows Explorer...' -ForegroundColor DarkGray }
        Restart-RbtExplorer
    }
    elseif (-not $Quiet -and $RestartMode -ne 'Ask') {
        Write-Host "If the icon did not change yet, run again with -RestartExplorer or press F5 on the desktop." -ForegroundColor DarkGray
    }
    return [pscustomobject]@{ Refresh = $refresh; ExplorerRestarted = $restart }
}

function Invoke-RbtInteractive {
    param([switch]$Offline)
    $catalog = Get-RbtCatalog -Offline:$Offline
    while ($true) {
        Clear-Host
        Write-RbtLogo
        if ($catalog.Warning) { Write-Host $catalog.Warning -ForegroundColor DarkYellow; Write-Host '' }
        $active = Get-RbtActiveTheme -Catalog $catalog
        Write-Host 'Active: ' -ForegroundColor Yellow -NoNewline
        Write-Host $active.Label -ForegroundColor Green
        Write-Host ''
        Write-Host 'Select a theme:' -ForegroundColor Yellow
        $themes = @($catalog.Themes)
        for ($i = 0; $i -lt $themes.Count; $i++) {
            $marker = if ($themes[$i].Id -eq $active.ThemeId) { ' *' } else { '' }
            $suffix = if ($themes[$i].Kind -eq 'custom') { ' (yours)' } else { '' }
            Write-Host (" [{0}] {1}{2}{3}" -f ($i + 1), $themes[$i].Name, $suffix, $marker) -ForegroundColor Magenta
        }
        Write-Host ''
        Write-Host ' [R] Random theme      [I] Import your own icons' -ForegroundColor Cyan
        Write-Host ' [O] Restore original  [0] Windows default' -ForegroundColor Cyan
        Write-Host ' [G] Open the GUI      [Q] Quit' -ForegroundColor Cyan

        $choice = (Read-Host "`nChoice").Trim().ToUpperInvariant()
        $previous = Get-RbtIconLocations
        $previousLocations = @($previous.Empty, $previous.Full) | Where-Object { $_ }
        $changed = $false
        try {
            switch -Regex ($choice) {
                '^Q$' { return }
                '^G$' { Show-RbtGui -Offline:$Offline; $catalog = Get-RbtCatalog -Offline:$Offline; continue }
                '^0$' {
                    Set-RbtWindowsDefault | Out-Null
                    Write-Host 'Recycle Bin set to the Windows default icons.' -ForegroundColor Green
                    $changed = $true
                }
                '^O$' {
                    $result = Restore-RbtOriginal
                    switch ($result.Restored) {
                        'Original' { Write-Host 'Your original Recycle Bin icons are back.' -ForegroundColor Green; $changed = $true }
                        'WindowsDefault' { Write-Host "Recycle Bin set to the Windows default icons. $($result.Reason)" -ForegroundColor Green; $changed = $true }
                        default { Write-Host "Nothing to restore. $($result.Reason)" -ForegroundColor Yellow }
                    }
                }
                '^R$' {
                    $theme = Get-RbtRandomTheme -Catalog $catalog -ExcludeId $active.ThemeId
                    if (-not $theme) { throw 'No themes available.' }
                    Set-RbtTheme -Theme $theme | Out-Null
                    Write-Host "Random pick: $($theme.Name)!" -ForegroundColor Green
                    $changed = $true
                }
                '^I$' {
                    $emptyPath = (Read-Host 'Path to the EMPTY bin .ico').Trim().Trim('"')
                    $fullPath = (Read-Host 'Path to the FULL bin .ico').Trim().Trim('"')
                    $themeName = (Read-Host 'Name for your theme').Trim()
                    $theme = Import-RbtTheme -Name $themeName -EmptyPath $emptyPath -FullPath $fullPath -Catalog $catalog
                    Write-Host "Imported '$($theme.Name)'." -ForegroundColor Green
                    $catalog = Get-RbtCatalog -Offline:$Offline
                    if (Read-RbtYesNo 'Apply it now?' $true) {
                        Set-RbtTheme -Theme $theme | Out-Null
                        $changed = $true
                    }
                }
                '^\d+$' {
                    $number = [int]$choice
                    if ($number -lt 1 -or $number -gt $themes.Count) { throw "'$choice' is not one of the choices." }
                    $theme = $themes[$number - 1]
                    Set-RbtTheme -Theme $theme | Out-Null
                    Write-Host "Recycle Bin theme changed to $($theme.Name)." -ForegroundColor Green
                    $changed = $true
                }
                default { throw "'$choice' is not one of the choices." }
            }
            if ($changed) { Invoke-RbtAfterChange -PreviousLocations $previousLocations -RestartMode Ask | Out-Null }
        }
        catch {
            Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        }
        Read-Host 'Press Enter to continue' | Out-Null
    }
}

function Write-RbtOutput {
    param($Object, [switch]$Json, [string]$Text)
    if ($Json) { $Object | ConvertTo-Json -Depth 6 }
    elseif ($Text) { Write-Host $Text }
}

function Write-RbtError {
    param([string]$Message, [switch]$Json)
    if ($Json) { [pscustomobject]@{ error = $Message } | ConvertTo-Json }
    else { Write-Host "Error: $Message" -ForegroundColor Red }
}

function ConvertTo-RbtThemeSummary {
    param($Theme, $Active)
    [pscustomobject]@{
        id     = $Theme.Id
        name   = $Theme.Name
        author = $Theme.Author
        kind   = $Theme.Kind
        active = [bool]($Active -and $Active.ThemeId -eq $Theme.Id)
    }
}

function Invoke-RbtMain {
    <#
    .SYNOPSIS
        Entry point. Writes results to the pipeline and sets $script:RbtExitCode:
        0 = success, 1 = error, 2 = wrong usage.
    #>
    param([hashtable]$Options)
    $o = $Options
    $restartMode = if ($o.RestartExplorer) { 'Always' } else { 'Never' }
    try {
        if ($o.Version) { Write-RbtOutput -Json:$o.Json -Object ([pscustomobject]@{ version = $script:RbtVersion }) -Text $script:RbtVersion; $script:RbtExitCode = 0; return }

        $actions = @('Apply', 'Random', 'List', 'Current', 'Restore', 'Import', 'Gui') | Where-Object { $o[$_] }
        if (@($actions).Count -gt 1) { Write-RbtError -Json:$o.Json -Message "Use only one of: -$($actions -join ', -')."; $script:RbtExitCode = 2; return }
        if ($o.WindowsDefault -and -not $o.Restore) { Write-RbtError -Json:$o.Json -Message '-WindowsDefault only works together with -Restore.'; $script:RbtExitCode = 2; return }

        if ($o.Gui) {
            try {
                Show-RbtGui -Offline:$o.Offline
            }
            catch {
                # The GUI may run without a console window, so also show the error in a message box.
                try {
                    Add-Type -AssemblyName PresentationFramework
                    [System.Windows.MessageBox]::Show("Recycle Bin Themes could not start:`n`n$($_.Exception.Message)", 'Recycle Bin Themes', 'OK', 'Error') | Out-Null
                }
                catch { Write-Verbose "No message box available: $_" }
                throw
            }
            $script:RbtExitCode = 0
            return
        }
        if (@($actions).Count -eq 0) {
            if ($o.Json) { Write-RbtError -Json:$o.Json -Message 'Choose an action (for example -List) when using -Json.'; $script:RbtExitCode = 2; return }
            Invoke-RbtInteractive -Offline:$o.Offline
            $script:RbtExitCode = 0; return
        }

        $catalog = Get-RbtCatalog -Offline:$o.Offline
        if ($catalog.Warning -and -not $o.Json) { Write-Warning $catalog.Warning }

        if ($o.List) {
            $active = Get-RbtActiveTheme -Catalog $catalog
            $items = @($catalog.Themes | ForEach-Object { ConvertTo-RbtThemeSummary $_ $active })
            if ($o.Json) { ConvertTo-Json -InputObject $items -Depth 4 }
            else { $items | ForEach-Object { Write-Host ("{0,-18} {1}{2}" -f $_.id, $_.name, $(if ($_.active) { '  (active)' } else { '' })) } }
            $script:RbtExitCode = 0; return
        }
        if ($o.Current) {
            $active = Get-RbtActiveTheme -Catalog $catalog
            $out = [pscustomobject]@{ state = $active.State; id = $active.ThemeId; name = $active.Label; empty = $active.EmptyLocation; full = $active.FullLocation }
            Write-RbtOutput -Json:$o.Json -Object $out -Text $active.Label
            $script:RbtExitCode = 0; return
        }

        $previous = Get-RbtIconLocations
        $previousLocations = @($previous.Empty, $previous.Full) | Where-Object { $_ }
        $result = $null
        $message = $null

        if ($o.Apply -or $o.Random) {
            if ($o.Apply) {
                $theme = Find-RbtTheme -Catalog $catalog -Name $o.Apply
                if (-not $theme) { Write-RbtError -Json:$o.Json -Message "Theme '$($o.Apply)' not found. Use -List to see all themes."; $script:RbtExitCode = 1; return }
            }
            else {
                $theme = Get-RbtRandomTheme -Catalog $catalog -ExcludeId (Get-RbtActiveTheme -Catalog $catalog).ThemeId
                if (-not $theme) { Write-RbtError -Json:$o.Json -Message 'No themes available.'; $script:RbtExitCode = 1; return }
            }
            $applied = Set-RbtTheme -Theme $theme
            $result = [pscustomobject]@{ action = 'apply'; id = $theme.Id; name = $theme.Name; empty = $applied.EmptyPath; full = $applied.FullPath }
            $message = "Recycle Bin theme changed to $($theme.Name)."
        }
        elseif ($o.Import) {
            if (-not $o.Name -or -not $o.Empty -or -not $o.Full) { Write-RbtError -Json:$o.Json -Message '-Import needs -Name, -Empty and -Full.'; $script:RbtExitCode = 2; return }
            $theme = Import-RbtTheme -Name $o.Name -EmptyPath $o.Empty -FullPath $o.Full -Catalog $catalog
            $out = [pscustomobject]@{ action = 'import'; id = $theme.Id; name = $theme.Name }
            Write-RbtOutput -Json:$o.Json -Object $out -Text "Imported '$($theme.Name)'. Apply it with -Apply $($theme.Id)."
            $script:RbtExitCode = 0; return
        }
        elseif ($o.Restore) {
            $restored = if ($o.WindowsDefault) { Set-RbtWindowsDefault } else { Restore-RbtOriginal }
            $result = [pscustomobject]@{ action = 'restore'; restored = $restored.Restored; reason = $restored.Reason }
            $message = switch ($restored.Restored) {
                'Original' { 'Your original Recycle Bin icons are back.' }
                'WindowsDefault' { "Recycle Bin set to the Windows default icons. $($restored.Reason)".Trim() }
                default { "Nothing to restore. $($restored.Reason)" }
            }
            if ($restored.Restored -eq 'Nothing') { Write-RbtOutput -Json:$o.Json -Object $result -Text $message; $script:RbtExitCode = 0; return }
        }

        if ($o.NoRestart) { $restartMode = 'Never' }
        if (-not $o.Json) { Write-Host $message -ForegroundColor Green }
        $after = Invoke-RbtAfterChange -PreviousLocations $previousLocations -RestartMode $restartMode -Quiet:$o.Json
        $result | Add-Member -NotePropertyName explorerRestarted -NotePropertyValue $after.ExplorerRestarted
        if ($o.Json) { $result | ConvertTo-Json -Depth 4 }
        $script:RbtExitCode = 0; return
    }
    catch {
        Write-RbtError -Json:$o.Json -Message $_.Exception.Message
        $script:RbtExitCode = 1; return
    }
}

# ---------------------------------------------------------------------------
# Graphical interface (WPF)
# ---------------------------------------------------------------------------

function Get-RbtGuiXaml {
    @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Recycle Bin Themes" Width="880" Height="560" MinWidth="700" MinHeight="470"
        WindowStartupLocation="CenterScreen" UseLayoutRounding="True" SnapsToDevicePixels="True"
        FontFamily="Segoe UI" FontSize="13" Background="#FAFAFC">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="MinWidth" Value="92"/>
    </Style>
  </Window.Resources>
  <Grid Margin="18">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <DockPanel Grid.Row="0" Margin="0,0,0,14" LastChildFill="False">
      <Image x:Name="LogoImage" Width="30" Height="30" Margin="0,0,10,0" DockPanel.Dock="Left"/>
      <StackPanel DockPanel.Dock="Left" VerticalAlignment="Center">
        <TextBlock Text="Recycle Bin Themes" FontSize="20" FontWeight="SemiBold"/>
        <TextBlock x:Name="VersionText" Foreground="#6B6B80" FontSize="11"/>
      </StackPanel>
      <Border DockPanel.Dock="Right" Background="#EDE7F6" CornerRadius="12" Padding="12,5" VerticalAlignment="Center">
        <TextBlock x:Name="ActiveText" Foreground="#4A2C82" FontWeight="SemiBold" Text="Active: ..."/>
      </Border>
    </DockPanel>

    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="16"/>
        <ColumnDefinition Width="290"/>
      </Grid.ColumnDefinitions>

      <ListBox x:Name="ThemeList" Grid.Column="0" BorderBrush="#E0E0EA" Background="White"
               ScrollViewer.HorizontalScrollBarVisibility="Disabled" Padding="6"
               AutomationProperties.Name="Themes">
        <ListBox.ItemsPanel>
          <ItemsPanelTemplate>
            <WrapPanel/>
          </ItemsPanelTemplate>
        </ListBox.ItemsPanel>
        <ListBox.ItemContainerStyle>
          <Style TargetType="ListBoxItem">
            <Setter Property="AutomationProperties.Name" Value="{Binding Name}"/>
            <Setter Property="Padding" Value="4"/>
            <Setter Property="Margin" Value="2"/>
          </Style>
        </ListBox.ItemContainerStyle>
        <ListBox.ItemTemplate>
          <DataTemplate>
            <Grid Width="112" Height="112">
              <StackPanel VerticalAlignment="Center">
                <Image Source="{Binding EmptyImage}" Width="56" Height="56" RenderOptions.BitmapScalingMode="HighQuality"/>
                <TextBlock Text="{Binding Name}" TextAlignment="Center" TextWrapping="Wrap" Margin="4,8,4,0"/>
              </StackPanel>
              <Border Background="#7E57C2" CornerRadius="8" Padding="6,1" HorizontalAlignment="Right" VerticalAlignment="Top"
                      Visibility="{Binding ActiveVisibility}">
                <TextBlock Text="Active" Foreground="White" FontSize="10" FontWeight="SemiBold"/>
              </Border>
            </Grid>
          </DataTemplate>
        </ListBox.ItemTemplate>
      </ListBox>

      <Border Grid.Column="2" Background="White" BorderBrush="#E0E0EA" BorderThickness="1" CornerRadius="6" Padding="16">
        <DockPanel>
          <StackPanel DockPanel.Dock="Top">
            <TextBlock x:Name="PreviewName" FontSize="18" FontWeight="SemiBold" TextWrapping="Wrap" Text="Pick a theme"/>
            <TextBlock x:Name="PreviewCredit" Foreground="#6B6B80" TextWrapping="Wrap" Margin="0,2,0,12"/>
            <Grid Margin="0,0,0,8">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <StackPanel Grid.Column="0" HorizontalAlignment="Center">
                <Image x:Name="PreviewEmptyLarge" Width="96" Height="96" RenderOptions.BitmapScalingMode="HighQuality"/>
                <Image x:Name="PreviewEmptySmall" Width="32" Height="32" Margin="0,8,0,0" RenderOptions.BitmapScalingMode="HighQuality"/>
                <TextBlock Text="Empty" HorizontalAlignment="Center" Foreground="#6B6B80" Margin="0,4,0,0"/>
              </StackPanel>
              <StackPanel Grid.Column="1" HorizontalAlignment="Center">
                <Image x:Name="PreviewFullLarge" Width="96" Height="96" RenderOptions.BitmapScalingMode="HighQuality"/>
                <Image x:Name="PreviewFullSmall" Width="32" Height="32" Margin="0,8,0,0" RenderOptions.BitmapScalingMode="HighQuality"/>
                <TextBlock Text="Full" HorizontalAlignment="Center" Foreground="#6B6B80" Margin="0,4,0,0"/>
              </StackPanel>
            </Grid>
          </StackPanel>
          <StackPanel DockPanel.Dock="Bottom">
            <CheckBox x:Name="RestartCheck" IsChecked="True" Margin="0,0,0,10"
                      Content="Restart Explorer after a change (most reliable)"
                      ToolTip="Restarting Explorer makes sure the new icon shows. Open File Explorer windows will close."/>
            <WrapPanel>
              <Button x:Name="ApplyButton" Content="_Apply" IsDefault="True" FontWeight="SemiBold"/>
              <Button x:Name="RandomButton" Content="_Random"/>
              <Button x:Name="ImportButton" Content="_Import..."/>
              <Button x:Name="RestoreButton" Content="Re_store...">
                <Button.ContextMenu>
                  <ContextMenu>
                    <MenuItem x:Name="RestoreOriginalItem" Header="My _original settings"/>
                    <MenuItem x:Name="RestoreDefaultItem" Header="_Windows default icons"/>
                  </ContextMenu>
                </Button.ContextMenu>
              </Button>
            </WrapPanel>
          </StackPanel>
          <Grid/>
        </DockPanel>
      </Border>
    </Grid>

    <DockPanel Grid.Row="2" Margin="0,12,0,0">
      <Button x:Name="RestartButton" DockPanel.Dock="Right" Content="Restart _Explorer" Visibility="Collapsed" Margin="8,0,0,0"/>
      <TextBlock x:Name="StatusText" VerticalAlignment="Center" TextWrapping="Wrap" Foreground="#40405A" Text="Loading themes..."/>
    </DockPanel>
  </Grid>
</Window>
'@
}

function Get-RbtIconBitmap {
    <#
    .SYNOPSIS
        Loads the best matching image from an .ico file for WPF, without locking the file.
    #>
    param([Parameter(Mandatory)][string]$Path, [int]$Size = 96)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    try {
        $stream = New-Object System.IO.MemoryStream(, $bytes)
        $decoder = New-Object System.Windows.Media.Imaging.IconBitmapDecoder($stream, [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $frames = @($decoder.Frames | Sort-Object PixelWidth)
        $wanted = [int]($Size * 1.5)
        $frame = $frames | Where-Object { $_.PixelWidth -ge $wanted } | Select-Object -First 1
        if (-not $frame) { $frame = $frames[-1] }
        $frame.Freeze()
        return $frame
    }
    catch {
        # Fallback for icons WPF cannot decode.
        Add-Type -AssemblyName System.Drawing
        $icon = New-Object System.Drawing.Icon($Path, $Size * 2, $Size * 2)
        $bitmap = $icon.ToBitmap()
        $png = New-Object System.IO.MemoryStream
        $bitmap.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
        $bitmap.Dispose(); $icon.Dispose()
        $png.Position = 0
        $image = New-Object System.Windows.Media.Imaging.BitmapImage
        $image.BeginInit()
        $image.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $image.StreamSource = $png
        $image.EndInit()
        $image.Freeze()
        return $image
    }
}

function Show-RbtGui {
    param([switch]$Offline)

    if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
        throw 'The GUI needs a single-threaded PowerShell. Start it with: powershell -STA -File RecycleBinThemes.ps1 -Gui'
    }
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    $reader = New-Object System.Xml.XmlNodeReader ([xml](Get-RbtGuiXaml))
    $window = [Windows.Markup.XamlReader]::Load($reader)
    $ui = @{}
    foreach ($name in 'LogoImage', 'VersionText', 'ActiveText', 'ThemeList', 'PreviewName', 'PreviewCredit',
        'PreviewEmptyLarge', 'PreviewEmptySmall', 'PreviewFullLarge', 'PreviewFullSmall', 'RestartCheck',
        'ApplyButton', 'RandomButton', 'ImportButton', 'RestoreButton', 'RestoreOriginalItem', 'RestoreDefaultItem',
        'RestartButton', 'StatusText') {
        $ui[$name] = $window.FindName($name)
    }
    $ui.VersionText.Text = "v$script:RbtVersion by TechnoLuc"

    # Logo: local file when available, otherwise from GitHub (optional).
    try {
        $logo = if ($script:RbtScriptRoot -and (Test-Path (Join-Path $script:RbtScriptRoot 'assets\TL.png'))) {
            Join-Path $script:RbtScriptRoot 'assets\TL.png'
        }
        elseif (-not $Offline) { "$(Get-RbtRawBaseUrl)/assets/TL.png" }
        if ($logo) {
            $bitmap = New-Object System.Windows.Media.Imaging.BitmapImage([Uri]$logo)
            $ui.LogoImage.Source = $bitmap
            $window.Icon = $bitmap
        }
    }
    catch {
        Write-Verbose "Logo not loaded: $_"
    }

    $state = @{ Catalog = $null; Items = (New-Object System.Collections.ObjectModel.ObservableCollection[object]); Active = $null }
    $ui.ThemeList.ItemsSource = $state.Items

    $setStatus = {
        param([string]$Text, [bool]$ShowRestart = $false)
        $ui.StatusText.Text = $Text
        $ui.RestartButton.Visibility = if ($ShowRestart) { 'Visible' } else { 'Collapsed' }
    }
    $pump = {
        $window.Dispatcher.Invoke([Action] {}, [System.Windows.Threading.DispatcherPriority]::Background)
    }
    $updateActive = {
        $state.Active = Get-RbtActiveTheme -Catalog $state.Catalog
        $ui.ActiveText.Text = "Active: $($state.Active.Label)"
        foreach ($item in $state.Items) {
            $item.ActiveVisibility = if ($item.Id -eq $state.Active.ThemeId) { 'Visible' } else { 'Collapsed' }
        }
        $ui.ThemeList.Items.Refresh()
    }
    $showPreview = {
        $item = $ui.ThemeList.SelectedItem
        if (-not $item) { return }
        $ui.PreviewName.Text = $item.Name
        $credit = if ($item.Theme.Kind -eq 'custom') { 'Your own theme' } else { "By $($item.Theme.Author)" }
        $ui.PreviewCredit.Text = $credit
        $ui.PreviewEmptyLarge.Source = $item.EmptyImage
        $ui.PreviewFullLarge.Source = $item.FullImage
        $ui.PreviewEmptySmall.Source = $item.EmptySmall
        $ui.PreviewFullSmall.Source = $item.FullSmall
    }
    $addItem = {
        param($theme)
        $paths = Install-RbtTheme -Theme $theme
        $item = [pscustomobject]@{
            Id               = $theme.Id
            Name             = $theme.Name
            Theme            = $theme
            EmptyImage       = Get-RbtIconBitmap -Path $paths.EmptyPath -Size 96
            FullImage        = Get-RbtIconBitmap -Path $paths.FullPath -Size 96
            EmptySmall       = Get-RbtIconBitmap -Path $paths.EmptyPath -Size 32
            FullSmall        = Get-RbtIconBitmap -Path $paths.FullPath -Size 32
            ActiveVisibility = 'Collapsed'
        }
        $state.Items.Add($item)
        return $item
    }
    $afterChange = {
        param($previousLocations, [string]$doneText)
        & $updateActive
        Update-RbtShellIcon -PreviousLocations $previousLocations | Out-Null
        if ($ui.RestartCheck.IsChecked) {
            & $setStatus "$doneText Restarting Explorer..."
            & $pump
            Restart-RbtExplorer
            & $setStatus "$doneText Explorer was restarted."
        }
        else {
            & $setStatus "$doneText Icon not updated yet? Restart Explorer." $true
        }
    }
    $previousLocations = {
        $p = Get-RbtIconLocations
        @($p.Empty, $p.Full) | Where-Object { $_ }
    }
    $applyTheme = {
        param($theme)
        try {
            $before = & $previousLocations
            Set-RbtTheme -Theme $theme | Out-Null
            & $afterChange $before "$($theme.Name) applied."
        }
        catch {
            & $setStatus "Could not apply $($theme.Name): $($_.Exception.Message)"
        }
    }

    $ui.ThemeList.Add_SelectionChanged({ & $showPreview })
    $ui.ThemeList.Add_MouseDoubleClick({ if ($ui.ThemeList.SelectedItem) { & $applyTheme $ui.ThemeList.SelectedItem.Theme } })
    $ui.ApplyButton.Add_Click({
            if ($ui.ThemeList.SelectedItem) { & $applyTheme $ui.ThemeList.SelectedItem.Theme }
            else { & $setStatus 'Pick a theme first.' }
        })
    $ui.RandomButton.Add_Click({
            if ($state.Items.Count -eq 0) { return }
            $choices = @($state.Items | Where-Object { $_.Id -ne $state.Active.ThemeId })
            if ($choices.Count -eq 0) { $choices = @($state.Items) }
            $item = $choices | Get-Random
            $ui.ThemeList.SelectedItem = $item
            $ui.ThemeList.ScrollIntoView($item)
            & $applyTheme $item.Theme
        })
    $ui.RestoreButton.Add_Click({
            $menu = $ui.RestoreButton.ContextMenu
            $menu.PlacementTarget = $ui.RestoreButton
            $menu.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
            $menu.IsOpen = $true
        })
    $ui.RestoreOriginalItem.Add_Click({
            try {
                $before = & $previousLocations
                $result = Restore-RbtOriginal
                switch ($result.Restored) {
                    'Original' { & $afterChange $before 'Your original icons are back.' }
                    'WindowsDefault' { & $afterChange $before 'Windows default icons restored.' }
                    default { & $setStatus "Nothing to restore. $($result.Reason)" }
                }
            }
            catch { & $setStatus "Could not restore: $($_.Exception.Message)" }
        })
    $ui.RestoreDefaultItem.Add_Click({
            try {
                $before = & $previousLocations
                Set-RbtWindowsDefault | Out-Null
                & $afterChange $before 'Windows default icons restored.'
            }
            catch { & $setStatus "Could not restore: $($_.Exception.Message)" }
        })
    $ui.ImportButton.Add_Click({
            try {
                $dialog = New-Object Microsoft.Win32.OpenFileDialog
                $dialog.Filter = 'Icons (*.ico)|*.ico'
                $dialog.Title = 'Choose the icon for the EMPTY Recycle Bin'
                if (-not $dialog.ShowDialog($window)) { return }
                $emptyPath = $dialog.FileName
                $dialog.Title = 'Choose the icon for the FULL Recycle Bin'
                $dialog.FileName = ''
                if (-not $dialog.ShowDialog($window)) { return }
                $fullPath = $dialog.FileName
                $suggested = ([IO.Path]::GetFileNameWithoutExtension($emptyPath) -replace '[-_ ]?empty$', '')
                $themeName = $suggested
                try {
                    Add-Type -AssemblyName Microsoft.VisualBasic
                    $themeName = [Microsoft.VisualBasic.Interaction]::InputBox('Name for your theme:', 'Import theme', $suggested)
                }
                catch { Write-Verbose "InputBox unavailable: $_" }
                if (-not $themeName) { return }
                $theme = Import-RbtTheme -Name $themeName -EmptyPath $emptyPath -FullPath $fullPath -Catalog $state.Catalog
                $state.Catalog = Get-RbtCatalog -Offline:$Offline
                $item = & $addItem $theme
                $ui.ThemeList.SelectedItem = $item
                $ui.ThemeList.ScrollIntoView($item)
                & $updateActive
                & $setStatus "Imported '$($theme.Name)'. Press Apply to use it."
            }
            catch { & $setStatus "Import failed: $($_.Exception.Message)" }
        })
    $ui.RestartButton.Add_Click({
            $answer = [System.Windows.MessageBox]::Show($window,
                "Windows Explorer will restart. Open File Explorer windows will close and file copies in progress will be interrupted.`n`nContinue?",
                'Restart Explorer', 'YesNo', 'Question')
            if ($answer -eq 'Yes') {
                Restart-RbtExplorer
                & $setStatus 'Explorer was restarted.'
            }
        })

    $window.Add_ContentRendered({
            try {
                $state.Catalog = Get-RbtCatalog -Offline:$Offline
                $failed = @()
                $total = @($state.Catalog.Themes).Count
                $n = 0
                foreach ($theme in $state.Catalog.Themes) {
                    $n++
                    & $setStatus "Loading themes ($n of $total)..."
                    & $pump
                    try { & $addItem $theme | Out-Null }
                    catch { $failed += $theme.Name }
                }
                & $updateActive
                $activeItem = $state.Items | Where-Object { $_.Id -eq $state.Active.ThemeId } | Select-Object -First 1
                if ($activeItem) { $ui.ThemeList.SelectedItem = $activeItem; $ui.ThemeList.ScrollIntoView($activeItem) }
                elseif ($state.Items.Count -gt 0) { $ui.ThemeList.SelectedIndex = 0 }
                $ui.ThemeList.Focus() | Out-Null
                $text = 'Pick a theme and press Apply. Double-click works too.'
                if ($failed.Count -gt 0) { $text = "Could not load: $($failed -join ', '). $text" }
                if ($state.Catalog.Warning) { $text = "$($state.Catalog.Warning) $text" }
                & $setStatus $text
            }
            catch {
                & $setStatus "Could not load themes: $($_.Exception.Message)"
            }
        })

    $window.ShowDialog() | Out-Null
}

# ---------------------------------------------------------------------------
# Start
# ---------------------------------------------------------------------------

if ($LoadOnly) { return }

$rbtOptions = @{}
foreach ($key in $PSBoundParameters.Keys) { $rbtOptions[$key] = $PSBoundParameters[$key] }
$script:RbtExitCode = 0
Invoke-RbtMain -Options $rbtOptions
# Only use exit codes when started as a file; "exit" would close the window
# of someone who ran the script with "irm ... | iex".
if ($script:RbtScriptPath -and $script:RbtExitCode -ne 0) { exit $script:RbtExitCode }
