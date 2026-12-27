<#
    .SYNOPSIS
    Runs the OZO-Customize-Windows-ISOs unit tests.
    .DESCRIPTION
    Imports Pester 5.5 or later explicitly, because Windows PowerShell 5.1 ships with Pester 3.4, then runs every test in the Tests\Unit folder. The unit tests replace the disk-image commands, oscdimg and OZOLogger with fakes (Tests\Support\OZOTestFakes.ps1), so they need no elevation and never mount or build an ISO; they must not be run in an elevated session. They take the OZO, OZOLogger and OZOFiles modules from the repositories cloned beside this one. Run the script in both PowerShell 7 and Windows PowerShell 5.1.

    The script exits with 0 when the whole run passed, and with 1 when a test, a test file or a setup block failed, so a test file that fails to load also fails the run. It never exits with the number of failures, as it once did, which a caller that keeps only the low eight bits of an exit code, such as Git Bash, read as 0 for 256 failures. It writes a warning naming each skipped test, with the reason given to Set-ItResult -Skipped -Because, if any, and then one line with the number of skipped tests, "Skipped tests: 0". Skipped tests don't change the exit code unless -ExpectedSkipped is given. It refuses to run in an elevated session, exiting with 1, so that a mock that fails to load can never mount or build an ISO.
    .PARAMETER Output
    Specifies the Pester output verbosity: None, Normal, Detailed or Diagnostic. The default is Normal.
    .PARAMETER Path
    Specifies the test file or folder to run. The default is the Tests\Unit folder beside this script. Use it to run one file, such as Tests\Unit\Requires.Tests.ps1 from 32-bit Windows PowerShell 5.1.
    .PARAMETER ExpectedSkipped
    Specifies the number of skipped tests this run must have. With any other number the script writes an error and exits with 1, even when no test failed, so a run that skips more tests than it should can't pass for a full one. The default, -1, doesn't check the number.
    .EXAMPLE
    pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
    Runs the unit tests in PowerShell 7.
    .EXAMPLE
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
    Runs the unit tests in Windows PowerShell 5.1.
    .EXAMPLE
    pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1 -ExpectedSkipped 0
    Runs the unit tests in PowerShell 7, and fails the run unless no test is skipped.
    .EXAMPLE
    C:\Windows\SysWOW64\WindowsPowerShell\v1.0\powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1 -Path .\Tests\Unit\Requires.Tests.ps1 -ExpectedSkipped 0
    Runs one test file in 32-bit Windows PowerShell 5.1, and fails the run if any of its tests is skipped.
#>

# Parameters
[CmdletBinding()]
Param (
    [Parameter(Mandatory = $false)][ValidateSet("None", "Normal", "Detailed", "Diagnostic")][String]$Output = "Normal",
    [Parameter(Mandatory = $false)][String]$Path = "",
    [Parameter(Mandatory = $false)][ValidateRange(-1, 2147483647)][Int32]$ExpectedSkipped = -1
)
# Determine if the session is elevated
If ((New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList ([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -eq $true) {
    # Session is elevated; refuse to run, because a mock that failed to load could then mount or build an ISO
    Write-Error -Message "Run the unit tests in a session that isn't elevated. They mock every change and never need Administrator rights." -ErrorAction Continue
    exit 1
}
# Import Pester 5.5 or later; Windows PowerShell 5.1 ships with Pester 3.4
Import-Module -Name Pester -MinimumVersion 5.5.0 -ErrorAction Stop
# Determine if no test file or folder was given; the default is set here, because Windows PowerShell 5.1 leaves $PSScriptRoot empty in a parameter's default value under -File
If ([String]::IsNullOrEmpty($Path) -eq $true) {
    # None given; run every test in the Unit folder beside this script
    $Path = Join-Path -Path $PSScriptRoot -ChildPath "Unit"
}
# Configure Pester to run the unit tests
$Configuration = New-PesterConfiguration
$Configuration.Run.Path = $Path
$Configuration.Run.PassThru = $true
$Configuration.Output.Verbosity = $Output
# Run the tests
$Result = Invoke-Pester -Configuration $Configuration
# Get the skipped tests
$SkippedTests = @($Result.Skipped | Where-Object { $null -ne $_ })
# Iterate over the skipped tests; warn about each one, so a skip is never silent
ForEach ($Test in $SkippedTests) {
    # Get the reason that Set-ItResult -Skipped -Because recorded; a test skipped with -Skip, or without -Because, records none
    $Reason = (@($Test.ErrorRecord | Where-Object { $null -ne $_ } | ForEach-Object { $_.Exception.Message -replace '^is skipped(, because |$)', '' } | Where-Object { [String]::IsNullOrWhiteSpace($_) -eq $false }) -join "; ")
    # Determine if no reason was recorded
    If ([String]::IsNullOrEmpty($Reason) -eq $true) {
        # No reason; say so
        $Reason = "no reason given"
    }
    # Warn, naming the test and the reason
    Write-Warning -Message ("Skipped: " + $Test.ExpandedPath + " (" + $Reason + ")")
}
# Report the number of skipped tests in every run, even when it is 0, so a record of the run can state it and a run that skips more than the last one shows
Write-Information -MessageData ("Skipped tests: " + $SkippedTests.Count) -InformationAction Continue
# Report the PowerShell and Pester versions in the verbose stream
Write-Verbose -Message ("PowerShell " + $PSVersionTable.PSVersion + ", Pester " + (Get-Module -Name Pester).Version)
# Determine if the run did not pass; a container that fails to load or a failed BeforeAll leaves its tests uncounted, so FailedCount alone can be 0
If ($Result.Result -ne "Passed") {
    # Run did not pass; exit with 1, never with the number of failures, because a caller that keeps only the low eight bits would read 256 failures as 0
    exit 1
}
# Determine if a number of skipped tests was asked for and this run has another
If ($ExpectedSkipped -ge 0 -and $SkippedTests.Count -ne $ExpectedSkipped) {
    # Another number; report it and exit with 1, because the run didn't test what it was expected to
    Write-Error -Message ("The run skipped " + $SkippedTests.Count + " test(s), and -ExpectedSkipped asked for exactly " + $ExpectedSkipped + ". The warnings above name each skipped test and its reason.") -ErrorAction Continue
    exit 1
}
# Run passed; exit with 0, so the caller sees success
exit 0
