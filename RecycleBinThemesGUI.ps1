<#
.SYNOPSIS
    Starts the graphical interface of Recycle Bin Themes.

.DESCRIPTION
    Kept so the existing one-liners keep working:
        irm get.technoluc.nl/bin | iex
        irm https://raw.githubusercontent.com/technoluc/recycle-bin-themes/main/RecycleBinThemesGUI.ps1 | iex

    When this file sits next to RecycleBinThemes.ps1 (git clone or portable ZIP)
    it starts that file. Otherwise it downloads RecycleBinThemes.ps1 from the
    same version on GitHub and starts it with -Gui.
#>

# The release workflow replaces 'main' with the release tag in release assets.
$rbtGuiRef = 'main'
$rbtGuiLocal = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'RecycleBinThemes.ps1' } else { $null }

if ($rbtGuiLocal -and (Test-Path -LiteralPath $rbtGuiLocal)) {
    & $rbtGuiLocal -Gui
}
else {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    catch {
        Write-Verbose "Could not enable TLS 1.2: $_"
    }
    $rbtGuiCode = Invoke-RestMethod -UseBasicParsing -Uri "https://raw.githubusercontent.com/technoluc/recycle-bin-themes/$rbtGuiRef/RecycleBinThemes.ps1"
    & ([scriptblock]::Create($rbtGuiCode)) -Gui
}
