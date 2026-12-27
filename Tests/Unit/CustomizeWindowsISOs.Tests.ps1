# Tests of ozo-customize-windows-isos.ps1, run in-process on a copy, with fakes for everything that touches the computer (Tests\Support\OZOTestFakes.ps1)
# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fakes keep their settings and records in $global:OZOTest.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers; they write only under the Pester TestDrive.')]
Param ()

BeforeAll {
    # Refuse to run elevated, so a fake that failed to load can never mount an ISO
    If ((New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList ([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -eq $true) {
        throw "Run the unit tests in a session that isn't elevated."
    }
    # Use a folder with spaces and brackets, so quoting and wildcards are exercised
    $script:Root = (New-Item -ItemType Directory -Path (Join-Path -Path (Get-Item -LiteralPath $TestDrive).FullName -ChildPath "ocwi test [1]")).FullName
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestFakes.ps1") -Root $script:Root
    $script:RealScript = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath "..\..\ozo-customize-windows-isos.ps1"))
    $script:Copy = Join-Path -Path $script:Root -ChildPath "script.ps1"
    New-OZOTestCopy -ScriptPath $script:RealScript -Path $script:Copy
    # Write a text file, and the folders above it
    Function Write-File {
        Param ([String]$Path, [String]$Text = "text")
        $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($Path))
        [System.IO.File]::WriteAllText($Path, $Text)
    }
    # Run the script on the current build; Json is the build.json text, and Extra adds or replaces parameters
    Function Invoke-Build {
        Param ([String]$Json, [Hashtable]$Extra = @{})
        If ($PSBoundParameters.ContainsKey("Json") -eq $true) { Write-File -Path ($script:Build + "\build.json") -Text $Json }
        $Arguments = @{ BuildPath = $script:Build; SourcePath = $script:Source; OutputPath = $script:Out }
        ForEach ($Key in $Extra.Keys) { $Arguments[$Key] = $Extra[$Key] }
        $global:LASTEXITCODE = -999
        $Result = @(& $script:Copy @Arguments)
        [PSCustomObject]@{ Out = $Result; Code = $global:LASTEXITCODE; Log = ($global:OZOTest.Log -join "`n") }
    }
    # Return the parsed form of the one dismount command that a message in the log suggests
    Function Get-SuggestedCommand {
        Param ([String]$Log)
        $Found = [Regex]::Matches($Log, "run (Dismount-(WindowsImage|DiskImage) -\w+ '.*?'( -Discard)?)(?=\.$|\. If that fails| if Get-WindowsImage)", "Multiline")
        $Found.Count | Should -Be 1
        $Errors = $null
        $Ast = [System.Management.Automation.Language.Parser]::ParseInput($Found[0].Groups[1].Value, [ref]$null, [ref]$Errors)
        @($Errors).Count | Should -Be 0
        $Ast.EndBlock.Statements.Count | Should -Be 1
        $Ast.EndBlock.Statements[0].PipelineElements.Count | Should -Be 1
        [PSCustomObject]@{ Name = $Ast.EndBlock.Statements[0].PipelineElements[0].GetCommandName(); Elements = @($Ast.EndBlock.Statements[0].PipelineElements[0].CommandElements) }
    }
    # Return build.json with this windows part
    Function Get-Json {
        Param ([String]$Windows = "{}", [String]$Source = "")
        '{ "schemaVersion": 1, "kind": "windows", "name": "ozo.test-build", "source": { "verify": "sha256", "sha256": "' + $script:Hash + '"' + $Source + ' }, "windows": ' + $Windows + ' }'
    }
}
AfterAll {
    # Remove the fakes; importing the modules again in a later test file brings the real functions back
    ForEach ($Name in @("Reset-OZOTest", "New-OZOLogger", "Get-DiskImage", "Mount-DiskImage", "Dismount-DiskImage", "Get-Volume", "Invoke-OZOTestDism", "Get-WindowsImage", "Mount-WindowsImage", "Dismount-WindowsImage", "Export-WindowsImage", "Add-WindowsDriver", "Get-WindowsDriver", "Get-AppxProvisionedPackage", "Remove-AppxProvisionedPackage", "Start-Sleep", "New-OZOAdminOnlyDirectorySecurity", "Invoke-OZOCapturedProcess", "New-OZOTestCopy")) { Remove-Item -Path ("Function:\" + $Name) -ErrorAction SilentlyContinue }
}

Describe "ozo-customize-windows-isos.ps1" {
    BeforeEach {
        Reset-OZOTest
        # Start each test with new files; the loop variable must not have the name of a -ForEach key
        [System.IO.File]::Delete($script:Root + "\source.iso")
        ForEach ($Leaf in @("volume", "build dir", "out dir")) {
            If (Test-Path -LiteralPath (Join-Path -Path $script:Root -ChildPath $Leaf)) { Remove-Item -LiteralPath (Join-Path -Path $script:Root -ChildPath $Leaf) -Recurse -Force }
            $null = [System.IO.Directory]::CreateDirectory((Join-Path -Path $script:Root -ChildPath $Leaf))
        }
        $script:Build = $script:Root + "\build dir"
        $script:Out = $script:Root + "\out dir"
        $script:ISO = $script:Out + "\ozo.test-build.iso"
        $script:Source = $script:Root + "\source.iso"
        Write-File -Path $script:Source -Text "source"
        $script:Hash = (Get-FileHash -LiteralPath $script:Source -Algorithm SHA256).Hash
        Write-File -Path ($script:Root + "\volume\efi\microsoft\boot\efisys.bin") -Text "boot"
        Write-File -Path ($script:Root + "\volume\sources\install.wim") -Text "wim"
        Write-File -Path ($script:Build + "\answers\client.xml") -Text "answers"
        Write-File -Path ($script:Build + "\files\one.txt") -Text "one"
        Write-File -Path ($script:Build + "\files\sub\two.txt") -Text "two"
    }
    AfterEach {
        # Whatever happened, nothing is left mounted by the script, in its work folder or half-finished in the output folder
        @(Get-ChildItem -LiteralPath ($script:Root + "\windows\Temp") -Force | Where-Object { $_.Name -notlike "*.OZO.Test" }).Count | Should -Be 0
        @(Get-ChildItem -LiteralPath $script:Out -Filter "*.partial.iso").Count | Should -Be 0
        @($global:OZOTest.Calls | Where-Object { $_ -like "mount *" }).Count | Should -Be @($global:OZOTest.Calls | Where-Object { $_ -like "dismount *" }).Count
        $global:OZOTest.Dism.Mounted | Should -Be ""
    }

    Context "Building" {
        It "adds the answer file and folders, returns the ISO as its only output and exits 0" {
            $Run = Invoke-Build -Json (Get-Json -Windows '{ "media": { "answerFile": "answers/client.xml", "folders": [ { "path": "files", "target": "/OZO Test/x" }, { "path": "files/sub", "target": "/" } ] } }')
            $Run.Log | Should -Not -Match "(?m)^(Error|Warning)"
            $Run.Code | Should -Be 0
            $Run.Out.Count | Should -Be 1
            $Run.Out[0] | Should -BeOfType [System.IO.FileInfo]
            $Run.Out[0].FullName | Should -Be $script:ISO
            [System.IO.File]::ReadAllText($script:ISO) | Should -Be "ISO"
            $global:OZOTest.Media | Should -Be @("autounattend.xml=answers", "efi\microsoft\boot\efisys.bin=boot", "OZO Test\x\one.txt=one", "OZO Test\x\sub\two.txt=two", "sources\install.wim=wim", "two.txt=two")
        }
        It "works in an admin-only folder, dismounts before oscdimg, and gives oscdimg the UEFI-only command line" {
            $null = Invoke-Build -Json (Get-Json)
            $Work = [Regex]::Escape($script:Root + "\windows\Temp\ozo-customize-windows-isos.") + "[0-9a-f]{32}\\media"
            $global:OZOTest.Calls.Count | Should -Be 4
            $global:OZOTest.Calls[0] | Should -Be "admin-only"
            $global:OZOTest.Calls[1] | Should -Be ("mount " + $script:Source + " True")
            $global:OZOTest.Calls[2] | Should -Be ("dismount " + $script:Source)
            $global:OZOTest.Calls[3] | Should -Match ('^oscdimg -m -h -u2 -udfver102 -lozo\.test-build -bootdata:1#pEF,e,b"' + $Work + '\\efi\\microsoft\\boot\\efisys\.bin" "' + $Work + '" "' + [Regex]::Escape($script:Out + "\ozo.test-build.") + '[0-9a-f]{32}\.partial\.iso"$')
        }
        It "keeps the work folder closed to every account that its permissions don't name" {
            # The fake permissions name only this account; a folder that didn't get them inherits others from the test folder
            $global:OZOTest.BeforeOscdimg = { $global:OZOTest.WorkAcl = Get-Acl -LiteralPath ([System.IO.Directory]::GetDirectories(($global:OZOTestRoot + "\windows\Temp"), "ozo-customize-windows-isos.*")[0]) }
            (Invoke-Build -Json (Get-Json)).Code | Should -Be 0
            $global:OZOTest.WorkAcl.AreAccessRulesProtected | Should -BeTrue
            $Rules = @($global:OZOTest.WorkAcl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
            $Rules.Count | Should -Be 1
            $Rules[0].IdentityReference.Value | Should -Be ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
        }
        It "keeps the source ISO's hidden files" {
            ForEach ($Leaf in @("hidden.txt", "sources\hidden too.txt")) {
                Write-File -Path ($script:Root + "\volume\" + $Leaf) -Text "hidden"
                [System.IO.File]::SetAttributes(($script:Root + "\volume\" + $Leaf), "Hidden")
            }
            (Invoke-Build -Json (Get-Json)).Code | Should -Be 0
            $global:OZOTest.Media | Should -Contain "hidden.txt=hidden"
            $global:OZOTest.Media | Should -Contain "sources\hidden too.txt=hidden"
        }
        It "cuts the volume label to the 32 characters that oscdimg accepts" {
            $Run = Invoke-Build -Json (Get-Json).Replace("ozo.test-build", ("a" * 64))
            $Run.Code | Should -Be 0
            $global:OZOTest.Calls[3] | Should -Match " -la{32} "
            [System.IO.File]::Exists($script:Out + "\" + ("a" * 64) + ".iso") | Should -BeTrue
        }
        It "warns that a build without an answer file installs interactively, but builds it" {
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Log | Should -Match "(?m)^Warning: build\.json has no windows\.media\.answerFile, so the ISO will install interactively"
            $Run.Code | Should -Be 0
        }
        It "uses source.file from the build folder, and prefers -SourcePath" {
            Write-File -Path ($script:Build + "\iso\own.iso") -Text "source"
            $Json = Get-Json -Source ', "file": "iso/own.iso"'
            (Invoke-Build -Json $Json -Extra @{ SourcePath = ""; WhatIf = $true }).Log | Should -Match ([Regex]::Escape("hash of " + $script:Build + "\iso\own.iso"))
            Reset-OZOTest
            (Invoke-Build -Json $Json -Extra @{ WhatIf = $true }).Log | Should -Match ([Regex]::Escape("hash of " + $script:Source))
        }
        It "leaves a source ISO mounted that it didn't mount" {
            $global:OZOTest.Attached = $true
            (Invoke-Build -Json (Get-Json)).Code | Should -Be 0
            $global:OZOTest.Calls -join "`n" | Should -Not -Match "mount"
        }
        It "runs the checks but builds nothing with -WhatIf, and exits 0" {
            $Run = Invoke-Build -Json (Get-Json) -Extra @{ WhatIf = $true }
            $Run.Code | Should -Be 0
            $Run.Out.Count | Should -Be 0
            $Run.Log | Should -Match "was not built, because -WhatIf was used"
            $global:OZOTest.Calls.Count | Should -Be 0
            [System.IO.File]::Exists($script:ISO) | Should -BeFalse
        }
        It "exits 1 with -WhatIf when the source ISO has another hash" {
            Write-File -Path $script:Source -Text "other"
            $Run = Invoke-Build -Json (Get-Json) -Extra @{ WhatIf = $true }
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "(?m)^Error: .*source\.sha256 is "
            $global:OZOTest.Calls.Count | Should -Be 0
        }
        It "names a work folder left by another build, and doesn't touch it" {
            $Left = $script:Root + "\windows\Temp\ozo-customize-windows-isos." + ("0" * 31) + "f"
            $null = [System.IO.Directory]::CreateDirectory($Left)
            Try {
                $Run = Invoke-Build -Json (Get-Json)
                $Run.Code | Should -Be 0
                $Run.Log | Should -Match ("(?m)" + [Regex]::Escape("Found the work folder " + $Left + ", which belongs to another build that is running or was interrupted. If no other build is running, delete it.") + "$")
                [System.IO.Directory]::Exists($Left) | Should -BeTrue
            } Finally {
                [System.IO.Directory]::Delete($Left)
            }
        }
        It "names only leftover work folders with a name that the script gives" {
            $Prefix = $script:Root + "\windows\Temp\ozo-customize-windows-isos."
            $Left = $Prefix + ("0" * 31) + "f"
            # The other names hold characters that mean something in a command, or are nearly right
            $Others = @(("a'b" + [Char]0x2019 + "; OZO-Test #"), (("0" * 32) + [Char]0x2019 + "; OZO-Test #"), ("OZO-Test." + ("0" * 32)), ("1" * 31), ("A" * 32))
            ForEach ($Folder in (@($Left) + @($Others | ForEach-Object { $Prefix + $_ }))) { $null = [System.IO.Directory]::CreateDirectory($Folder + "\mount") }
            Try {
                $Run = Invoke-Build -Json (Get-Json)
            } Finally {
                ForEach ($Folder in (@($Left) + @($Others | ForEach-Object { $Prefix + $_ }))) { [System.IO.Directory]::Delete($Folder, $true) }
            }
            $Run.Code | Should -Be 0
            @($Run.Log -split "`n" | Where-Object { $_ -match "Found the work folder" }).Count | Should -Be 1
            $Run.Log | Should -Match ("(?m)^Warning: " + [Regex]::Escape("Found the work folder " + $Left + ", which belongs to another build that is running or was interrupted. If no other build is running, run Dismount-WindowsImage -Path '" + $Left + "\mount' -Discard if Get-WindowsImage -Mounted lists that folder, and only then delete it.") + "$")
            ForEach ($Other in $Others) { $Run.Log.Contains($Other) | Should -BeFalse }
        }
    }

    Context "Free space" {
        # The source ISO is 6 bytes; the messages round to 0.0 GB
        It "refuses to copy anything when <Name>" -ForEach @(
            @{ Name = "the work folder's drive is too small"; Free = @{ work = @("C", 5); output = @("D", 1TB) }; Text = "that holds .*\\windows\\Temp\\ozo-customize-windows-isos\.\S+: the build needs about 0\.0 GB, and 0\.0 GB is free\." }
            @{ Name = "the output folder's drive is too small"; Free = @{ work = @("C", 1TB); output = @("D", 5) }; Text = "that holds .*\\out dir: the build needs" }
            @{ Name = "one drive can't hold both copies"; Free = @{ work = @("C", 11); output = @("C", 11) }; Text = "that holds .*\\windows\\Temp\\" }
        ) {
            $global:OZOTest.Free = $Free
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Code | Should -Be 1
            @($Run.Log -split "`n" | Where-Object { $_ -match "^Error: Not enough free space" }).Count | Should -Be 1
            $Run.Log | Should -Match ("Not enough free space on the drive " + $Text)
            $global:OZOTest.CopiedBeforeSpace | Should -Be 0
            $global:OZOTest.Calls -join "`n" | Should -Not -Match "oscdimg"
        }
        It "builds with exactly enough, and doesn't check a drive that Windows can't measure" {
            $global:OZOTest.Free = @{ work = @("C", 6); output = $null }
            (Invoke-Build -Json (Get-Json)).Code | Should -Be 0
        }
        It "counts the build's own folders on the <Name>'s drive" -ForEach @(
            @{ Name = "work folder"; Small = @{ work = @("C", 11); output = @("D", 1TB) }; Enough = @{ work = @("C", 12); output = @("D", 1TB) } }
            @{ Name = "output folder"; Small = @{ work = @("C", 1TB); output = @("D", 11) }; Enough = @{ work = @("C", 1TB); output = @("D", 12) } }
        ) {
            # The folder holds two files of 3 bytes each
            $Json = Get-Json -Windows '{ "media": { "folders": [ { "path": "files", "target": "/x" } ] } }'
            $global:OZOTest.Free = $Small
            $Run = Invoke-Build -Json $Json
            $Run.Log | Should -Match "Not enough free space"
            $Run.Code | Should -Be 1
            $global:OZOTest.Free = $Enough
            (Invoke-Build -Json $Json).Code | Should -Be 0
        }
        It "counts install.wim and the mounted image: <Name>" -ForEach @(
            @{ Name = "another edition only"; Image = '"edition": 2'; Need = 9 }
            @{ Name = "an AppX package"; Image = '"edition": 2, "removeAppx": [ "Microsoft.Paint" ]'; Need = (9 + 2GB) }
            @{ Name = "a driver of 4 bytes"; Image = '"edition": 2, "drivers": [ "drivers" ]'; Need = (13 + 2GB) }
        ) {
            Write-File -Path ($script:Build + "\drivers\net\net.inf") -Text "text"
            $Json = Get-Json -Windows ('{ "image": { ' + $Image + ' } }')
            $global:OZOTest.Free = @{ work = @("C", ($Need - 1)); output = $null }
            $Run = Invoke-Build -Json $Json
            $Run.Log | Should -Match "Not enough free space"
            $Run.Code | Should -Be 1
            $global:OZOTest.Free = @{ work = @("C", $Need); output = $null }
            (Invoke-Build -Json $Json).Code | Should -Be 0
        }
    }

    Context "The Windows image" {
        BeforeEach {
            Write-File -Path ($script:Build + "\drivers\net\net.inf")
            Write-File -Path ($script:Build + "\drivers\net\net.sys")
            Write-File -Path ($script:Build + "\drivers\usb.INF")
            Write-File -Path ($script:Build + "\more drivers\gpu.inf")
            # Files on a mounted ISO are read-only, and so are their copies
            (Get-Item -LiteralPath ($script:Root + "\volume\sources\install.wim")).IsReadOnly = $true
            # Return what was done to the Windows image, in order
            Function Get-ImageCall { @($global:OZOTest.Calls | Where-Object { $_ -notmatch "^(admin-only|mount |dismount |oscdimg |editions )" }) }
            $script:FullImage = '{ "image": { "edition": "Windows 11 Pro", "drivers": [ "drivers", "more drivers" ], "removeAppx": [ "Microsoft.Paint" ] } }'
        }
        It "never reads, mounts or changes install.wim when the build asks for nothing there: <Image>" -ForEach @(
            @{ Image = '{}' }, @{ Image = '{ "image": {} }' }, @{ Image = '{ "image": { "drivers": [], "removeAppx": [] } }' }
        ) {
            (Invoke-Build -Json (Get-Json -Windows $Image)).Code | Should -Be 0
            @($global:OZOTest.Calls | Where-Object { $_ -notmatch "^(admin-only|mount |dismount |oscdimg )" }).Count | Should -Be 0
            $global:OZOTest.Media | Should -Contain "sources\install.wim=wim"
        }
        It "keeps only the edition with the name or index <Edition>" -ForEach @(
            @{ Edition = '"Windows 11 Pro"' }, @{ Edition = '"windows 11 PRO"' }, @{ Edition = '2' }
        ) {
            $Run = Invoke-Build -Json (Get-Json -Windows ('{ "image": { "edition": ' + $Edition + ' } }'))
            $Run.Log | Should -Not -Match "(?m)^Error"
            $Run.Code | Should -Be 0
            Get-ImageCall | Should -Be @("export 2")
            $global:OZOTest.Media | Should -Contain "sources\install.wim=wim+only2"
        }
        It "leaves install.wim as it is when it holds only the edition asked for" {
            $global:OZOTest.Dism.Images = @("Windows 11 Pro")
            (Invoke-Build -Json (Get-Json -Windows '{ "image": { "edition": "Windows 11 Pro" } }')).Code | Should -Be 0
            @(Get-ImageCall).Count | Should -Be 0
            $global:OZOTest.Media | Should -Contain "sources\install.wim=wim"
        }
        It "removes packages, adds the drivers with their subfolders, saves, then exports" {
            $Run = Invoke-Build -Json (Get-Json -Windows $script:FullImage)
            $Run.Log | Should -Not -Match "(?m)^Error"
            $Run.Code | Should -Be 0
            Get-ImageCall | Should -Be @("mount-image 2", "packages", "remove Microsoft.Paint_1.0_x64", "driver net.inf", "driver usb.INF", "driver gpu.inf", "save", "export 2")
            $global:OZOTest.Media | Should -Contain "sources\install.wim=wim+saved+only2"
        }
        It "changes the only image of an ISO without an edition in build.json" {
            $global:OZOTest.Dism.Images = @("Windows 11 Pro")
            (Invoke-Build -Json (Get-Json -Windows '{ "image": { "drivers": [ "drivers" ] } }')).Code | Should -Be 0
            $global:OZOTest.Media | Should -Contain "sources\install.wim=wim+saved+only1"
        }
        It "only warns about AppX names that aren't in the image, ignores case, and removes a name given twice once" {
            $Run = Invoke-Build -Json (Get-Json -Windows '{ "image": { "edition": 2, "removeAppx": [ "microsoft.PAINT", "OZO.Test.None", "Microsoft.Paint", "ozo.test.none" ] } }')
            $Run.Code | Should -Be 0
            $Run.Log | Should -Match "(?mi)^Warning: windows\.image\.removeAppx: the Windows image has no OZO\.Test\.None, so nothing was removed for it\. The image had: Microsoft\.BingNews, Microsoft\.Paint\.$"
            @(Get-ImageCall | Where-Object { $_ -like "remove *" }) | Should -Be @("remove Microsoft.Paint_1.0_x64")
        }
        It "refuses before the copy, listing the editions: <Name>" -ForEach @(
            @{ Name = "an unknown name"; Image = '"edition": "Windows 12"'; Text = "the source ISO has no edition Windows 12, .* The source ISO has: 1 = Windows 11 Home, 2 = Windows 11 Pro, 3 = Windows 11 Enterprise\." }
            @{ Name = "an unknown index"; Image = '"edition": 4'; Text = "the source ISO has no edition 4, .* 3 = Windows 11 Enterprise\." }
            @{ Name = "an index as a string, which is a name"; Image = '"edition": "2"'; Text = "the source ISO has no edition 2, " }
            @{ Name = "drivers without an edition"; Image = '"drivers": [ "drivers" ]'; Text = "drivers or removeAppx, but no edition, .* 2 = Windows 11 Pro" }
            @{ Name = "removeAppx without an edition"; Image = '"removeAppx": [ "Microsoft.Paint" ]'; Text = "drivers or removeAppx, but no edition, .* 2 = Windows 11 Pro" }
        ) {
            $Run = Invoke-Build -Json (Get-Json -Windows ('{ "image": { ' + $Image + ' } }'))
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match ("(?m)^Error: build\.json: .*" + $Text)
            $global:OZOTest.Dism.CopiedBefore | Should -Be 0
            @(Get-ImageCall).Count | Should -Be 0
        }
        It "asks for the index when two editions have the name" {
            $global:OZOTest.Dism.Images = @("Windows 11 Pro", "Windows 11 Pro")
            $Run = Invoke-Build -Json (Get-Json -Windows '{ "image": { "edition": "Windows 11 Pro" } }')
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "more than one edition named Windows 11 Pro\. Give the index"
        }
        It "refuses an ISO without an install.wim, in plain words: <Name>" -ForEach @(
            @{ Name = "install.esd"; New = "install.esd"; Text = "it has sources\\install\.esd, which this script can't change\. Use an ISO with an install\.wim" }
            @{ Name = "install.swm"; New = "install.swm"; Text = "it has sources\\install\.swm, which this script can't change" }
            @{ Name = "none"; New = "other.bin"; Text = "it has no Windows image that this script knows" }
        ) {
            Rename-Item -LiteralPath ($script:Root + "\volume\sources\install.wim") -NewName $New
            $Run = Invoke-Build -Json (Get-Json -Windows '{ "image": { "edition": 1 } }')
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match ("(?m)^Error: The source ISO has no sources\\install\.wim, which windows\.image needs; " + $Text)
            # Without windows.image, the same ISO still builds
            Reset-OZOTest
            (Invoke-Build -Json (Get-Json)).Code | Should -Be 0
        }
        It "dismounts without saving, cleans up and gives DISM's reason on one line when it fails to <Call>" -ForEach @(
            @{ Call = "mount-image"; Step = "mounting the Windows image" }
            @{ Call = "packages"; Step = "removing AppX packages" }
            @{ Call = "remove"; Step = "removing AppX packages" }
            @{ Call = "driver"; Step = "adding the drivers of windows\.image\.drivers\[0\]" }
            @{ Call = "save"; Step = "saving the Windows image" }
        ) {
            $global:OZOTest.Dism.Fail = @{ $Call = "OZO Test reason.`r`nSecond line.`r`n" }
            $Run = Invoke-Build -Json (Get-Json -Windows $script:FullImage)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match ("(?m)^Error: Couldn't change the Windows image, while " + $Step + ": OZO Test reason\. Second line\.$")
            (Get-ImageCall)[-1] | Should -Be "discard"
            $global:OZOTest.Calls -join "`n" | Should -Not -Match "oscdimg|export"
            [System.IO.File]::Exists($script:ISO) | Should -BeFalse
        }
        It "cleans up when the export fails, with nothing left to dismount" {
            $global:OZOTest.Dism.Fail = @{ export = "OZO Test reason" }
            $Run = Invoke-Build -Json (Get-Json -Windows $script:FullImage)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "while exporting the edition to a new install\.wim: OZO Test reason"
            (Get-ImageCall)[-1] | Should -Be "export 2"
        }
        It "refuses a driver that isn't signed, although DISM added it" {
            $global:OZOTest.Dism.Unsigned = @("gpu.inf")
            $Run = Invoke-Build -Json (Get-Json -Windows $script:FullImage)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "while adding the drivers of windows\.image\.drivers\[1\]: Windows says that these drivers aren't signed, or were changed after signing: gpu\.inf\."
            (Get-ImageCall)[-1] | Should -Be "discard"
        }
        It "tries a failed dismount again" {
            $global:OZOTest.Dism.Fail = @{ driver = "OZO Test reason" }
            $global:OZOTest.Dism.BadDiscards = 2
            $Run = Invoke-Build -Json (Get-Json -Windows $script:FullImage)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Not -Match "Couldn't dismount"
            @(Get-ImageCall)[-5..-1] | Should -Be @("discard failed", "sleep 5", "discard failed", "sleep 5", "discard")
        }
        It "deletes nothing under an image that stays mounted, and says what to run: <Name>" -ForEach @(
            @{ Name = "the dismount fails"; Bad = 99; Fail = @{ driver = "OZO Test reason" }; Stays = $false }
            @{ Name = "Windows can't list the mounted images"; Bad = 0; Fail = @{ driver = "OZO Test reason"; list = "OZO Test list" }; Stays = $false }
            @{ Name = "Windows still lists the image after saving it"; Bad = 99; Fail = @{}; Stays = $true }
        ) {
            $global:OZOTest.Dism.Fail = $Fail
            $global:OZOTest.Dism.BadDiscards = $Bad
            $global:OZOTest.Dism.StaysMounted = $Stays
            $Run = Invoke-Build -Json (Get-Json -Windows $script:FullImage)
            $Mounted = $global:OZOTest.Dism.Mounted
            $Work = [System.IO.Path]::GetDirectoryName($Mounted)
            Try {
                $Run.Code | Should -Be 1
                [System.IO.File]::Exists($Mounted + "\mounted.txt") | Should -BeTrue
                [System.IO.File]::Exists($Work + "\media\sources\install.wim") | Should -BeTrue
                @($Run.Log -split "`n" | Where-Object { $_ -match "Couldn't dismount" }).Count | Should -Be 1
                $Run.Log | Should -Match ([Regex]::Escape("then run Dismount-WindowsImage -Path '" + $Mounted + "' -Discard."))
                $Run.Log | Should -Match ([Regex]::Escape("Delete " + $Work + " only when"))
                # The next build names the folder, and says to dismount it before deleting it
                Reset-OZOTest
                (Invoke-Build -Json (Get-Json)).Log | Should -Match ([Regex]::Escape("If no other build is running, run Dismount-WindowsImage -Path '" + $Mounted + "' -Discard if Get-WindowsImage -Mounted lists that folder, and only then delete it."))
            } Finally {
                $global:OZOTest.Dism.Mounted = ""
                Remove-Item -LiteralPath $Work -Recurse -Force
            }
        }
        It "suggests one command with the exact path, whatever the path holds" {
            # Give the Windows folder of this test a name with both kinds of quotes
            $Real = $global:OZOTestRoot
            $global:OZOTestRoot = $Real + "\o'n" + [Char]0x2019 + "e; OZO-Test #"
            $null = [System.IO.Directory]::CreateDirectory($global:OZOTestRoot + "\windows\Temp")
            Copy-Item -LiteralPath ($Real + "\x86") -Destination $global:OZOTestRoot -Recurse
            $global:OZOTest.Dism.Fail = @{ packages = "OZO Test reason" }
            $global:OZOTest.Dism.BadDiscards = 99
            Try {
                $Run = Invoke-Build -Json (Get-Json -Windows '{ "image": { "edition": 2, "removeAppx": [ "Microsoft.Paint" ] } }')
                $Mounted = $global:OZOTest.Dism.Mounted
                $Mounted.StartsWith($global:OZOTestRoot) | Should -BeTrue
                $Run.Code | Should -Be 1
                $First = Get-SuggestedCommand -Log $Run.Log
                # The next build suggests the same command for the folder that was left
                Reset-OZOTest
                $Next = Get-SuggestedCommand -Log (Invoke-Build -Json (Get-Json)).Log
            } Finally {
                $global:OZOTest.Dism.Mounted = ""
                Remove-Item -LiteralPath $global:OZOTestRoot -Recurse -Force
                $global:OZOTestRoot = $Real
            }
            ForEach ($Command in @($First, $Next)) {
                $Command.Name | Should -Be "Dismount-WindowsImage"
                $Command.Elements.Count | Should -Be 4
                $Command.Elements[2].Value | Should -BeExactly $Mounted
            }
        }
        It "refuses a link that appears in a driver folder after it was checked, before mounting" {
            $global:OZOTest.OnCopy = [ScriptBlock]::Create('Param ($Line) $To = [Regex]::Matches($Line, ''"([^"]+)"'')[1].Groups[1].Value; $null = cmd.exe /c mklink /J ($To + "\link") $env:SystemRoot')
            $Run = Invoke-Build -Json (Get-Json -Windows $script:FullImage)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "while copying the drivers of windows\.image\.drivers\[0\]: a junction or symbolic link was copied"
            @(Get-ImageCall).Count | Should -Be 0
            Test-Path -LiteralPath ($env:SystemRoot + "\System32") | Should -BeTrue
        }
        It "changes nothing with -WhatIf, and says that the source ISO wasn't looked into" {
            $Run = Invoke-Build -Json (Get-Json -Windows $script:FullImage) -Extra @{ WhatIf = $true }
            $Run.Code | Should -Be 0
            $global:OZOTest.Calls.Count | Should -Be 0
            $Run.Log | Should -Match "such as its editions, are checked only when the ISO is built"
        }
    }

    Context "Clashes" {
        It "keeps the source ISO's file, warns with the path, and adds the rest" {
            Write-File -Path ($script:Root + "\volume\Extra\ONE.txt") -Text "theirs"
            $Run = Invoke-Build -Json (Get-Json -Windows '{ "media": { "answerFile": "answers/client.xml", "folders": [ { "path": "files", "target": "/extra" } ] } }')
            $Run.Code | Should -Be 0
            $Run.Log | Should -Match "(?m)^Warning: Kept the source ISO's own files, and left out 1 of the build's that have the same paths: extra\\one\.txt\.$"
            $global:OZOTest.Media | Should -Contain "Extra\ONE.txt=theirs"
            $global:OZOTest.Media | Should -Contain "Extra\sub\two.txt=two"
        }
        It "leaves out a file that needs a folder where the source ISO has a file" {
            Write-File -Path ($script:Root + "\volume\sub") -Text "theirs"
            $Run = Invoke-Build -Json (Get-Json -Windows '{ "media": { "folders": [ { "path": "files", "target": "/" } ] } }')
            $Run.Code | Should -Be 0
            $Run.Log | Should -Match "left out 1 of the build's that have the same paths: sub\\two\.txt\."
            $global:OZOTest.Media | Should -Contain "sub=theirs"
        }
        It "refuses a source ISO with its own autounattend.xml when the build has an answer file" {
            Write-File -Path ($script:Root + "\volume\Autounattend.xml") -Text "theirs"
            $Run = Invoke-Build -Json (Get-Json -Windows '{ "media": { "answerFile": "answers/client.xml" } }')
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "(?m)^Error: .*the source ISO already has an autounattend\.xml"
            [System.IO.File]::Exists($script:ISO) | Should -BeFalse
        }
        It "warns when the ISO gets an autounattend.xml that the build didn't name as its answer file" {
            Write-File -Path ($script:Root + "\volume\autounattend.xml") -Text "theirs"
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Code | Should -Be 0
            $Run.Log | Should -Match "(?m)^Warning: The ISO holds an autounattend\.xml"
        }
        It "refuses two of the build's own files for one path: <Case>" -ForEach @(
            @{ Case = "same file"; Folders = '{ "path": "files", "target": "/x" }, { "path": "files", "target": "/X" }'; Text = "windows\.media\.folders\[0\] and windows\.media\.folders\[1\] both put a file at /X/one\.txt" }
            @{ Case = "file and folder"; Folders = '{ "path": "files", "target": "/" }, { "path": "files", "target": "/one.txt" }'; Text = "puts a file at /one\.txt on the ISO, where windows\.media\.folders\[1\] needs a folder" }
            @{ Case = "answer file"; Folders = '{ "path": "answer2", "target": "/" }'; Text = "windows\.media\.answerFile and windows\.media\.folders\[0\] both put a file at /autounattend\.xml" }
        ) {
            Write-File -Path ($script:Build + "\answer2\autounattend.xml")
            $Run = Invoke-Build -Json (Get-Json -Windows ('{ "media": { "answerFile": "answers/client.xml", "folders": [ ' + $Folders + ' ] } }'))
            $Run.Log | Should -Match $Text
            $Run.Code | Should -Be 1
            [System.IO.File]::Exists($script:ISO) | Should -BeFalse
        }
    }

    Context "Failures" {
        It "never replaces an ISO that exists" {
            Write-File -Path $script:ISO -Text "mine"
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "ozo\.test-build\.iso already exists"
            [System.IO.File]::ReadAllText($script:ISO) | Should -Be "mine"
            $global:OZOTest.Calls.Count | Should -Be 0
        }
        It "never replaces an ISO that appears while it builds" {
            $global:OZOTest.BeforeOscdimg = [ScriptBlock]::Create("[System.IO.File]::WriteAllText('" + $script:ISO + "', 'mine')")
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "Couldn't save the finished ISO as"
            [System.IO.File]::ReadAllText($script:ISO) | Should -Be "mine"
        }
        It "gives oscdimg's own reason, without its progress" {
            $global:OZOTest.Oscdimg = @{ ExitCode = 1; Output = "Copyright`r`n`r`nERROR: OZO Test reason`r`nError 2: more" }
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "(?m)^Error: Couldn't create the ISO: oscdimg exited with 1: Copyright ERROR: OZO Test reason Error 2: more$"
        }
        It "gives Windows' own reason when the source ISO can't be mounted" {
            $global:OZOTest.MountError = "OZO Test mount reason"
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "(?m)^Error: Couldn't copy the files of the source ISO .*OZO Test mount reason"
        }
        It "suggests one command with the exact path when the source ISO can't be dismounted" {
            $Source = $script:Root + "\so'ur" + [Char]0x2019 + "ce; OZO-Test #.iso"
            [System.IO.File]::Copy($script:Source, $Source, $true)
            $global:OZOTest.BadDismounts = 1
            Try { $Run = Invoke-Build -Json (Get-Json) -Extra @{ SourcePath = $Source } } Finally { [System.IO.File]::Delete($Source) }
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match ("(?m)^Error: " + [Regex]::Escape("Couldn't dismount " + $Source + ": OZO Test dismount reason. Close any program that uses its files, then run Dismount-DiskImage -ImagePath '"))
            $Command = Get-SuggestedCommand -Log $Run.Log
            $Command.Name | Should -Be "Dismount-DiskImage"
            $Command.Elements.Count | Should -Be 3
            $Command.Elements[2].Value | Should -BeExactly $Source
        }
        It "stops with robocopy's reason when it can't copy a file from <Name>" -ForEach @(
            @{ Name = "a media folder"; Windows = '{ "media": { "folders": [ { "path": "files", "target": "/x" } ] } }'; Text = "Couldn't add the build's files to the ISO: " }
            @{ Name = "a driver folder"; Windows = '{ "image": { "edition": 2, "drivers": [ "files" ] } }'; Text = "Couldn't change the Windows image, while copying the drivers of windows\.image\.drivers\[0\]: " }
        ) {
            Write-File -Path ($script:Build + "\files\net.inf")
            # Another program holds one of the files open
            $Handle = [System.IO.File]::Open(($script:Build + "\files\one.txt"), "Open", "Read", "None")
            Try { $Run = Invoke-Build -Json (Get-Json -Windows $Windows) } Finally { $Handle.Dispose() }
            $Run.Code | Should -Be 1
            # Windows' error 32 is a sharing violation; its text depends on the display language
            $Run.Log | Should -Match ("(?m)^Error: " + $Text + "robocopy exited with \d+: .* 32 \(0x00000020\)")
            $global:OZOTest.Calls -join "`n" | Should -Not -Match "mount-image|oscdimg"
            [System.IO.File]::Exists($script:ISO) | Should -BeFalse
        }
        It "refuses a source ISO without the UEFI boot file" {
            Remove-Item -LiteralPath ($script:Root + "\volume\efi") -Recurse -Force
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "doesn't look like a Windows installer ISO"
        }
        It "refuses a source ISO with another hash, giving both" {
            Write-File -Path $script:Source -Text "other"
            $Run = Invoke-Build -Json (Get-Json)
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match ("source\.sha256 is " + $script:Hash.ToLowerInvariant() + ", but the file's is [0-9a-f]{64}\.")
            $global:OZOTest.Calls.Count | Should -Be 0
        }
        It "builds nothing from a source ISO that it can't check, and gives the reason: <Name>" -ForEach @(
            @{ Name = "another program is writing it, so it can't be opened"; Access = "Write"; Locked = $false }
            @{ Name = "another program has locked its contents, so it opens but can't be hashed"; Access = "Read"; Locked = $true }
        ) {
            # The file still has the right hash, so only the failure to read it can stop the build
            $Handle = [System.IO.File]::Open($script:Source, "Open", $Access, "Read, Write")
            $Reader = $null
            $Opened = $false
            $Reason = ""
            Try {
                If ($Locked -eq $true) { $Handle.Lock(0, $Handle.Length) }
                # Read the file as the script does, to show which step fails and to get Windows' reason, whose text depends on the display language
                Try {
                    $Reader = [System.IO.File]::Open($script:Source, "Open", "Read", "Read")
                    $Opened = $true
                    $null = $Reader.ReadByte()
                } Catch {
                    $Reason = $_.Exception.GetBaseException().Message
                } Finally {
                    If ($null -ne $Reader) { $Reader.Dispose() }
                }
                $Run = Invoke-Build -Json (Get-Json)
            } Finally {
                $Handle.Dispose()
            }
            $Opened | Should -Be $Locked
            $Reason | Should -Not -BeNullOrEmpty
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match ("(?m)^Error: " + [Regex]::Escape("Couldn't read " + $script:Source + ": ") + ".*" + [Regex]::Escape($Reason))
            $Run.Out.Count | Should -Be 0
            $global:OZOTest.Calls.Count | Should -Be 0
            [System.IO.File]::Exists($script:ISO) | Should -BeFalse
        }
        It "keeps the source ISO from being changed between the check and the end of the build, then lets it go" {
            $global:OZOTest.BeforeOscdimg = [ScriptBlock]::Create("try { [System.IO.File]::WriteAllText('" + $script:Source + "', 'changed'); `$global:OZOTest.Log.Add('CHANGED') } catch { `$global:OZOTest.Log.Add('LOCKED') }")
            (Invoke-Build -Json (Get-Json)).Log | Should -Match "(?m)^LOCKED$"
            { [System.IO.File]::WriteAllText($script:Source, "changed") } | Should -Not -Throw
        }
        It "refuses a link that appears in a folder after it was checked" {
            # The fake adds the junction to robocopy's copy, as a symbolic link copied with /SL would be
            $global:OZOTest.OnCopy = [ScriptBlock]::Create('Param ($Line) $To = [Regex]::Matches($Line, ''"([^"]+)"'')[1].Groups[1].Value; $null = cmd.exe /c mklink /J ($To + "\link") $env:SystemRoot')
            $Run = Invoke-Build -Json (Get-Json -Windows '{ "media": { "folders": [ { "path": "files", "target": "/x" } ] } }')
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "a junction or symbolic link was copied \(link\)"
            Test-Path -LiteralPath ($env:SystemRoot + "\System32") | Should -BeTrue
        }
        It "says which parameter is missing or wrong, without prompting: <Name>" -ForEach @(
            @{ Name = "no -BuildPath"; Extra = @{ BuildPath = "" }; Text = "-BuildPath is required\." }
            @{ Name = "no -OutputPath"; Extra = @{ OutputPath = "" }; Text = "-OutputPath is required\." }
            @{ Name = "no source"; Extra = @{ SourcePath = "" }; Text = "No source ISO was given" }
            @{ Name = "missing output folder"; Extra = @{ OutputPath = "Z:\OZO.Test\none" }; Text = "-OutputPath: the folder 'Z:\\OZO\.Test\\none' doesn't exist" }
            @{ Name = "registry path"; Extra = @{ BuildPath = "HKCU:\Software" }; Text = "-BuildPath: the folder 'HKCU:\\Software' doesn't exist" }
            @{ Name = "missing source"; Extra = @{ SourcePath = "OZO.Test.none.iso" }; Text = "-SourcePath: the file 'OZO\.Test\.none\.iso' doesn't exist" }
        ) {
            $Run = Invoke-Build -Json (Get-Json) -Extra $Extra
            $Run.Log | Should -Match ("(?m)^Error: " + $Text)
            $Run.Code | Should -Be 1
        }
        It "refuses a junction as <Parameter>" -ForEach @(
            @{ Parameter = "BuildPath"; Leaf = "build dir" }
            @{ Parameter = "OutputPath"; Leaf = "out dir" }
        ) {
            Write-File -Path ($script:Build + "\build.json") -Text (Get-Json)
            $Junction = $script:Root + "\junction"
            & cmd.exe /c mklink /J $Junction ($script:Root + "\" + $Leaf) | Out-Null
            Try { $Run = Invoke-Build -Extra @{ $Parameter = $Junction } } Finally { [System.IO.Directory]::Delete($Junction) }
            $Run.Log | Should -Match ("(?m)^Error: -" + $Parameter + ": .*\\junction is a junction or symbolic link\.")
            $Run.Code | Should -Be 1
            $global:OZOTest.Calls.Count | Should -Be 0
        }
        It "says that oscdimg is missing" {
            $Exe = @(Get-ChildItem -LiteralPath ($script:Root + "\x86") -Recurse -Filter "oscdimg.exe")[0].FullName
            [System.IO.File]::Move($Exe, ($Exe + ".off"))
            Try { $Run = Invoke-Build -Json (Get-Json) } Finally { [System.IO.File]::Move(($Exe + ".off"), $Exe) }
            $Run.Code | Should -Be 1
            $Run.Log | Should -Match "oscdimg\.exe not found\. Install the Deployment Tools"
        }
    }

    Context "Accounts that can change the build" {
        It "warns about other accounts: <Item>" -ForEach @(
            @{ Item = "build dir"; Text = "what goes into the ISO" }
            @{ Item = "build dir\build.json"; Text = "what goes into the ISO" }
            @{ Item = "build dir\answers"; Text = "what goes into the ISO" }
            @{ Item = "build dir\answers\client.xml"; Text = "what goes into the ISO" }
            @{ Item = "build dir\files\sub\two.txt"; Text = "what goes into the ISO" }
            @{ Item = "build dir\drivers"; Text = "what goes into the ISO" }
            @{ Item = "build dir\drivers\net\net.inf"; Text = "what goes into the ISO" }
            @{ Item = "source.iso"; Text = "replace the source ISO" }
            @{ Item = "out dir"; Text = "change or replace the finished ISO" }
        ) {
            Write-File -Path ($script:Build + "\drivers\net\net.inf")
            $Json = Get-Json -Windows '{ "media": { "answerFile": "answers/client.xml", "folders": [ { "path": "files", "target": "/x" } ] }, "image": { "drivers": [ "drivers" ] } }'
            Write-File -Path ($script:Build + "\build.json") -Text $Json
            $Path = $script:Root + "\" + $Item
            # Give the Guests group, which no test account is in, write access; it inherits downwards from a folder
            & icacls.exe $Path /grant "*S-1-5-32-546:$(If ([System.IO.Directory]::Exists($Path)) { '(OI)(CI)' })M" | Out-Null
            $LASTEXITCODE | Should -Be 0
            $Run = Invoke-Build -Extra @{ WhatIf = $true }
            $Lines = @($Run.Log -split "`n" | Where-Object { $_ -match "can be changed by" })
            $Lines.Count | Should -Be 1
            $Lines[0] | Should -Match ("^Warning: " + [Regex]::Escape($Path) + " can be changed by .*" + $Text)
            $Run.Code | Should -Be 0
        }
        It "doesn't warn about administrators or the account running the script" {
            (Invoke-Build -Json (Get-Json) -Extra @{ WhatIf = $true }).Log | Should -Not -Match "can be changed by"
        }
    }

    Context "build.json" {
        It "refuses <Name>" -ForEach @(
            @{ Name = "invalid JSON"; From = '"kind"'; To = 'kind"'; Text = "build\.json can't be read as JSON: \S" }
            @{ Name = "another schemaVersion"; From = ': 1,'; To = ': 2,'; Text = "schemaVersion must be the number 1" }
            @{ Name = "schemaVersion as a string"; From = ': 1,'; To = ': "1",'; Text = "schemaVersion must be the number 1" }
            @{ Name = "schemaVersion as a fraction"; From = ': 1,'; To = ': 1.0,'; Text = "schemaVersion must be the number 1" }
            @{ Name = "schemaVersion as true"; From = ': 1,'; To = ': true,'; Text = "schemaVersion must be the number 1" }
            @{ Name = "a missing key"; From = '"schemaVersion": 1,'; To = ''; Text = "schemaVersion is missing" }
            @{ Name = "a Linux build"; From = '"kind": "windows"'; To = '"kind": "linux"'; Text = "kind is linux\. .*use OZO Customize Linux ISOs" }
            @{ Name = "another kind"; From = '"kind": "windows"'; To = '"kind": "Windows"'; Text = 'kind must be "windows"' }
            @{ Name = "an unknown key"; From = '"windows":'; To = '"extra": 1, "windows":'; Text = "unknown key extra\. The keys here are: schemaVersion, kind, name, source, windows" }
            @{ Name = "a key in the wrong case"; From = '"name":'; To = '"Name":'; Text = "unknown key Name; did you mean name\?" }
            @{ Name = "a Linux part"; From = '"windows":'; To = '"linux": {}, "windows":'; Text = "linux is only for Linux builds" }
            @{ Name = "a capital in the name"; From = 'ozo.test-build'; To = 'Ozo'; Text = "name must be 1 to 64 lower-case letters" }
            @{ Name = "a name with a line feed at its end"; From = 'ozo.test-build'; To = 'ozo\n'; Text = "name must be 1 to 64" }
            @{ Name = "a name of 65 characters"; From = 'ozo.test-build'; To = ('a' * 65); Text = "name must be 1 to 64" }
            @{ Name = "a device name"; From = 'ozo.test-build'; To = 'nul.x'; Text = "name is 'nul\.x', which Windows reserves" }
            @{ Name = "the device name con"; From = 'ozo.test-build'; To = 'con'; Text = "name is 'con', which Windows reserves" }
            @{ Name = "the device name prn"; From = 'ozo.test-build'; To = 'prn'; Text = "name is 'prn', which Windows reserves" }
            @{ Name = "the device name aux.x"; From = 'ozo.test-build'; To = 'aux.x'; Text = "name is 'aux\.x', which Windows reserves" }
            @{ Name = "the device name com1"; From = 'ozo.test-build'; To = 'com1'; Text = "name is 'com1', which Windows reserves" }
            @{ Name = "the device name lpt9.x"; From = 'ozo.test-build'; To = 'lpt9.x'; Text = "name is 'lpt9\.x', which Windows reserves" }
            @{ Name = "a name that starts with a dot"; From = 'ozo.test-build'; To = '.a'; Text = "name must be 1 to 64 .* starting with a letter or digit" }
            @{ Name = "a name that starts with a hyphen"; From = 'ozo.test-build'; To = '-a'; Text = "name must be 1 to 64 .* starting with a letter or digit" }
            @{ Name = "a name that starts with an underscore"; From = 'ozo.test-build'; To = '_a'; Text = "name must be 1 to 64 .* starting with a letter or digit" }
            @{ Name = "a Linux verify method"; From = '"verify": "sha256"'; To = '"verify": "debian-cd-checksums"'; Text = 'source\.verify must be "sha256"' }
            @{ Name = "source.release"; From = '"verify":'; To = '"release": "13", "verify":'; Text = "source\.release is only for Linux builds" }
            @{ Name = "source that isn't an object"; From = '"source": {'; To = '"source": "x", "old": {'; Text = "source must be an object" }
            @{ Name = "windows as null"; From = '"windows": {}'; To = '"windows": null'; Text = "windows must be an object" }
            @{ Name = "windows as a list"; From = '"windows": {}'; To = '"windows": [ {} ]'; Text = "windows must be an object" }
            @{ Name = "an image that isn't an object"; From = '"windows": {}'; To = '"windows": { "image": "Windows 11 Pro" }'; Text = "windows\.image must be an object" }
            @{ Name = "an unknown image key"; From = '"windows": {}'; To = '"windows": { "image": { "removeAppX": [] } }'; Text = "unknown key windows\.image\.removeAppX; did you mean windows\.image\.removeAppx\?" }
            @{ Name = "edition 0"; From = '"windows": {}'; To = '"windows": { "image": { "edition": 0 } }'; Text = "windows\.image\.edition must be the edition's name" }
            @{ Name = "an edition that is too large a number"; From = '"windows": {}'; To = '"windows": { "image": { "edition": 4294967297 } }'; Text = "windows\.image\.edition must be" }
            @{ Name = "an empty edition"; From = '"windows": {}'; To = '"windows": { "image": { "edition": " " } }'; Text = "windows\.image\.edition must be" }
            @{ Name = "edition as true"; From = '"windows": {}'; To = '"windows": { "image": { "edition": true } }'; Text = "windows\.image\.edition must be" }
            @{ Name = "drivers that isn't a list"; From = '"windows": {}'; To = '"windows": { "image": { "drivers": "files" } }'; Text = "windows\.image\.drivers must be a list" }
            @{ Name = "a driver folder that isn't there"; From = '"windows": {}'; To = '"windows": { "image": { "drivers": [ "none" ] } }'; Text = "windows\.image\.drivers\[0\] isn't in the build folder" }
            @{ Name = "a driver file instead of a folder"; From = '"windows": {}'; To = '"windows": { "image": { "drivers": [ "files/one.txt" ] } }'; Text = "windows\.image\.drivers\[0\] must be a folder" }
            @{ Name = "a driver folder without an .inf file"; From = '"windows": {}'; To = '"windows": { "image": { "drivers": [ "files" ] } }'; Text = "windows\.image\.drivers\[0\] has no \.inf file" }
            @{ Name = "removeAppx that isn't a list"; From = '"windows": {}'; To = '"windows": { "image": { "removeAppx": "x" } }'; Text = "windows\.image\.removeAppx must be a list" }
            @{ Name = "a removeAppx entry that isn't a string"; From = '"windows": {}'; To = '"windows": { "image": { "removeAppx": [ "x", 1 ] } }'; Text = "windows\.image\.removeAppx must be a list" }
            @{ Name = "an empty removeAppx entry"; From = '"windows": {}'; To = '"windows": { "image": { "removeAppx": [ "" ] } }'; Text = "windows\.image\.removeAppx must be a list" }
            @{ Name = "an unknown media key"; From = '"windows": {}'; To = '"windows": { "media": { "files": [] } }'; Text = "unknown key windows\.media\.files" }
            @{ Name = "folders that isn't a list"; From = '"windows": {}'; To = '"windows": { "media": { "folders": { "path": "files", "target": "/x" } } }'; Text = "folders must be a list" }
            @{ Name = "a folder that isn't an object"; From = '"windows": {}'; To = '"windows": { "media": { "folders": [ "files" ] } }'; Text = "folders\[0\] must be an object" }
            @{ Name = "a folder without a target"; From = '"windows": {}'; To = '"windows": { "media": { "folders": [ { "path": "files" } ] } }'; Text = "folders\[0\]\.target is missing" }
            @{ Name = "a target without /"; From = '"windows": {}'; To = '"windows": { "media": { "folders": [ { "path": "files", "target": "x" } ] } }'; Text = "folders\[0\]\.target must be a string that starts with /" }
            @{ Name = "a target that leaves the ISO"; From = '"windows": {}'; To = '"windows": { "media": { "folders": [ { "path": "files", "target": "/../x" } ] } }'; Text = "folders\[0\]\.target must not hold \. or \.\." }
        ) {
            $Json = Get-Json
            $Json.Contains($From) | Should -BeTrue
            $Run = Invoke-Build -Json $Json.Replace($From, $To)
            $Run.Log | Should -Match ("(?m)^Error: .*" + $Text)
            $Run.Code | Should -Be 1
            $global:OZOTest.Calls.Count | Should -Be 0
        }
        It "refuses <Name>" -ForEach @(
            @{ Name = "an empty file"; Json = ""; Text = "must hold one JSON object" }
            @{ Name = "a list"; Json = "[ {} ]"; Text = "must hold one JSON object" }
            @{ Name = "a missing sha256"; Json = '{ "schemaVersion": 1, "kind": "windows", "name": "x", "source": { "verify": "sha256" }, "windows": {} }'; Text = "source\.sha256 is missing" }
            @{ Name = "a short sha256"; Json = '{ "schemaVersion": 1, "kind": "windows", "name": "x", "source": { "verify": "sha256", "sha256": "abc" }, "windows": {} }'; Text = "source\.sha256 must be a string of 64" }
        ) {
            $Run = Invoke-Build -Json $Json
            $Run.Log | Should -Match ("(?m)^Error: .*" + $Text)
            $Run.Code | Should -Be 1
        }
        It "doesn't repeat the text of a build.json that can't be read" {
            # Windows PowerShell 5.1 adds the whole file to its error
            $Run = Invoke-Build -Json ("{`r`n" + '"name": "x",' + "`r`n" + '"note": "OZO.Test.Marker",' + "`r`n" + '"kind" "windows"' + "`r`n}")
            $Run.Log | Should -Match "(?m)^Error: .*build\.json can't be read as JSON: \S"
            $Run.Log | Should -Not -Match "OZO\.Test\.Marker"
            $Run.Code | Should -Be 1
        }
        It "says that build.json is missing" {
            $Run = Invoke-Build
            $Run.Log | Should -Match "(?m)^Error: build\.json isn't in the build folder"
            $Run.Code | Should -Be 1
        }
        It "reports every problem at once" {
            $Run = Invoke-Build -Json '{ "schemaVersion": 2, "kind": "windows", "name": "X", "source": {}, "windows": { "a": 1 } }'
            @($Run.Log -split "`n" | Where-Object { $_ -like "Error: build.json:*" }).Count | Should -Be 5
        }
        It "reads UTF-8 without a byte order mark, and accepts an upper-case hash" {
            $Folder = "f" + [Char]0xFC + "r"
            Write-File -Path ($script:Build + "\" + $Folder + "\a.txt") -Text "a"
            $Run = Invoke-Build -Json (Get-Json -Windows ('{ "media": { "folders": [ { "path": "' + $Folder + '", "target": "/x" } ] } }'))
            $Run.Code | Should -Be 0
            $global:OZOTest.Media | Should -Contain "x\a.txt=a"
        }
        It "refuses the path <Path>" -ForEach @(
            @{ Path = ""; Text = "is empty\." }
            @{ Path = "answers\\client.xml"; Text = "must use / between folders" }
            @{ Path = "/answers/client.xml"; Text = "must be relative" }
            @{ Path = "C:/answers/client.xml"; Text = "must be relative" }
            @{ Path = "../build dir/answers/client.xml"; Text = "must not hold \. or \.\." }
            @{ Path = "./answers/client.xml"; Text = "must not hold \. or \.\." }
            @{ Path = "answers//client.xml"; Text = "has an empty part" }
            @{ Path = "answers/client.xml:stream"; Text = "holds a character" }
            @{ Path = "answers/client.xml."; Text = "ends with a space or a dot" }
            @{ Path = "answers/nul"; Text = "reserves for a device" }
            @{ Path = "answers/missing.xml"; Text = "isn't in the build folder: .*missing\.xml doesn't exist" }
            @{ Path = "answers"; Text = "must be a file, but .*answers is a folder" }
            @{ Path = "answers/client.xml/x"; Text = "must be a folder, but .*client\.xml is a file" }
        ) {
            $Run = Invoke-Build -Json (Get-Json -Windows ('{ "media": { "answerFile": "' + $Path + '" } }'))
            $Run.Log | Should -Match ("(?m)^Error: build\.json: windows\.media\.answerFile .*" + $Text)
            $Run.Code | Should -Be 1
        }
        It "refuses the source.file <Path>" -ForEach @(
            @{ Path = "../source.iso"; Text = "must not hold \. or \.\." }
            @{ Path = "iso/missing.iso"; Text = "isn't in the build folder: .*iso doesn't exist" }
            @{ Path = "link/own.iso"; Text = "leads through a junction or symbolic link, .*link" }
        ) {
            Write-File -Path ($script:Build + "\isos\own.iso") -Text "source"
            $Junction = $script:Build + "\link"
            & cmd.exe /c mklink /J $Junction ($script:Build + "\isos") | Out-Null
            Try { $Run = Invoke-Build -Json (Get-Json -Source (', "file": "' + $Path + '"')) -Extra @{ SourcePath = "" } } Finally { [System.IO.Directory]::Delete($Junction) }
            $Run.Log | Should -Match ("(?m)^Error: build\.json: source\.file " + $Text)
            $Run.Code | Should -Be 1
            $global:OZOTest.Calls.Count | Should -Be 0
        }
        It "refuses a junction: <Name>" -ForEach @(
            @{ Name = "on the way to a file"; Link = "link"; Windows = '{ "media": { "answerFile": "link/client.xml" } }'; Text = "leads through a junction" }
            @{ Name = "inside a folder"; Link = "files\sub\link"; Windows = '{ "media": { "folders": [ { "path": "files", "target": "/x" } ] } }'; Text = "holds a junction" }
        ) {
            $Junction = $script:Build + "\" + $Link
            & cmd.exe /c mklink /J $Junction ($script:Build + "\answers") | Out-Null
            Try {
                $Run = Invoke-Build -Json (Get-Json -Windows $Windows)
            } Finally {
                [System.IO.Directory]::Delete($Junction)
            }
            $Run.Log | Should -Match $Text
            $Run.Code | Should -Be 1
        }
    }
}

Describe "The script file" {
    BeforeAll {
        $script:Lines = [System.IO.File]::ReadAllLines($script:RealScript)
        $script:Bytes = [System.IO.File]::ReadAllBytes($script:RealScript)
    }
    It "requires 5.1, the three modules and elevation" {
        $script:Lines[0..2] | Should -Be @("#Requires -Version 5.1", '#Requires -Modules @{ModuleName="OZO";ModuleVersion="1.11.0"},@{ModuleName="OZOLogger";ModuleVersion="1.2.1"},@{ModuleName="OZOFiles";ModuleVersion="1.4.0"}', "#Requires -RunAsAdministrator")
    }
    It "has valid script information, ASCII text and CRLF line endings" {
        # The information block names the change log's version
        [System.IO.File]::ReadAllText($script:RealScript) | Should -Match "(?m)^    \.VERSION 1\.0\.0\r$"
        @($script:Bytes | Where-Object { $_ -gt 126 -Or ($_ -lt 32 -And $_ -ne 13 -And $_ -ne 10) }).Count | Should -Be 0
        [System.IO.File]::ReadAllText($script:RealScript) -match "(?<!\r)\n" | Should -BeFalse
    }
    It "never prompts: no parameter is mandatory" {
        $Ast = [System.Management.Automation.Language.Parser]::ParseFile($script:RealScript, [ref]$null, [ref]$null)
        $Ast.ParamBlock.Extent.Text | Should -Not -Match "Mandatory=\`$true"
    }
}

Describe "Exit codes in a -File child of <HostName>" -ForEach @(@{ HostName = "powershell.exe" }, @{ HostName = "pwsh.exe" }) {
    BeforeAll {
        # The child loads the same fakes, then the script's own code
        $script:ChildRoot = (New-Item -ItemType Directory -Path (Join-Path -Path $script:Root.Replace(" [1]", "") -ChildPath $HostName) -Force).FullName
        $script:Child = $script:ChildRoot + "\child.ps1"
        New-OZOTestCopy -ScriptPath $script:RealScript -Path $script:Child
        $Fakes = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestFakes.ps1"))
        $Text = [System.IO.File]::ReadAllText($script:Child)
        $Load = "`r`n. '" + $Fakes.Replace("'", "''") + "' -Root '" + $script:ChildRoot + "'`r`nIf (`$env:OZOTestLogger -eq 'throw') { Function global:New-OZOLogger { `$L = [PSCustomObject]@{}; `$L | Add-Member -MemberType ScriptMethod -Name Write -Value { throw 'OZO Test logger' }; `$L } }`r`n"
        $Text.Contains("`r`n# MAIN`r`n") | Should -BeTrue
        [System.IO.File]::WriteAllText($script:Child, $Text.Replace("`r`n# MAIN`r`n", ($Load + "# MAIN`r`n")))
        $null = [System.IO.Directory]::CreateDirectory($script:ChildRoot + "\volume\efi\microsoft\boot")
        [System.IO.File]::WriteAllText(($script:ChildRoot + "\volume\efi\microsoft\boot\efisys.bin"), "boot")
        [System.IO.File]::WriteAllText(($script:ChildRoot + "\source.iso"), "source")
        [System.IO.File]::WriteAllText(($script:ChildRoot + "\build.json"), ('{ "schemaVersion": 1, "kind": "windows", "name": "ozo.test-build", "source": { "verify": "sha256", "sha256": "' + (Get-FileHash -LiteralPath ($script:ChildRoot + "\source.iso")).Hash + '" }, "windows": {} }'))
        # Run the child without this session's module path, which would mislead the other edition
        Function Invoke-Child {
            Param ([String[]]$Arguments, [String]$Logger = "")
            $Saved = $env:PSModulePath
            $env:OZOTestLogger = $Logger
            $ErrorActionPreference = "Continue"
            Try {
                $env:PSModulePath = $null
                $Output = @(& $HostName -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $script:Child @Arguments 2>&1 | ForEach-Object { [String]$_ }) -join "`n"
                [PSCustomObject]@{ Out = $Output; Code = $LASTEXITCODE }
            } Finally {
                $env:PSModulePath = $Saved
                $env:OZOTestLogger = $null
            }
        }
    }
    It "exits 0 and prints the ISO when it is built, then 1 when it already exists" {
        $Arguments = @("-BuildPath", $script:ChildRoot, "-SourcePath", ($script:ChildRoot + "\source.iso"), "-OutputPath", $script:ChildRoot)
        $Run = Invoke-Child -Arguments $Arguments
        $Run.Out | Should -Match "ozo\.test-build\.iso"
        $Run.Code | Should -Be 0
        (Invoke-Child -Arguments $Arguments).Code | Should -Be 1
    }
    It "exits 1 without prompting when it gets no parameters" {
        (Invoke-Child -Arguments @()).Code | Should -Be 1
    }
    It "exits 1 when an unexpected error stops it" {
        $Run = Invoke-Child -Arguments @() -Logger "throw"
        $Run.Out | Should -Match "OZO Test logger"
        $Run.Code | Should -Be 1
    }
}
