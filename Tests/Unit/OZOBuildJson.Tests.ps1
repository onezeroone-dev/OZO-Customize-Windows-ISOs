# Unit tests for Source/OZOBuildJson.ps1: what the shared corpus doesn't reach (phase 3 for kind windows, links and
# junctions, the windows part's presence and type, helper functions, phase 1 ordering edge cases).

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\..\Source\OZOBuildJson.ps1")

    Function Get-OZOTestPair {
        # Validates JSON text (UTF-8, no BOM) and returns "code pointer" strings joined with "|"
        Param ([String]$Text)
        (@(Test-OZOBuildJsonContent -Bytes ([System.Text.Encoding]::UTF8.GetBytes($Text))) | ForEach-Object { $_.Code + " " + $_.Pointer }) -join "|"
    }

    Function Get-OZOTestFolderPair {
        # Validates a build folder and returns "code pointer" strings joined with "|"
        Param ([String]$Folder)
        (@(Test-OZOBuildFolder -LiteralPath $Folder) | ForEach-Object { $_.Code + " " + $_.Pointer }) -join "|"
    }

    Function Get-OZOTestWindowsJson {
        # A valid kind windows build.json; -File adds source.file, -Extra adds raw members to the root
        Param ([String]$File, [String]$Extra)
        $Source = '"verify":"sha256","sha256":"' + ("0" * 63) + '1"'
        If ([String]::IsNullOrEmpty($File) -eq $false) {
            $Source += ',"file":"' + $File + '"'
        }
        $Text = '{"schemaVersion":1,"kind":"windows","name":"ozotest-zz-windows","source":{' + $Source + '},"windows":{}'
        If ([String]::IsNullOrEmpty($Extra) -eq $false) {
            $Text += "," + $Extra
        }
        $Text + "}"
    }

    Function Add-OZOTestBuildFolder {
        # Creates a build folder in TestDrive with the given build.json text and returns its path
        Param ([String]$Name, [String]$Json)
        $Folder = Join-Path -Path $TestDrive -ChildPath $Name
        [Void](New-Item -ItemType Directory -Path $Folder -Force)
        [System.IO.File]::WriteAllBytes((Join-Path -Path $Folder -ChildPath "build.json"), [System.Text.Encoding]::UTF8.GetBytes($Json))
        $Folder
    }
}

Describe "ConvertTo-OZOAsciiLowerCase" {
    It "folds A-Z only" {
        ConvertTo-OZOAsciiLowerCase -Value "SchemaVersion-AZ" | Should -BeExactly "schemaversion-az"
    }
    It "leaves KELVIN SIGN, dotted capital I and long s alone" {
        $Value = [String][Char]0x212A + [Char]0x0130 + [Char]0x017F
        [String]::Equals((ConvertTo-OZOAsciiLowerCase -Value $Value), $Value, [System.StringComparison]::Ordinal) | Should -BeTrue
    }
    It "returns an empty string for an empty string" {
        ConvertTo-OZOAsciiLowerCase -Value "" | Should -BeExactly ""
    }
}

Describe "Test-OZOOrdinalEqual" {
    It "does not ignore a soft hyphen, unlike -ceq" {
        Test-OZOOrdinalEqual -Left ("na" + [Char]0xAD + "me") -Right "name" | Should -BeFalse
    }
    It "is true for equal strings" {
        Test-OZOOrdinalEqual -Left "linux" -Right "linux" | Should -BeTrue
    }
}

Describe "Compare-OZOUtf8Ordinal" {
    It "sorts /x/10 before /x/2" {
        Compare-OZOUtf8Ordinal -Left "/x/10" -Right "/x/2" | Should -BeLessThan 0
    }
    It "puts a prefix first" {
        Compare-OZOUtf8Ordinal -Left "/a" -Right "/ab" | Should -BeLessThan 0
        Compare-OZOUtf8Ordinal -Left "/ab" -Right "/a" | Should -BeGreaterThan 0
        Compare-OZOUtf8Ordinal -Left "/a" -Right "/a" | Should -Be 0
    }
    It "follows UTF-8 order where UTF-16 order differs (U+FF21 before U+1F600)" {
        $Fullwidth = [String][Char]0xFF21
        $Emoji = [Char]::ConvertFromUtf32(0x1F600)
        # UTF-16 ordinal puts the emoji (D83D) first; UTF-8 puts EF BC A1 before F0 9F 98 80
        [String]::CompareOrdinal($Emoji, $Fullwidth) | Should -BeLessThan 0
        Compare-OZOUtf8Ordinal -Left $Fullwidth -Right $Emoji | Should -BeLessThan 0
    }
}

Describe "Test-OZOIntegerLexeme and Compare-OZOIntegerLexeme" {
    It "accepts <Lexeme> as an integer: <Valid>" -ForEach @(
        @{ Lexeme = "0"; Valid = $true }, @{ Lexeme = "-0"; Valid = $true }, @{ Lexeme = "12"; Valid = $true },
        @{ Lexeme = "1.0"; Valid = $false }, @{ Lexeme = "1e0"; Valid = $false }, @{ Lexeme = "01"; Valid = $false },
        @{ Lexeme = "-"; Valid = $false }, @{ Lexeme = "1`n"; Valid = $false }
    ) {
        Test-OZOIntegerLexeme -Lexeme $Lexeme | Should -Be $Valid
    }
    It "compares <Lexeme> with <Limit> as <Order>" -ForEach @(
        @{ Lexeme = "1"; Limit = "1"; Order = 0 }, @{ Lexeme = "-0"; Limit = "0"; Order = 0 },
        @{ Lexeme = "-1"; Limit = "1"; Order = -1 }, @{ Lexeme = "3600"; Limit = "3599"; Order = 1 },
        @{ Lexeme = "3598"; Limit = "3599"; Order = -1 }, @{ Lexeme = "99"; Limit = "100"; Order = -1 }
    ) {
        Compare-OZOIntegerLexeme -Lexeme $Lexeme -Limit $Limit | Should -Be $Order
    }
    It "compares a 5000-digit integer without overflow" {
        Compare-OZOIntegerLexeme -Lexeme ("9" * 5000) -Limit "1" | Should -Be 1
    }
}

Describe "Get-OZOSortedBuildJsonError" {
    It "removes duplicate pairs and sorts by pointer bytes, then code" {
        $List = New-Object -TypeName "System.Collections.Generic.List[Object]"
        Add-OZOBuildJsonError -List $List -Code "BJ-TYPE" -Pointer "/b" -Message "m"
        Add-OZOBuildJsonError -List $List -Code "BJ-ENUM" -Pointer "/a/10" -Message "m"
        Add-OZOBuildJsonError -List $List -Code "BJ-TYPE" -Pointer "/b" -Message "again"
        Add-OZOBuildJsonError -List $List -Code "BJ-COUNT" -Pointer "/b" -Message "m"
        Add-OZOBuildJsonError -List $List -Code "BJ-ENUM" -Pointer "/a/2" -Message "m"
        Add-OZOBuildJsonError -List $List -Code "BJ-TYPE" -Pointer "" -Message "m"
        (@(Get-OZOSortedBuildJsonError -List $List) | ForEach-Object { $_.Code + " " + $_.Pointer }) -join "|" | Should -BeExactly "BJ-TYPE |BJ-ENUM /a/10|BJ-ENUM /a/2|BJ-COUNT /b|BJ-TYPE /b"
    }
    It "writes objects with Code, Pointer and Message" {
        $List = New-Object -TypeName "System.Collections.Generic.List[Object]"
        Add-OZOBuildJsonError -List $List -Code "BJ-TYPE" -Pointer "" -Message "m"
        $Result = @(Get-OZOSortedBuildJsonError -List $List)
        $Result[0].PSObject.TypeNames[0] | Should -BeExactly "OZO.BuildJsonError"
        $Result[0].Message | Should -BeExactly "m"
    }
}

Describe "Measure-OZOJsonDepth" {
    It "counts the root object as depth 1" {
        Measure-OZOJsonDepth -Text '{"a":[1,{"b":2}]}' | Should -Be 3
    }
    It "ignores brackets inside strings, escaped quotes and escaped backslashes" {
        Measure-OZOJsonDepth -Text '{"a":"[[[\"{{","b":"\\","c":[]}' | Should -Be 2
    }
    It "never goes below 0" {
        Measure-OZOJsonDepth -Text ']]]{' | Should -Be 1
    }
    It "lets an unterminated string run to the end" {
        Measure-OZOJsonDepth -Text '{"a":"[[[[' | Should -Be 1
    }
}

Describe "Phase 1 edge cases" {
    It "accepts depth 16 and refuses depth 17" {
        Get-OZOTestPair -Text (("[" * 15) + ("]" * 15)) | Should -BeExactly "BJ-TYPE "
        Get-OZOTestPair -Text ('{"a":' + ("[" * 15) + ("]" * 15) + "}") | Should -Not -Match "BJ-TOO-DEEP"
        Get-OZOTestPair -Text ('{"a":' + ("[" * 16) + ("]" * 16) + "}") | Should -BeExactly "BJ-TOO-DEEP "
    }
    It "refuses whitespace only and a lone BOM as BJ-SYNTAX" {
        Get-OZOTestPair -Text " `r`n`t" | Should -BeExactly "BJ-SYNTAX "
        @(Test-OZOBuildJsonContent -Bytes ([Byte[]]@(0xEF, 0xBB, 0xBF)))[0].Code | Should -BeExactly "BJ-SYNTAX"
    }
    It "reports trailing data before duplicate keys" {
        Get-OZOTestPair -Text '{"a":1,"a":2} x' | Should -BeExactly "BJ-TRAILING-DATA "
    }
    It "reports an unpaired surrogate escape as BJ-SYNTAX even with trailing data" {
        Get-OZOTestPair -Text '{"a":"\udc00"} x' | Should -BeExactly "BJ-SYNTAX "
        Get-OZOTestPair -Text '"\ud800\ud800"' | Should -BeExactly "BJ-SYNTAX "
    }
    It "accepts a paired surrogate escape" {
        Get-OZOTestPair -Text '"\ud83d\ude00"' | Should -BeExactly "BJ-TYPE "
    }
    It "refuses an invalid escape and a bare minus" {
        Get-OZOTestPair -Text '{"a":"\x"}' | Should -BeExactly "BJ-SYNTAX "
        Get-OZOTestPair -Text '-' | Should -BeExactly "BJ-SYNTAX "
    }
    It "treats a root 1e as 1 followed by trailing data, and [1e] as a syntax error" {
        Get-OZOTestPair -Text '1e' | Should -BeExactly "BJ-TRAILING-DATA "
        Get-OZOTestPair -Text '[1e]' | Should -BeExactly "BJ-SYNTAX "
    }
    It "reports duplicate keys inside arrays and escaped pointers, deduplicated and sorted" {
        Get-OZOTestPair -Text '{"x":[{"a/b":1,"a/b":2,"a/b":3}],"n~":1,"n~":2}' | Should -BeExactly "BJ-DUPLICATE-KEY /n~0|BJ-DUPLICATE-KEY /x/0/a~1b"
    }
    It "decodes every single-character escape in a key" {
        $Parsed = ConvertFrom-OZOBuildJsonByte -Bytes ([System.Text.Encoding]::UTF8.GetBytes('{"\"\\\/\b\f\n\r\t":1}'))
        $Parsed.Errors.Count | Should -Be 0
        $Expected = [String]([Char]34) + [Char]92 + [Char]47 + [Char]8 + [Char]12 + [Char]10 + [Char]13 + [Char]9
        [String]::Equals($Parsed.Document.Keys[0], $Expected, [System.StringComparison]::Ordinal) | Should -BeTrue
    }
    It "keeps number lexemes and key order" {
        $Parsed = ConvertFrom-OZOBuildJsonByte -Bytes ([System.Text.Encoding]::UTF8.GetBytes('{"b":-0,"a":1.50e+3,"Name":true}'))
        $Parsed.Document.Keys -join "," | Should -BeExactly "b,a,Name"
        $Parsed.Document.Members["a"].Value | Should -BeExactly "1.50e+3"
        $Parsed.Document.Members["b"].Value | Should -BeExactly "-0"
        $Parsed.Document.Members["Name"].Kind | Should -BeExactly "true"
    }
}

Describe "Phase 2, kind windows" {
    It "accepts a valid windows build with every outer key" {
        Get-OZOTestPair -Text (Get-OZOTestWindowsJson -File "iso/source.iso" -Extra '"volumeId":"OZO_WIN-11.x"') | Should -BeExactly ""
    }
    It "requires the windows part" {
        Get-OZOTestPair -Text ((Get-OZOTestWindowsJson).Replace(',"windows":{}', "")) | Should -BeExactly "BJ-MISSING-KEY /windows"
    }
    It "reports only BJ-KEY-CASE for a case variant of windows" {
        Get-OZOTestPair -Text ((Get-OZOTestWindowsJson).Replace('"windows":{}', '"Windows":{}')) | Should -BeExactly "BJ-KEY-CASE /Windows"
    }
    It "requires the windows part to be an object" {
        Get-OZOTestPair -Text ((Get-OZOTestWindowsJson).Replace('"windows":{}', '"windows":null')) | Should -BeExactly "BJ-TYPE /windows"
    }
    It "accepts any object as the windows part (until its design)" {
        Get-OZOTestPair -Text ((Get-OZOTestWindowsJson).Replace('"windows":{}', '"windows":{"anything":[1,{"x":null}]}')) | Should -BeExactly ""
    }
    It "doesn't check either part when kind is invalid" {
        Get-OZOTestPair -Text '{"schemaVersion":1,"kind":"Windows","name":"x","source":{"verify":"sha256","sha256":"BAD"},"windows":5,"linux":5}' | Should -BeExactly "BJ-ENUM /kind|BJ-PATTERN /source/sha256"
    }
    It "reports a download verify with a sha256-form key as BJ-CONFLICT and BJ-NOT-FOR-KIND" {
        Get-OZOTestPair -Text '{"schemaVersion":1,"kind":"windows","name":"x","source":{"verify":"almalinux-checksum","release":"10","file":"a.iso"},"windows":{}}' | Should -BeExactly "BJ-CONFLICT /source/file|BJ-NOT-FOR-KIND /source/verify"
    }
    It "checks each source value on its own when verify is invalid, with nothing missing or in conflict" {
        Get-OZOTestPair -Text '{"schemaVersion":1,"kind":"windows","name":"x","source":{"verify":"none","release":"1.2.3.4","mirror":"http://x","sha256":"A","file":"../x"},"windows":{}}' | Should -BeExactly "BJ-PATH-TRAVERSAL /source/file|BJ-PATTERN /source/mirror|BJ-PATTERN /source/release|BJ-PATTERN /source/sha256|BJ-ENUM /source/verify"
    }
    It "doesn't report sha256 missing when only a case variant is present" {
        Get-OZOTestPair -Text '{"schemaVersion":1,"kind":"windows","name":"x","source":{"verify":"sha256","SHA256":"00"},"windows":{}}' | Should -BeExactly "BJ-KEY-CASE /source/SHA256"
    }
    It "refuses a source that isn't an object, and null values" {
        Get-OZOTestPair -Text '{"schemaVersion":1,"kind":"windows","name":null,"source":[],"windows":{}}' | Should -BeExactly "BJ-TYPE /name|BJ-TYPE /source"
    }
    It "refuses a mirror over 256 bytes" {
        $Mirror = "https://a.example/" + ("b" * 240)
        Get-OZOTestPair -Text ('{"schemaVersion":1,"kind":"windows","name":"x","source":{"verify":"sha256","sha256":"' + ("0" * 64) + '","mirror":"' + $Mirror + '"},"windows":{}}') | Should -BeExactly "BJ-CONFLICT /source/mirror"
        Get-OZOTestPair -Text ('{"schemaVersion":1,"kind":"windows","name":"x","source":{"verify":"debian-cd-checksums","release":"13","mirror":"' + $Mirror + '"},"windows":{}}') | Should -BeExactly "BJ-PATTERN /source/mirror|BJ-NOT-FOR-KIND /source/verify"
    }
}

Describe "Get-OZOBuildPathError" {
    It "gives <Path> the code <Code>" -ForEach @(
        @{ Path = "answer/unattend.xml"; Code = $null },
        @{ Path = "a b/c-d_e.f"; Code = $null },
        @{ Path = ""; Code = "BJ-PATH-CHARS" },
        @{ Path = ("a" * 256); Code = "BJ-PATH-CHARS" },
        @{ Path = "/x"; Code = "BJ-PATH-ABSOLUTE" },
        @{ Path = "\\server\share"; Code = "BJ-PATH-ABSOLUTE" },
        @{ Path = "C:x"; Code = "BJ-PATH-ABSOLUTE" },
        @{ Path = "z:/x"; Code = "BJ-PATH-ABSOLUTE" },
        @{ Path = "../x"; Code = "BJ-PATH-TRAVERSAL" },
        @{ Path = "a\..\x"; Code = "BJ-PATH-TRAVERSAL" },
        @{ Path = "x\con"; Code = "BJ-PATH-DEVICE" },
        @{ Path = "COM1.txt"; Code = "BJ-PATH-DEVICE" },
        @{ Path = "a/Lpt9.x.y"; Code = "BJ-PATH-DEVICE" },
        @{ Path = "com10"; Code = $null },
        @{ Path = "console"; Code = $null },
        @{ Path = "x\y"; Code = "BJ-PATH-CHARS" },
        @{ Path = "ab:c"; Code = "BJ-PATH-CHARS" },
        @{ Path = "a//b"; Code = "BJ-PATH-CHARS" },
        @{ Path = "a/"; Code = "BJ-PATH-CHARS" },
        @{ Path = "a/./b"; Code = "BJ-PATH-CHARS" },
        @{ Path = ".hidden"; Code = "BJ-PATH-CHARS" },
        @{ Path = "trailing."; Code = "BJ-PATH-CHARS" },
        @{ Path = "trailing "; Code = "BJ-PATH-CHARS" },
        @{ Path = ("a" * 65); Code = "BJ-PATH-CHARS" },
        @{ Path = ("a" * 64); Code = $null }
    ) {
        Get-OZOBuildPathError -Path $Path | Should -Be $Code
    }
    It "does not take a soft hyphen in co-n as a device name" {
        Get-OZOBuildPathError -Path ("co" + [Char]0xAD + "n.cfg") | Should -BeExactly "BJ-PATH-CHARS"
    }
    It "counts UTF-8 bytes, not UTF-16 units, for the 255 limit" {
        # 128 characters of U+00E9 are 128 UTF-16 units but 256 UTF-8 bytes
        Get-OZOBuildPathError -Path ([String][Char]0xE9 * 128) | Should -BeExactly "BJ-PATH-CHARS"
    }
}

Describe "Phases 0 and 3, build folders" {
    It "throws when the build folder doesn't exist" {
        { Test-OZOBuildFolder -LiteralPath (Join-Path -Path $TestDrive -ChildPath "ozotest-zz-missing") } | Should -Throw -ExceptionType ([System.IO.DirectoryNotFoundException])
    }
    It "accepts a valid folder with source.file present with exact case" {
        $Folder = Add-OZOTestBuildFolder -Name "ok" -Json (Get-OZOTestWindowsJson -File "iso/Source.iso")
        [Void](New-Item -ItemType Directory -Path (Join-Path -Path $Folder -ChildPath "iso"))
        Set-Content -LiteralPath (Join-Path -Path $Folder -ChildPath "iso\Source.iso") -Value "x"
        Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly ""
    }
    It "accepts a valid folder without source.file" {
        Get-OZOTestFolderPair -Folder (Add-OZOTestBuildFolder -Name "nofile" -Json (Get-OZOTestWindowsJson)) | Should -BeExactly ""
    }
    It "reports a missing source.file" {
        Get-OZOTestFolderPair -Folder (Add-OZOTestBuildFolder -Name "missing" -Json (Get-OZOTestWindowsJson -File "x.iso")) | Should -BeExactly "BJ-FILE-NOT-FOUND /source/file"
    }
    It "reports a source.file whose case differs on disk" {
        $Folder = Add-OZOTestBuildFolder -Name "case" -Json (Get-OZOTestWindowsJson -File "x.iso")
        Set-Content -LiteralPath (Join-Path -Path $Folder -ChildPath "X.iso") -Value "x"
        Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-FILE-NOT-FOUND /source/file"
    }
    It "reports a path through a file" {
        $Folder = Add-OZOTestBuildFolder -Name "through" -Json (Get-OZOTestWindowsJson -File "a/x.iso")
        Set-Content -LiteralPath (Join-Path -Path $Folder -ChildPath "a") -Value "x"
        Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-FILE-NOT-FOUND /source/file"
    }
    It "reports a folder named by source.file" {
        $Folder = Add-OZOTestBuildFolder -Name "folder" -Json (Get-OZOTestWindowsJson -File "x.iso")
        [Void](New-Item -ItemType Directory -Path (Join-Path -Path $Folder -ChildPath "x.iso"))
        Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-FILE-NOT-REGULAR /source/file"
    }
    It "reports a build.json that is a folder" {
        $Folder = Join-Path -Path $TestDrive -ChildPath "dirjson"
        [Void](New-Item -ItemType Directory -Path (Join-Path -Path $Folder -ChildPath "build.json") -Force)
        Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-FILE-NOT-REGULAR "
    }
    It "reads at most 65537 bytes and reports BJ-TOO-LARGE" {
        $Folder = Add-OZOTestBuildFolder -Name "large" -Json ((Get-OZOTestWindowsJson) + (" " * 70000))
        Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-TOO-LARGE "
    }
    It "accepts a file of exactly 65536 bytes" {
        $Json = Get-OZOTestWindowsJson
        $Folder = Add-OZOTestBuildFolder -Name "exact" -Json ($Json + (" " * (65536 - $Json.Length)))
        Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly ""
    }
    It "doesn't run phase 3 when phase 2 found an error" {
        $Folder = Add-OZOTestBuildFolder -Name "gated" -Json (Get-OZOTestWindowsJson -File "x.iso" -Extra '"volumeId":"bad id"')
        Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-PATTERN /volumeId"
    }

    Context "links" {
        BeforeEach {
            $script:Junctions = New-Object -TypeName "System.Collections.Generic.List[String]"
            $script:Target = Join-Path -Path $TestDrive -ChildPath ("ozotest-zz-target-" + [Guid]::NewGuid().ToString("N"))
            [Void](New-Item -ItemType Directory -Path $script:Target)
            Set-Content -LiteralPath (Join-Path -Path $script:Target -ChildPath "x.iso") -Value "x"
        }
        AfterEach {
            # Remove each junction itself, never recursively (5.1 can delete a junction's target's contents)
            ForEach ($Junction in $script:Junctions) {
                If ([System.IO.Directory]::Exists($Junction)) {
                    [System.IO.Directory]::Delete($Junction, $false)
                }
            }
        }
        It "reports a junction as a folder on the way" {
            $Folder = Add-OZOTestBuildFolder -Name ("j1-" + [Guid]::NewGuid().ToString("N")) -Json (Get-OZOTestWindowsJson -File "iso/x.iso")
            $Junction = Join-Path -Path $Folder -ChildPath "iso"
            [Void](New-Item -ItemType Junction -Path $Junction -Value $script:Target)
            $script:Junctions.Add($Junction)
            Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-FILE-LINK /source/file"
        }
        It "reports build.json itself as a link when it is a junction" {
            $Folder = Join-Path -Path $TestDrive -ChildPath ("j2-" + [Guid]::NewGuid().ToString("N"))
            [Void](New-Item -ItemType Directory -Path $Folder)
            $Junction = Join-Path -Path $Folder -ChildPath "build.json"
            [Void](New-Item -ItemType Junction -Path $Junction -Value $script:Target)
            $script:Junctions.Add($Junction)
            Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-FILE-LINK "
        }
        It "reports a symbolic link to a file (skipped when the account can't create one)" {
            $Folder = Add-OZOTestBuildFolder -Name ("s1-" + [Guid]::NewGuid().ToString("N")) -Json (Get-OZOTestWindowsJson -File "x.iso")
            Try {
                [Void](New-Item -ItemType SymbolicLink -Path (Join-Path -Path $Folder -ChildPath "x.iso") -Value (Join-Path -Path $script:Target -ChildPath "x.iso") -ErrorAction Stop)
            }
            Catch {
                Set-ItResult -Skipped -Because "this account can't create symbolic links (needs Developer Mode or the privilege)"
                Return
            }
            Get-OZOTestFolderPair -Folder $Folder | Should -BeExactly "BJ-FILE-LINK /source/file"
        }
    }
}
