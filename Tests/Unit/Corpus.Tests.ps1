# Runs every case of the shared build.json corpus (contract/corpus/expected.json) through the Windows tool's validator
# and compares the (code, pointer) pairs with the manifest's windows column exactly, order included.
# Where windowsPartPending is true, pairs at /windows or below are dropped from both sides first (the windows part
# isn't designed yet), and the test title says so.

BeforeDiscovery {
    $CorpusFolder = Join-Path -Path $PSScriptRoot -ChildPath "..\..\contract\corpus"
    $Manifest = [System.IO.File]::ReadAllText((Join-Path -Path $CorpusFolder -ChildPath "expected.json"), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    # Known disagreements with the manifest, judged from errors.md to be the corpus's error: path to reason. None today.
    $KnownCorpusFailures = New-Object -TypeName "System.Collections.Generic.Dictionary[String,String]" -ArgumentList ([System.StringComparer]::Ordinal)
    $Cases = ForEach ($Case in $Manifest.cases) {
        $Pending = ($null -ne $Case.PSObject.Properties["windowsPartPending"] -and $Case.windowsPartPending -eq $true)
        $Reason = $null
        [Void]$KnownCorpusFailures.TryGetValue([String]$Case.path, [Ref]$Reason)
        @{
            Path     = [String]$Case.path
            Mode     = [String]$Case.mode
            Pending  = $Pending
            Filter   = $(If ($Pending -eq $true) { " (windowsPartPending: pairs at /windows dropped)" } Else { "" })
            Expected = @($Case.expected.windows | ForEach-Object { [String]$_.code + " " + [String]$_.pointer })
            Skip     = ($null -ne $Reason)
            Reason   = $Reason
        }
    }
    Write-Verbose -Message ("Corpus cases: " + @($Cases).Count)
}

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\..\Source\OZOBuildJson.ps1")
    $script:CorpusFolder = Join-Path -Path $PSScriptRoot -ChildPath "..\..\contract\corpus"

    Function Select-OZOTestPair {
        # Drops /windows pairs when the case's windows part is pending, and returns the rest as "code pointer" strings
        Param ([String[]]$Pair, [Boolean]$Pending)
        ForEach ($Item in $Pair) {
            $Pointer = $Item.Substring($Item.IndexOf(" ") + 1)
            If ($Pending -eq $true -and ([String]::Equals($Pointer, "/windows", [System.StringComparison]::Ordinal) -or $Pointer.StartsWith("/windows/", [System.StringComparison]::Ordinal))) {
                Continue
            }
            $Item
        }
    }
}

Describe "build.json corpus, windows column" {
    It "has cases to run (<CaseCount>)" -ForEach @(@{ CaseCount = @($Cases).Count }) {
        $CaseCount | Should -BeGreaterThan 100
    }

    It "<Path><Filter>" -ForEach $Cases {
        If ($Skip -eq $true) {
            Set-ItResult -Skipped -Because ("known corpus error: " + $Reason)
            Return
        }
        $Target = Join-Path -Path $script:CorpusFolder -ChildPath $Path
        If ([String]::Equals($Mode, "folder", [System.StringComparison]::Ordinal)) {
            $Got = @(Test-OZOBuildFolder -LiteralPath $Target)
        }
        Else {
            $Got = @(Test-OZOBuildJsonContent -Bytes ([System.IO.File]::ReadAllBytes($Target)))
        }
        $GotPairs = @(Select-OZOTestPair -Pair @($Got | ForEach-Object { $_.Code + " " + $_.Pointer }) -Pending $Pending)
        $ExpectedPairs = @(Select-OZOTestPair -Pair $Expected -Pending $Pending)
        # Compare as one ordinal string, so order and every character count
        [String]::Equals(($GotPairs -join "`n"), ($ExpectedPairs -join "`n"), [System.StringComparison]::Ordinal) | Should -BeTrue -Because ("got [" + ($GotPairs -join "; ") + "], expected [" + ($ExpectedPairs -join "; ") + "]")
    }
}

Describe "windowsPartPending filter" {
    It "drops /windows and /windows/... pairs only when the case is pending" {
        $Pairs = @("BJ-TYPE /windows", "BJ-UNKNOWN-KEY /windows/x", "BJ-UNKNOWN-KEY /windowsx", "BJ-PATTERN /name")
        @(Select-OZOTestPair -Pair $Pairs -Pending $true) -join "|" | Should -BeExactly "BJ-UNKNOWN-KEY /windowsx|BJ-PATTERN /name"
        @(Select-OZOTestPair -Pair $Pairs -Pending $false).Count | Should -Be 4
    }
}

Describe "contract copy" {
    # The canonical contract lives in the Orchestrator repo; when this repo is cloned inside it, every copied file must be byte-identical
    BeforeAll {
        $script:Canonical = Join-Path -Path $PSScriptRoot -ChildPath "..\..\..\claude\global-projects\ozo-systems-automation\build-contract"
        $script:Copy = Join-Path -Path $PSScriptRoot -ChildPath "..\..\contract"
    }

    It "is byte-identical to the canonical copy in Orchestrator" {
        If ([System.IO.Directory]::Exists($script:Canonical) -eq $false) {
            Set-ItResult -Skipped -Because "the Orchestrator canonical copy is not beside this clone"
            Return
        }
        $CanonicalRoot = (Resolve-Path -LiteralPath $script:Canonical).ProviderPath
        $CopyRoot = (Resolve-Path -LiteralPath $script:Copy).ProviderPath
        $Different = New-Object -TypeName "System.Collections.Generic.List[String]"
        $Compared = 0
        ForEach ($Name in @("build.schema.json", "errors.md", "linux-adapters.md", "spec", "corpus")) {
            $Files = @(Get-ChildItem -LiteralPath (Join-Path -Path $CanonicalRoot -ChildPath $Name) -File -Recurse -Force)
            If ([System.IO.File]::Exists((Join-Path -Path $CanonicalRoot -ChildPath $Name))) {
                $Files = @(Get-Item -LiteralPath (Join-Path -Path $CanonicalRoot -ChildPath $Name))
            }
            ForEach ($File in $Files) {
                $Relative = $File.FullName.Substring($CanonicalRoot.Length).TrimStart([Char]92)
                $Other = Join-Path -Path $CopyRoot -ChildPath $Relative
                $Compared++
                If ([System.IO.File]::Exists($Other) -eq $false -or [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($File.FullName)) -cne [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($Other))) {
                    $Different.Add($Relative)
                }
            }
        }
        $Compared | Should -BeGreaterThan 100
        $Different -join ", " | Should -BeExactly ""
    }
}
