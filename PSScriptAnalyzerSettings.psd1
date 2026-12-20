@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # The terminal interface is interactive and colourful on purpose.
        'PSAvoidUsingWriteHost',
        # State-changing functions are internal and called from the CLI/GUI,
        # which already ask for confirmation where it matters.
        'PSUseShouldProcessForStateChangingFunctions',
        # Get-RbtIconLocations returns two locations (empty and full).
        'PSUseSingularNouns'
    )
    Rules        = @{
        # Windows 11 ships Windows PowerShell 5.1; PowerShell 7 is supported too.
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.4')
        }
    }
}
