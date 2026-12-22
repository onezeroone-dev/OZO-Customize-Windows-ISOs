# PSScriptAnalyzer settings for the OZO-Customize-Windows-ISOs repository.
# Run from the repository root:
#   Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
# Information-level findings (such as trailing whitespace) are checked separately with -Severity Information.
@{
    # Report errors and warnings
    Severity = @('Error', 'Warning')
}
