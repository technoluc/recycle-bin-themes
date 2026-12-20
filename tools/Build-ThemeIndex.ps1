<#
.SYNOPSIS
    Generates themes/index.json from the theme folders.

.DESCRIPTION
    Every theme folder contains <id>-empty.ico, <id>-full.ico, theme.json and
    optionally preview.gif or preview.png. This script validates the icons and
    writes the index with SHA-256 checksums that the app uses to verify downloads.

    Run it after adding or changing a theme:  pwsh ./tools/Build-ThemeIndex.ps1
    Use -Check in CI to fail when the index is out of date.
#>
[CmdletBinding()]
param([switch]$Check)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $repoRoot 'RecycleBinThemes.ps1') -LoadOnly

$themesRoot = Join-Path $repoRoot 'themes'
$themes = @()
$problems = @()

foreach ($dir in Get-ChildItem -LiteralPath $themesRoot -Directory | Sort-Object Name) {
    $id = $dir.Name
    if ($id -ne (ConvertTo-RbtThemeId $id)) { $problems += "$id`: folder name must be lowercase letters, digits and dashes."; continue }
    $manifestPath = Join-Path $dir.FullName 'theme.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) { $problems += "$id`: theme.json is missing."; continue }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $manifest.name) { $problems += "$id`: theme.json needs a name." }
    if (-not $manifest.author) { $problems += "$id`: theme.json needs an author (use 'Unknown' if unknown)." }

    $entry = [ordered]@{
        id      = $id
        name    = [string]$manifest.name
        author  = [string]$manifest.author
        addedBy = [string]$manifest.addedBy
    }
    if ($manifest.source) { $entry.source = [string]$manifest.source }
    if ($manifest.notes) { $entry.notes = [string]$manifest.notes }

    foreach ($variant in 'empty', 'full') {
        $file = "$id-$variant.ico"
        $path = Join-Path $dir.FullName $file
        $iconCheck = Test-RbtIconFile $path
        if (-not $iconCheck.IsValid) { $problems += "$id`: $file - $($iconCheck.Reason)"; continue }
        $entry[$variant] = [ordered]@{
            file   = $file
            sha256 = Get-RbtSha256 $path
            bytes  = (Get-Item -LiteralPath $path).Length
            sizes  = @($iconCheck.Sizes)
        }
    }
    foreach ($preview in 'preview.gif', 'preview.png') {
        if (Test-Path -LiteralPath (Join-Path $dir.FullName $preview)) { $entry.preview = $preview; break }
    }
    if (-not $entry.preview) { $problems += "$id`: preview.gif or preview.png is missing." }
    $themes += [pscustomobject]$entry
}

if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Host "ERROR $_" -ForegroundColor Red }
    exit 1
}

$index = [ordered]@{ schemaVersion = 1; themes = $themes }
$indexJson = ($index | ConvertTo-Json -Depth 6) -replace "`r`n", "`n"
$indexPath = Join-Path $themesRoot 'index.json'

if ($Check) {
    # Compare the content, not the formatting: Windows PowerShell 5.1 and
    # PowerShell 7 format JSON differently.
    $existingIndex = if (Test-Path -LiteralPath $indexPath) { Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }
    $normalizedExisting = if ($existingIndex) { $existingIndex | ConvertTo-Json -Depth 6 -Compress } else { '' }
    $normalizedNew = $indexJson | ConvertFrom-Json | ConvertTo-Json -Depth 6 -Compress
    if ($normalizedExisting -ne $normalizedNew) {
        Write-Host 'themes/index.json is out of date. Run: pwsh ./tools/Build-ThemeIndex.ps1' -ForegroundColor Red
        exit 1
    }
    Write-Host "themes/index.json is up to date ($($themes.Count) themes)."
    exit 0
}

[System.IO.File]::WriteAllText($indexPath, $indexJson + "`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Wrote themes/index.json with $($themes.Count) themes."
