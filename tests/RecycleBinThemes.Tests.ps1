# Pester 5 tests for Recycle Bin Themes.
# Run: Invoke-Pester ./tests
# Note: dot-sourcing the script creates variables named after its parameters
# ($Json, $Current, $Name, ...). Tests avoid those names for their own variables.

BeforeDiscovery {
    $script:themeDirs = Get-ChildItem -Path (Join-Path $PSScriptRoot '..\themes') -Directory |
        ForEach-Object { @{ ThemeId = $_.Name; ThemeDir = $_.FullName } }
}

BeforeAll {
    $script:repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
    $script:scriptFile = Join-Path $repoRoot 'RecycleBinThemes.ps1'
    . $scriptFile -LoadOnly

    $script:testRoot = Join-Path ([IO.Path]::GetTempPath()) ("rbt-tests-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $testRoot | Out-Null
    $env:RBT_DATA_ROOT = Join-Path $testRoot 'data'
    $script:savedUserProfile = $env:USERPROFILE
    $env:USERPROFILE = Join-Path $testRoot 'profile'

    $script:sampleEmpty = Join-Path $repoRoot 'themes/kirby/kirby-empty.ico'
    $script:sampleFull = Join-Path $repoRoot 'themes/kirby/kirby-full.ico'

    function New-TestFile {
        param([string]$FileName, [byte[]]$Bytes)
        $path = Join-Path $testRoot $FileName
        [IO.File]::WriteAllBytes($path, $Bytes)
        return $path
    }

    # Minimal .ico with one PNG image of the given size.
    function New-TestIcoBytes {
        param([int]$Size = 48)
        $png = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A) + [byte[]](1..24)
        $header = New-Object byte[] 22
        [BitConverter]::GetBytes([uint16]0).CopyTo($header, 0)
        [BitConverter]::GetBytes([uint16]1).CopyTo($header, 2)
        [BitConverter]::GetBytes([uint16]1).CopyTo($header, 4)
        $header[6] = [byte]($Size % 256)
        $header[7] = [byte]($Size % 256)
        [BitConverter]::GetBytes([uint32]$png.Length).CopyTo($header, 14)
        [BitConverter]::GetBytes([uint32]22).CopyTo($header, 18)
        return [byte[]]($header + $png)
    }

    # In-memory registry used instead of the real one.
    function Reset-FakeRegistry {
        param([bool]$KeyExists = $true, [hashtable]$Values = @{})
        $global:RbtFakeRegistry = @{ KeyExists = $KeyExists; Values = @{} }
        foreach ($k in $Values.Keys) { $global:RbtFakeRegistry.Values[$k] = $Values[$k] }
    }

    function Use-FakeRegistry {
        Mock Get-RbtRegistrySnapshot {
            $snap = [pscustomobject]@{ KeyExists = $global:RbtFakeRegistry.KeyExists; Values = @{} }
            foreach ($n in '', 'empty', 'full') {
                if ($global:RbtFakeRegistry.KeyExists -and $global:RbtFakeRegistry.Values.ContainsKey($n)) {
                    $v = $global:RbtFakeRegistry.Values[$n]
                    $snap.Values[$n] = [pscustomobject]@{ Exists = $true; Kind = $v.Kind; Data = $v.Data }
                }
                else {
                    $snap.Values[$n] = [pscustomobject]@{ Exists = $false; Kind = $null; Data = $null }
                }
            }
            $snap
        }
        Mock Set-RbtRegistryValue {
            $global:RbtFakeRegistry.KeyExists = $true
            $global:RbtFakeRegistry.Values[$Name] = @{ Kind = $Kind; Data = $Data }
        }
        Mock Remove-RbtRegistryValue { $global:RbtFakeRegistry.Values.Remove($Name) }
        Mock Remove-RbtRegistryKeyIfEmpty {
            if ($global:RbtFakeRegistry.Values.Count -eq 0) { $global:RbtFakeRegistry.KeyExists = $false }
        }
        Mock Update-RbtShellIcon { [pscustomobject]@{ Steps = @() } }
        Mock Restart-RbtExplorer { }
    }

    function Clear-TestData {
        if (Test-Path $env:RBT_DATA_ROOT) { Remove-Item $env:RBT_DATA_ROOT -Recurse -Force }
    }
}

AfterAll {
    Remove-Item $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Variable -Name RbtFakeRegistry -Scope Global -ErrorAction SilentlyContinue
    $env:RBT_DATA_ROOT = $null
    $env:USERPROFILE = $savedUserProfile
}

Describe 'Theme folders' {
    It '<ThemeId> has a valid theme.json' -ForEach $themeDirs {
        $manifestFile = Join-Path $ThemeDir 'theme.json'
        $manifestFile | Should -Exist
        $manifest = Get-Content $manifestFile -Raw | ConvertFrom-Json
        $manifest.name | Should -Not -BeNullOrEmpty
        $manifest.author | Should -Not -BeNullOrEmpty
    }

    It '<ThemeId> has valid empty and full icons' -ForEach $themeDirs {
        foreach ($variant in 'empty', 'full') {
            $result = Test-RbtIconFile (Join-Path $ThemeDir "$ThemeId-$variant.ico")
            $result.Reason | Should -BeNullOrEmpty
            $result.IsValid | Should -BeTrue
        }
    }

    It '<ThemeId> has a preview' -ForEach $themeDirs {
        ((Test-Path (Join-Path $ThemeDir 'preview.gif')) -or (Test-Path (Join-Path $ThemeDir 'preview.png'))) | Should -BeTrue
    }

    It 'themes/index.json is up to date' {
        $pwshExe = (Get-Process -Id $PID).Path
        & $pwshExe -NoProfile -File (Join-Path $repoRoot 'tools/Build-ThemeIndex.ps1') -Check | Out-Null
        $LASTEXITCODE | Should -Be 0
    }

    It 'index lists every theme folder exactly once' {
        $index = Get-Content (Join-Path $repoRoot 'themes/index.json') -Raw | ConvertFrom-Json
        @($index.themes.id) | Should -Be @($themeDirs.ThemeId | Sort-Object)
    }

    It 'contains the nine original themes plus Garbage Bin and Scooby Doo' {
        $ids = @($themeDirs.ThemeId)
        foreach ($expected in 'bulbasaul', 'dachshund', 'french-fries', 'kanna', 'kirby', 'minecraft-chest', 'patrick-star', 'pop-cat', 'sword-kirby', 'garbage-bin', 'scooby-doo') {
            $ids | Should -Contain $expected
        }
    }
}

Describe 'Test-RbtIconFile' {
    It 'accepts a minimal PNG-based icon' {
        (Test-RbtIconFile (New-TestFile 'ok.ico' (New-TestIcoBytes 48))).IsValid | Should -BeTrue
    }
    It 'rejects a text file' {
        $r = Test-RbtIconFile (New-TestFile 'text.ico' ([Text.Encoding]::ASCII.GetBytes('<html>404 Not Found</html> padding padding')))
        $r.IsValid | Should -BeFalse
        $r.Reason | Should -Match 'header'
    }
    It 'rejects a truncated icon' {
        $bytes = New-TestIcoBytes 48
        $r = Test-RbtIconFile (New-TestFile 'cut.ico' $bytes[0..25])
        $r.IsValid | Should -BeFalse
    }
    It 'rejects icons that only contain tiny images' {
        (Test-RbtIconFile (New-TestFile 'tiny.ico' (New-TestIcoBytes 16))).Reason | Should -Match '32x32'
    }
    It 'rejects a missing file' {
        (Test-RbtIconFile (Join-Path $testRoot 'nope.ico')).IsValid | Should -BeFalse
    }
    It 'treats a size byte of 0 as 256 pixels' {
        (Test-RbtIconFile (New-TestFile 'big.ico' (New-TestIcoBytes 256))).Sizes | Should -Contain 256
    }
}

Describe 'Helpers' {
    It 'splits icon locations' -ForEach @(
        @{ Location = 'C:\x\kirby-empty.ico,0'; ExpectedPath = 'C:\x\kirby-empty.ico'; ExpectedIndex = 0 }
        @{ Location = '%SystemRoot%\System32\imageres.dll,-55'; ExpectedPath = '%SystemRoot%\System32\imageres.dll'; ExpectedIndex = -55 }
        @{ Location = '"C:\with space\a.ico", 0'; ExpectedPath = 'C:\with space\a.ico'; ExpectedIndex = 0 }
        @{ Location = 'C:\no-index.ico'; ExpectedPath = 'C:\no-index.ico'; ExpectedIndex = 0 }
    ) {
        $parsed = Split-RbtIconLocation $Location
        $parsed.Path | Should -Be $ExpectedPath
        $parsed.Index | Should -Be $ExpectedIndex
    }
    It 'makes theme ids' -ForEach @(
        @{ In = 'Pop Cat'; Out = 'pop-cat' }
        @{ In = '  My  Bin!! '; Out = 'my-bin' }
        @{ In = '***'; Out = 'custom' }
    ) {
        ConvertTo-RbtThemeId $In | Should -Be $Out
    }
    It 'recognises the Windows default icon' {
        Test-RbtIsWindowsDefaultLocation '%SystemRoot%\System32\imageres.dll,-54' | Should -BeTrue
        Test-RbtIsWindowsDefaultLocation 'C:\x.ico,0' | Should -BeFalse
    }
    It 'GUI XAML is well-formed XML' {
        { [xml](Get-RbtGuiXaml) } | Should -Not -Throw
    }
}

Describe 'Catalog and installing themes' {
    BeforeEach { Clear-TestData }

    It 'finds bundled themes next to the script' {
        $catalog = Get-RbtCatalog
        $catalog.Origin | Should -Be 'local'
        $catalog.Themes.Count | Should -Be 11
    }
    It 'finds themes by id or name' {
        $catalog = Get-RbtCatalog
        (Find-RbtTheme -Catalog $catalog -Name 'POP CAT').Id | Should -Be 'pop-cat'
        (Find-RbtTheme -Catalog $catalog -Name 'minecraft-chest').Name | Should -Be 'Minecraft Chest'
        Find-RbtTheme -Catalog $catalog -Name 'does-not-exist' | Should -BeNullOrEmpty
    }
    It 'copies icons to a unique, versioned path and verifies them' {
        $theme = Find-RbtTheme -Catalog (Get-RbtCatalog) -Name 'kirby'
        $paths = Install-RbtTheme -Theme $theme
        $paths.EmptyPath | Should -Exist
        (Split-Path -Leaf $paths.EmptyPath) | Should -Match '^kirby-empty-[0-9a-f]{8}\.ico$'
        Get-RbtSha256 $paths.FullPath | Should -Be $theme.FullSha256
    }
    It 'replaces a damaged cached icon' {
        $theme = Find-RbtTheme -Catalog (Get-RbtCatalog) -Name 'kirby'
        $paths = Install-RbtTheme -Theme $theme
        Set-Content -LiteralPath $paths.EmptyPath -Value 'broken'
        $again = Install-RbtTheme -Theme $theme
        Get-RbtSha256 $again.EmptyPath | Should -Be $theme.EmptySha256
    }
    It 'refuses a theme whose checksum does not match' {
        $theme = Find-RbtTheme -Catalog (Get-RbtCatalog) -Name 'kirby'
        $theme.EmptySha256 = ('0' * 64)
        { Install-RbtTheme -Theme $theme } | Should -Throw '*checksum*'
    }
}

Describe 'Backup, apply and restore' {
    BeforeAll { Use-FakeRegistry }
    BeforeEach { Clear-TestData }

    It 'restores a foreign custom icon with its original registry type' {
        Reset-FakeRegistry -Values @{
            ''      = @{ Kind = 'String'; Data = 'D:\icons\mine-empty.ico' }
            'empty' = @{ Kind = 'String'; Data = 'D:\icons\mine-empty.ico' }
            'full'  = @{ Kind = 'String'; Data = 'D:\icons\mine-full.ico' }
        }
        $theme = Find-RbtTheme -Catalog (Get-RbtCatalog) -Name 'kirby'
        $applied = Set-RbtTheme -Theme $theme
        $global:RbtFakeRegistry.Values['empty'].Data | Should -Be "$($applied.EmptyPath),0"
        $global:RbtFakeRegistry.Values['full'].Data | Should -Be "$($applied.FullPath),0"
        $global:RbtFakeRegistry.Values[''].Data | Should -Be "$($applied.EmptyPath),0"
        $global:RbtFakeRegistry.Values['full'].Kind | Should -Be 'ExpandString'

        (Restore-RbtOriginal).Restored | Should -Be 'Original'
        $global:RbtFakeRegistry.Values['empty'].Data | Should -Be 'D:\icons\mine-empty.ico'
        $global:RbtFakeRegistry.Values['full'].Data | Should -Be 'D:\icons\mine-full.ico'
        $global:RbtFakeRegistry.Values['full'].Kind | Should -Be 'String'
    }

    It 'removes values and the key again when they did not exist' {
        Reset-FakeRegistry -KeyExists $false
        Set-RbtTheme -Theme (Find-RbtTheme -Catalog (Get-RbtCatalog) -Name 'pop-cat') | Out-Null
        $global:RbtFakeRegistry.KeyExists | Should -BeTrue
        Restore-RbtOriginal | Out-Null
        $global:RbtFakeRegistry.Values.Count | Should -Be 0
        $global:RbtFakeRegistry.KeyExists | Should -BeFalse
    }

    It 'removes only the values that were missing' {
        Reset-FakeRegistry -Values @{
            'empty' = @{ Kind = 'ExpandString'; Data = $script:RbtWindowsDefault.empty }
            'full'  = @{ Kind = 'ExpandString'; Data = $script:RbtWindowsDefault.full }
        }
        Set-RbtTheme -Theme (Find-RbtTheme -Catalog (Get-RbtCatalog) -Name 'pop-cat') | Out-Null
        Restore-RbtOriginal | Out-Null
        $global:RbtFakeRegistry.Values.ContainsKey('') | Should -BeFalse
        $global:RbtFakeRegistry.Values['empty'].Data | Should -Be $script:RbtWindowsDefault.empty
    }

    It 'never overwrites an existing backup' {
        Reset-FakeRegistry -Values @{ 'empty' = @{ Kind = 'String'; Data = 'D:\orig.ico' }; 'full' = @{ Kind = 'String'; Data = 'D:\orig-full.ico' } }
        $catalog = Get-RbtCatalog
        Set-RbtTheme -Theme (Find-RbtTheme -Catalog $catalog -Name 'kirby') | Out-Null
        Set-RbtTheme -Theme (Find-RbtTheme -Catalog $catalog -Name 'kanna') | Out-Null
        $backup = Read-RbtBackup
        ($backup.values | Where-Object name -eq 'empty').data | Should -Be 'D:\orig.ico'
    }

    It 'treats a theme from version 3 as "Windows default" for the original' {
        $legacy = Join-Path $env:USERPROFILE 'Pictures\RecycleBinThemes\kirby-empty.ico'
        Reset-FakeRegistry -Values @{ 'empty' = @{ Kind = 'String'; Data = "$legacy,0" }; 'full' = @{ Kind = 'String'; Data = "$legacy,0" } }
        Set-RbtTheme -Theme (Find-RbtTheme -Catalog (Get-RbtCatalog) -Name 'pop-cat') | Out-Null
        (Read-RbtBackup).source | Should -Be 'assumed-windows-default'
        Restore-RbtOriginal | Out-Null
        $global:RbtFakeRegistry.Values['full'].Data | Should -Be $script:RbtWindowsDefault.full
    }

    It 'falls back to Windows defaults when there is no backup but an old theme is active' {
        $legacy = Join-Path $env:USERPROFILE 'Pictures\RecycleBinThemes\kirby-empty.ico'
        Reset-FakeRegistry -Values @{ 'empty' = @{ Kind = 'String'; Data = "$legacy,0" } }
        (Restore-RbtOriginal).Restored | Should -Be 'WindowsDefault'
        $global:RbtFakeRegistry.Values['empty'].Data | Should -Be $script:RbtWindowsDefault.empty
    }

    It 'reports nothing to restore on a clean system' {
        Reset-FakeRegistry -KeyExists $false
        (Restore-RbtOriginal).Restored | Should -Be 'Nothing'
        Should -Invoke Set-RbtRegistryValue -Times 0 -Exactly -Scope It
    }

    It 'sets the Windows default icons and keeps a backup' {
        Reset-FakeRegistry -Values @{ 'empty' = @{ Kind = 'String'; Data = 'D:\orig.ico' } }
        Set-RbtWindowsDefault | Out-Null
        $global:RbtFakeRegistry.Values['full'].Data | Should -Be '%SystemRoot%\System32\imageres.dll,-54'
        $global:RbtFakeRegistry.Values['empty'].Kind | Should -Be 'ExpandString'
        Read-RbtBackup | Should -Not -BeNullOrEmpty
    }
}

Describe 'Detecting the active theme' {
    BeforeAll { Use-FakeRegistry }
    BeforeEach { Clear-TestData }

    It 'detects Windows default when nothing is set' {
        Reset-FakeRegistry -KeyExists $false
        (Get-RbtActiveTheme).State | Should -Be 'WindowsDefault'
    }
    It 'detects Windows default icons' {
        Reset-FakeRegistry -Values @{ 'empty' = @{ Kind = 'ExpandString'; Data = $script:RbtWindowsDefault.empty }; 'full' = @{ Kind = 'ExpandString'; Data = $script:RbtWindowsDefault.full } }
        (Get-RbtActiveTheme).State | Should -Be 'WindowsDefault'
    }
    It 'detects an applied theme' {
        Reset-FakeRegistry
        $catalog = Get-RbtCatalog
        Set-RbtTheme -Theme (Find-RbtTheme -Catalog $catalog -Name 'minecraft-chest') | Out-Null
        $active = Get-RbtActiveTheme -Catalog $catalog
        $active.State | Should -Be 'Theme'
        $active.ThemeId | Should -Be 'minecraft-chest'
        $active.Label | Should -Be 'Minecraft Chest'
    }
    It 'detects a theme applied by version 3' {
        $legacy = Join-Path $env:USERPROFILE 'Pictures\RecycleBinThemes\patrick-star-empty.ico'
        Reset-FakeRegistry -Values @{ 'empty' = @{ Kind = 'String'; Data = "$legacy,0" } }
        $active = Get-RbtActiveTheme -Catalog (Get-RbtCatalog)
        $active.ThemeId | Should -Be 'patrick-star'
        $active.Legacy | Should -BeTrue
    }
    It 'reports a foreign custom icon' {
        Reset-FakeRegistry -Values @{ 'empty' = @{ Kind = 'String'; Data = 'D:\icons\x.ico' } }
        (Get-RbtActiveTheme).State | Should -Be 'Custom'
    }
}

Describe 'Importing and random themes' {
    BeforeAll { Use-FakeRegistry }
    BeforeEach { Clear-TestData; Reset-FakeRegistry }

    It 'imports two icons as a custom theme' {
        $theme = Import-RbtTheme -Name 'My Bin' -EmptyPath $sampleEmpty -FullPath $sampleFull -Catalog (Get-RbtCatalog)
        $theme.Id | Should -Be 'my-bin'
        $theme.Kind | Should -Be 'custom'
        $catalog = Get-RbtCatalog
        (Find-RbtTheme -Catalog $catalog -Name 'My Bin').Kind | Should -Be 'custom'
        $paths = Install-RbtTheme -Theme (Find-RbtTheme -Catalog $catalog -Name 'my-bin')
        $paths.EmptyPath | Should -Exist
    }
    It 'never reuses the id of an existing theme' {
        $theme = Import-RbtTheme -Name 'Kirby' -EmptyPath $sampleEmpty -FullPath $sampleFull -Catalog (Get-RbtCatalog)
        $theme.Id | Should -Be 'kirby-2'
    }
    It 'refuses invalid icons' {
        $bad = New-TestFile 'bad.ico' ([Text.Encoding]::ASCII.GetBytes('not an icon at all, really not'))
        { Import-RbtTheme -Name 'Bad' -EmptyPath $bad -FullPath $sampleFull } | Should -Throw '*cannot be used*'
    }
    It 'random never picks the active theme' {
        $catalog = Get-RbtCatalog
        1..20 | ForEach-Object { (Get-RbtRandomTheme -Catalog $catalog -ExcludeId 'kirby').Id | Should -Not -Be 'kirby' }
    }
}

Describe 'Command line' {
    BeforeAll { Use-FakeRegistry }
    BeforeEach { Clear-TestData; Reset-FakeRegistry -KeyExists $false }

    It '-List -Json returns all themes' {
        $out = Invoke-RbtMain -Options @{ List = $true; Json = $true }
        $items = $out -join "`n" | ConvertFrom-Json
        @($items).Count | Should -Be 11
        $script:RbtExitCode | Should -Be 0
    }
    It '-Apply applies a theme without restarting Explorer by default' {
        $out = Invoke-RbtMain -Options @{ Apply = 'kanna'; Json = $true }
        $script:RbtExitCode | Should -Be 0
        ($out -join "`n" | ConvertFrom-Json).id | Should -Be 'kanna'
        (Get-RbtActiveTheme).ThemeId | Should -Be 'kanna'
        Should -Invoke Update-RbtShellIcon -Times 1 -Exactly -Scope It
        Should -Invoke Restart-RbtExplorer -Times 0 -Exactly -Scope It
    }
    It '-RestartExplorer restarts Explorer once' {
        Invoke-RbtMain -Options @{ Apply = 'kanna'; RestartExplorer = $true; Json = $true } | Out-Null
        Should -Invoke Restart-RbtExplorer -Times 1 -Exactly -Scope It
    }
    It '-Current -Json reports the active theme' {
        Invoke-RbtMain -Options @{ Apply = 'pop-cat'; Json = $true } | Out-Null
        $out = Invoke-RbtMain -Options @{ Current = $true; Json = $true }
        $info = $out -join "`n" | ConvertFrom-Json
        $info.id | Should -Be 'pop-cat'
        $info.state | Should -Be 'Theme'
    }
    It '-Restore brings back the original state' {
        Invoke-RbtMain -Options @{ Apply = 'pop-cat'; Json = $true } | Out-Null
        Invoke-RbtMain -Options @{ Restore = $true; Json = $true } | Out-Null
        $global:RbtFakeRegistry.KeyExists | Should -BeFalse
    }
    It 'returns 1 for an unknown theme' {
        Invoke-RbtMain -Options @{ Apply = 'nope'; Json = $true } 2>$null | Out-Null
        $script:RbtExitCode | Should -Be 1
    }
    It 'returns 2 when two actions are combined' {
        Invoke-RbtMain -Options @{ List = $true; Random = $true } 2>$null | Out-Null
        $script:RbtExitCode | Should -Be 2
    }
    It 'returns 2 for -WindowsDefault without -Restore' {
        Invoke-RbtMain -Options @{ WindowsDefault = $true } 2>$null | Out-Null
        $script:RbtExitCode | Should -Be 2
    }
}

Describe 'Windows integration' -Tag 'Windows' -Skip:(-not $IsWindows -and $PSVersionTable.PSEdition -eq 'Core') {
    BeforeAll {
        $script:savedRegistryPath = $script:RbtRegistryPath
        $script:RbtRegistryPath = 'Software\RecycleBinThemesTests\DefaultIcon'
        Remove-Item 'HKCU:\Software\RecycleBinThemesTests' -Recurse -Force -ErrorAction SilentlyContinue
    }
    AfterAll {
        Remove-Item 'HKCU:\Software\RecycleBinThemesTests' -Recurse -Force -ErrorAction SilentlyContinue
        $script:RbtRegistryPath = $savedRegistryPath
    }
    BeforeEach { Clear-TestData }

    It 'writes, detects and restores real registry values (test key)' {
        $catalog = Get-RbtCatalog
        $applied = Set-RbtTheme -Theme (Find-RbtTheme -Catalog $catalog -Name 'kirby')
        $key = Get-Item 'HKCU:\Software\RecycleBinThemesTests\DefaultIcon'
        $key.GetValue('full', $null, 'DoNotExpandEnvironmentNames') | Should -Be "$($applied.FullPath),0"
        $key.GetValueKind('full') | Should -Be 'ExpandString'
        (Get-RbtActiveTheme -Catalog $catalog).ThemeId | Should -Be 'kirby'
        Restore-RbtOriginal | Out-Null
        Test-Path 'HKCU:\Software\RecycleBinThemesTests\DefaultIcon' | Should -BeFalse
    }

    It 'keeps REG_SZ values as REG_SZ after restore (test key)' {
        New-Item 'HKCU:\Software\RecycleBinThemesTests\DefaultIcon' -Force | Out-Null
        New-ItemProperty 'HKCU:\Software\RecycleBinThemesTests\DefaultIcon' -Name 'empty' -Value 'D:\x.ico' -PropertyType String | Out-Null
        Set-RbtTheme -Theme (Find-RbtTheme -Catalog (Get-RbtCatalog) -Name 'kanna') | Out-Null
        Restore-RbtOriginal | Out-Null
        $key = Get-Item 'HKCU:\Software\RecycleBinThemesTests\DefaultIcon'
        $key.GetValueKind('empty') | Should -Be 'String'
        $key.GetValueNames() | Should -Not -Contain 'full'
    }

    It 'compiles the shell refresh helpers' {
        Initialize-RbtNative | Should -BeTrue
        'RecycleBinThemes.ShellRefresh' -as [type] | Should -Not -BeNullOrEmpty
    }

    It 'loads the GUI XAML and finds all named controls' -Skip:([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
        Add-Type -AssemblyName PresentationFramework
        $window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml](Get-RbtGuiXaml))))
        foreach ($n in 'ThemeList', 'ApplyButton', 'RandomButton', 'ImportButton', 'RestoreButton', 'RestartButton', 'StatusText', 'RestartCheck', 'RestoreOriginalItem', 'RestoreDefaultItem', 'PreviewEmptyLarge', 'PreviewFullSmall') {
            $window.FindName($n) | Should -Not -BeNullOrEmpty
        }
    }

    It 'decodes every theme icon for the GUI' {
        Add-Type -AssemblyName PresentationCore
        $catalog = Get-RbtCatalog
        foreach ($theme in $catalog.Themes) {
            $paths = Install-RbtTheme -Theme $theme
            (Get-RbtIconBitmap -Path $paths.EmptyPath -Size 96).PixelWidth | Should -BeGreaterThan 0
            (Get-RbtIconBitmap -Path $paths.FullPath -Size 32).PixelWidth | Should -BeGreaterThan 0
        }
    }
}
