<#
.SYNOPSIS
    Builds the portable ZIP and the standalone release assets in ./dist.

.DESCRIPTION
    The ZIP contains everything needed to use Recycle Bin Themes offline:
    the script, all theme icons, and two double-click launchers.
    With -Ref (for example v4.0.0) the scripts download from that tag
    instead of 'main' when they need to fetch anything online.
#>
[CmdletBinding()]
param([string]$Ref = 'main')

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $repoRoot 'RecycleBinThemes.ps1') -LoadOnly
$appVersion = $script:RbtVersion

$dist = Join-Path $repoRoot 'dist'
$stage = Join-Path $dist "RecycleBinThemes-$appVersion"
if (Test-Path $dist) { Remove-Item $dist -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null

function Copy-WithRef {
    param([string]$Source, [string]$Destination, [string]$Pattern)
    $text = [IO.File]::ReadAllText($Source)
    $text = $text.Replace($Pattern, $Pattern.Replace("'main'", "'$Ref'"))
    [IO.File]::WriteAllText($Destination, $text, (New-Object System.Text.UTF8Encoding($true)))
}

# Scripts (UTF-8 with BOM so Windows PowerShell 5.1 reads them correctly).
Copy-WithRef (Join-Path $repoRoot 'RecycleBinThemes.ps1') (Join-Path $stage 'RecycleBinThemes.ps1') "`$script:RbtRef = 'main'"
Copy-WithRef (Join-Path $repoRoot 'RecycleBinThemesGUI.ps1') (Join-Path $stage 'RecycleBinThemesGUI.ps1') "`$rbtGuiRef = 'main'"

# Double-click launchers (CRLF line endings for cmd.exe).
$guiLauncher = "@echo off`r`nstart `"`" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"%~dp0RecycleBinThemes.ps1`" -Gui`r`n"
$cliLauncher = "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File `"%~dp0RecycleBinThemes.ps1`"`r`n"
[IO.File]::WriteAllText((Join-Path $stage 'Recycle Bin Themes.cmd'), $guiLauncher, (New-Object System.Text.ASCIIEncoding))
[IO.File]::WriteAllText((Join-Path $stage 'Recycle Bin Themes (terminal).cmd'), $cliLauncher, (New-Object System.Text.ASCIIEncoding))

# Themes: icons and metadata only (previews are for the README).
$themesOut = Join-Path $stage 'themes'
New-Item -ItemType Directory -Path $themesOut | Out-Null
Copy-Item (Join-Path $repoRoot 'themes/index.json') $themesOut
$index = Get-Content (Join-Path $repoRoot 'themes/index.json') -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($theme in $index.themes) {
    $dir = New-Item -ItemType Directory -Path (Join-Path $themesOut $theme.id)
    foreach ($file in $theme.empty.file, $theme.full.file, 'theme.json') {
        Copy-Item (Join-Path $repoRoot "themes/$($theme.id)/$file") $dir.FullName
    }
}

New-Item -ItemType Directory -Path (Join-Path $stage 'assets') | Out-Null
Copy-Item (Join-Path $repoRoot 'assets/TL.png') (Join-Path $stage 'assets')
foreach ($doc in 'README.md', 'CREDITS.md', 'CHANGELOG.md') {
    Copy-Item (Join-Path $repoRoot $doc) $stage
}

$zip = Join-Path $dist "RecycleBinThemes-$appVersion-portable.zip"
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip
Copy-Item (Join-Path $stage 'RecycleBinThemes.ps1') $dist
Copy-Item (Join-Path $stage 'RecycleBinThemesGUI.ps1') $dist

$sums = Get-ChildItem $dist -File | Sort-Object Name | ForEach-Object { "$((Get-RbtSha256 $_.FullName))  $($_.Name)" }
[IO.File]::WriteAllText((Join-Path $dist 'SHA256SUMS.txt'), (($sums -join "`n") + "`n"))
Remove-Item $stage -Recurse -Force

Write-Host "Built release $appVersion (ref $Ref) in dist/:"
Get-ChildItem $dist | ForEach-Object { Write-Host ("  {0,-45} {1,10:N0} bytes" -f $_.Name, $_.Length) }
