# Tests of the test runner itself, Tests\Invoke-UnitTests.ps1: its exit codes (0 or 1, never the number of failures), the line that states the number of skipped tests, and -ExpectedSkipped; each test starts the runner in a new process of this edition, on a folder of small test files written into the TestDrive
BeforeAll {
    # Refuse to run elevated, as every other unit test file does
    If ((New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList ([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -eq $true) {
        throw "Run the unit tests in a session that isn't elevated."
    }
    $script:Runner = (Resolve-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath "..\Invoke-UnitTests.ps1")).ProviderPath
    # The child is the program this session runs in, so a 5.1 run tests the runner in 5.1 and a 7 run tests it in 7, with this session's module path
    $script:Exe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    # Write one folder of test files for each case; every name starts with OZO.Test.Runner, which no real test has
    $script:Case = @{}
    ForEach ($Entry in @(
        @{ Name = "Pass"; Body = 'Describe "OZO.Test.Runner pass" { It "passes" { $true | Should -BeTrue } }' }
        @{ Name = "Fail1"; Body = 'Describe "OZO.Test.Runner fail" { It "passes" { $true | Should -BeTrue }; It "fails" { $false | Should -BeTrue } }' }
        @{ Name = "Fail256"; Body = 'Describe "OZO.Test.Runner fail" { It "fails <_>" -ForEach (1..256) { $false | Should -BeTrue } }' }
        @{ Name = "NoLoad"; Body = 'Describe "OZO.Test.Runner unfinished" { It "never runs" {' }
        @{ Name = "Skip2"; Body = 'Describe "OZO.Test.Runner skip" { It "passes" { $true | Should -BeTrue }; It "skips with a reason" { Set-ItResult -Skipped -Because "OZO.Test.Runner reason" }; It "skips without one" -Skip { $true | Should -BeTrue } }' }
    )) {
        $Folder = Join-Path -Path $TestDrive -ChildPath ("Runner\" + $Entry.Name)
        $null = New-Item -ItemType Directory -Path $Folder -Force
        [System.IO.File]::WriteAllText((Join-Path -Path $Folder -ChildPath "OZO.Test.Runner.Tests.ps1"), ($Entry.Body + "`r`n"), [System.Text.Encoding]::ASCII)
        $script:Case[$Entry.Name] = $Folder
    }

    # Run the runner on one case's folder in a new process; return its output and its exit code, read in PowerShell, which keeps all 32 bits of it
    Function Invoke-Runner {
        Param ([String]$Case, [String[]]$Arguments = @())
        $global:LASTEXITCODE = -999
        # Standard error is merged so the runner's errors show in the output; a 5.1 child's stderr can become an ErrorRecord, so keep the preference at Continue
        $ErrorActionPreference = "Continue"
        $Lines = @(& $script:Exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script:Runner -Path $script:Case[$Case] @Arguments 2>&1 | ForEach-Object { [String]$_ })
        return [PSCustomObject]@{ Out = ($Lines -join "`n"); Lines = $Lines; Code = $LASTEXITCODE }
    }
}

Describe "The test runner, Invoke-UnitTests.ps1" {
    It "exits 0 and reports 'Skipped tests: 0' when every test passes" {
        $Run = Invoke-Runner -Case "Pass"
        $Run.Out | Should -Match "Passed: 1,"
        $Run.Out | Should -Match "(?m)^Skipped tests: 0\s*$"
        $Run.Code | Should -Be 0
    }
    It "exits 1 when one test fails" {
        $Run = Invoke-Runner -Case "Fail1"
        $Run.Out | Should -Match "Passed: 1,"
        $Run.Out | Should -Match "Failed: 1,"
        $Run.Code | Should -Be 1
    }
    It "regression: exits 1, not 256, when 256 tests fail, because a caller that keeps only the low eight bits of an exit code would read 256 as 0" {
        $Run = Invoke-Runner -Case "Fail256"
        # The child really had 256 failures, so the old exit code would have been 256
        $Run.Out | Should -Match "Failed: 256,"
        $Run.Code | Should -Be 1
    }
    It "exits 1 when a test file can't be loaded, though no test is counted as failed" {
        $Run = Invoke-Runner -Case "NoLoad"
        $Run.Out | Should -Match "Failed: 0,"
        $Run.Code | Should -Be 1
    }
    It "warns about each skipped test with its reason, reports 'Skipped tests: 2', and still exits 0" {
        $Run = Invoke-Runner -Case "Skip2"
        $Run.Out | Should -Match "Passed: 1,"
        $Flat = $Run.Out -replace "\s+", " "
        $Flat | Should -Match ([Regex]::Escape("Skipped: OZO.Test.Runner skip.skips with a reason (OZO.Test.Runner reason)"))
        $Flat | Should -Match ([Regex]::Escape("Skipped: OZO.Test.Runner skip.skips without one (no reason given)"))
        $Run.Out | Should -Match "(?m)^Skipped tests: 2\s*$"
        $Run.Code | Should -Be 0
    }
    It "exits <Code> with -ExpectedSkipped <Expected> when <Actual> test(s) are skipped and none fails" -ForEach @(
        @{ Case = "Skip2"; Actual = 2; Expected = 2; Code = 0 }
        @{ Case = "Skip2"; Actual = 2; Expected = 0; Code = 1 }
        @{ Case = "Skip2"; Actual = 2; Expected = 3; Code = 1 }
        @{ Case = "Pass"; Actual = 0; Expected = 0; Code = 0 }
        @{ Case = "Pass"; Actual = 0; Expected = 1; Code = 1 }
    ) {
        $Run = Invoke-Runner -Case $Case -Arguments @("-ExpectedSkipped", [String]$Expected)
        $Run.Out | Should -Match ("(?m)^Skipped tests: " + $Actual + "\s*$")
        $Flat = $Run.Out -replace "\s+", " "
        # The error names both numbers, and is written only when they differ
        $Message = [Regex]::Escape("The run skipped " + $Actual + " test(s), and -ExpectedSkipped asked for exactly " + $Expected + ".")
        If ($Code -eq 0) { $Flat | Should -Not -Match $Message } Else { $Flat | Should -Match $Message }
        $Run.Code | Should -Be $Code
    }
}
