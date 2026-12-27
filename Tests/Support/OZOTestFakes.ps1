<#
    .SYNOPSIS
    Loads the modules and defines the fakes that the OZO-Customize-Windows-ISOs unit tests use.
    .DESCRIPTION
    Dot-source this script before the script under test runs, in a Pester BeforeAll block or in a child process. It imports OZOLogger, OZO and OZOFiles from the repositories cloned beside this one, and stops if one is older than the script's #Requires line asks for. It then defines global functions that answer in place of the commands that touch the computer: the disk-image and Windows image commands, oscdimg (robocopy is the real one, on test folders) and OZOLogger. The fakes read and record in $global:OZOTest. New-OZOTestCopy writes the copy of the script that the tests run.
    .PARAMETER Root
    Specifies an existing, empty test folder.
#>

# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fakes answer calls from the script under test, which has another script scope.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fakes; they write only in the test folder.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The fakes take the parameters that the script gives.')]
Param ([Parameter(Mandatory = $true)][String]$Root)

$ScriptPath = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath "..\..\ozo-customize-windows-isos.ps1"))
# Import the modules in dependency order, and check each version against the script's #Requires line
$Required = @([System.Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$null, [ref]$null).ScriptRequirements.RequiredModules)
ForEach ($Name in @("OZOLogger", "OZO", "OZOFiles")) {
    $Manifest = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath ("..\..\..\" + $Name + "-PowerShell-Module\" + $Name + "\" + $Name + ".psd1")))
    If ($null -eq (Get-Module -Name $Name)) { Import-Module -Name $Manifest -ErrorAction Stop }
    $Minimum = @($Required | Where-Object { $_.Name -eq $Name })[0].Version
    If ((Get-Module -Name $Name).Path -notlike ((Split-Path -Path $Manifest) + "\*")) { throw ("Another copy of " + $Name + " is loaded. Run the tests in a new session.") }
    If ((Get-Module -Name $Name).Version -lt $Minimum) { throw ($Name + " in " + $Manifest + " is older than the script requires, " + $Minimum + ".") }
}
# Reset the settings and records; Volume is the folder that stands in for the mounted source ISO
Function global:Reset-OZOTest {
    $global:OZOTest = @{ Root = $global:OZOTestRoot; Attached = $false; Calls = [System.Collections.Generic.List[String]]::new(); Log = [System.Collections.Generic.List[String]]::new(); Volume = (Join-Path -Path $global:OZOTestRoot -ChildPath "volume"); Oscdimg = @{ ExitCode = 0; Output = "Done." }; MountError = ""; BadDismounts = 0; BeforeOscdimg = $null; Media = @(); OnCopy = $null; Free = @{}; CopiedBeforeSpace = -1
        # Dism: the images on the source ISO, the drivers and packages in the image, the calls that fail (a call's name and its error text), how many discards fail first, whether a saved image stays mounted, and the folder that is mounted now
        Dism = @{ Images = @("Windows 11 Home", "Windows 11 Pro", "Windows 11 Enterprise"); Packages = @("Microsoft.BingNews", "Microsoft.Paint"); Fail = @{}; BadDiscards = 0; StaysMounted = $false; Mounted = ""; Image = ""; Unsigned = @(); Added = @(); CopiedBefore = -1 } }
}
$global:OZOTestRoot = $Root
Reset-OZOTest
Function global:New-OZOLogger {
    $Logger = [PSCustomObject]@{}
    $Logger | Add-Member -MemberType ScriptMethod -Name Write -Value { Param ([String]$Message, [String]$Level) $global:OZOTest.Log.Add($Level + ": " + $Message) }
    $Logger
}
Function global:Get-DiskImage { [CmdletBinding()] Param ([String]$ImagePath) [PSCustomObject]@{ Attached = $global:OZOTest.Attached } }
Function global:Mount-DiskImage {
    [CmdletBinding()] Param ([String]$ImagePath, [Switch]$NoDriveLetter)
    If ($global:OZOTest.MountError -ne "") { throw $global:OZOTest.MountError }
    $global:OZOTest.Calls.Add("mount " + $ImagePath + " " + $NoDriveLetter)
    $global:OZOTest.Attached = $true
}
Function global:Dismount-DiskImage {
    [CmdletBinding()] Param ([String]$ImagePath)
    If ($global:OZOTest.BadDismounts -gt 0) { $global:OZOTest.BadDismounts--; throw "OZO Test dismount reason." }
    $global:OZOTest.Calls.Add("dismount " + $ImagePath)
    $global:OZOTest.Attached = $false
}
Function global:Get-Volume {
    [CmdletBinding()] Param ([Parameter(ValueFromPipeline = $true)]$DiskImage, [String]$FilePath)
    Process {
        # Answer for a folder with the drive that Free names for it, by default one drive with plenty of room
        If ([String]::IsNullOrEmpty($FilePath) -eq $true) { return [PSCustomObject]@{ Path = $global:OZOTest.Volume } }
        # Record how many files the script had copied by now
        $global:OZOTest.CopiedBeforeSpace = @(Get-ChildItem -LiteralPath ($global:OZOTestRoot + "\windows\Temp") -Recurse -File -Force).Count
        $Kind = "work"
        If ($FilePath.Contains("\windows\Temp\") -eq $false) { $Kind = "output" }
        If ($global:OZOTest.Free.ContainsKey($Kind) -eq $false) { return [PSCustomObject]@{ Path = "C"; SizeRemaining = 1TB } }
        If ($null -eq $global:OZOTest.Free[$Kind]) { Write-Error -Message "OZO Test: not a local drive"; return }
        [PSCustomObject]@{ Path = $global:OZOTest.Free[$Kind][0]; SizeRemaining = $global:OZOTest.Free[$Kind][1] }
    }
}
# The Windows image commands: the image is a text file that shows what was done to it, and the mounted folder holds one marker file
Function global:Invoke-OZOTestDism {
    Param ([String]$Call, [String]$Detail = "")
    $global:OZOTest.Calls.Add(($Call + " " + $Detail).Trim())
    If ($global:OZOTest.Dism.Fail.ContainsKey($Call) -eq $true) { throw $global:OZOTest.Dism.Fail[$Call] }
}
Function global:Get-WindowsImage {
    [CmdletBinding()] Param ([String]$ImagePath, [Switch]$Mounted)
    If ($Mounted -eq $true) {
        If ($global:OZOTest.Dism.Fail.ContainsKey("list") -eq $true) { throw $global:OZOTest.Dism.Fail["list"] }
        If ($global:OZOTest.Dism.Mounted -ne "") { [PSCustomObject]@{ Path = $global:OZOTest.Dism.Mounted } }
        return
    }
    # Record how many files the script had copied by now
    $global:OZOTest.Dism.CopiedBefore = @(Get-ChildItem -LiteralPath ($global:OZOTestRoot + "\windows\Temp") -Recurse -File -Force).Count
    Invoke-OZOTestDism -Call "editions" -Detail $ImagePath
    For ($Index = 1; $Index -le $global:OZOTest.Dism.Images.Count; $Index++) { [PSCustomObject]@{ ImageIndex = [UInt32]$Index; ImageName = $global:OZOTest.Dism.Images[$Index - 1] } }
}
Function global:Mount-WindowsImage {
    [CmdletBinding()] Param ([String]$ImagePath, [UInt32]$Index, [String]$Path, [String]$ScratchDirectory)
    If ([System.IO.Directory]::Exists($ScratchDirectory) -eq $false) { throw "Test guard: no scratch folder" }
    If ((Get-Item -LiteralPath $ImagePath).IsReadOnly -eq $true) { throw "You do not have permissions to mount and modify this image." }
    # A mount that fails can still leave the folder mounted, as DISM can
    $global:OZOTest.Dism.Mounted = $Path
    $global:OZOTest.Dism.Image = $ImagePath
    [System.IO.File]::WriteAllText(($Path + "\mounted.txt"), "mounted")
    Invoke-OZOTestDism -Call "mount-image" -Detail $Index
}
Function global:Dismount-WindowsImage {
    [CmdletBinding()] Param ([String]$Path, [Switch]$Save, [Switch]$Discard, [String]$ScratchDirectory)
    If ($Path -ne $global:OZOTest.Dism.Mounted -Or $Save -eq $Discard) { throw "Test guard: wrong dismount" }
    If ($Save -eq $true) {
        Invoke-OZOTestDism -Call "save"
        [System.IO.File]::AppendAllText($global:OZOTest.Dism.Image, "+saved")
        If ($global:OZOTest.Dism.StaysMounted -eq $true) { return }
    } Else {
        If ($global:OZOTest.Dism.BadDiscards -gt 0) { $global:OZOTest.Dism.BadDiscards--; $global:OZOTest.Calls.Add("discard failed"); throw "The directory could not be completely unmounted.`r`nClose these files." }
        Invoke-OZOTestDism -Call "discard"
    }
    [System.IO.File]::Delete($Path + "\mounted.txt")
    $global:OZOTest.Dism.Mounted = ""
}
Function global:Export-WindowsImage {
    [CmdletBinding()] Param ([String]$SourceImagePath, [UInt32]$SourceIndex, [String]$DestinationImagePath, [String]$ScratchDirectory)
    If ([System.IO.Directory]::Exists($ScratchDirectory) -eq $false -Or $global:OZOTest.Dism.Mounted -ne "") { throw "Test guard: wrong export" }
    Invoke-OZOTestDism -Call "export" -Detail $SourceIndex
    [System.IO.File]::WriteAllText($DestinationImagePath, ([System.IO.File]::ReadAllText($SourceImagePath) + "+only" + $SourceIndex))
}
Function global:Add-WindowsDriver {
    [CmdletBinding()] Param ([String]$Path, [String]$Driver, [Switch]$Recurse, [Switch]$ForceUnsigned, [String]$ScratchDirectory)
    If ($Path -ne $global:OZOTest.Dism.Mounted -Or $Recurse -eq $false -Or $ForceUnsigned -eq $true) { throw "Test guard: wrong driver call" }
    If ($Driver.StartsWith($global:OZOTestRoot + "\windows\Temp\") -eq $false) { throw "Test guard: the drivers aren't in the work folder" }
    ForEach ($File in @(Get-ChildItem -LiteralPath $Driver -Recurse -File | Where-Object { $_.Extension -eq ".inf" } | Sort-Object -Property FullName)) {
        Invoke-OZOTestDism -Call "driver" -Detail $File.Name
        $global:OZOTest.Dism.Added += $File.Name
        [PSCustomObject]@{ Driver = "oem" + ($global:OZOTest.Dism.Added.Count - 1) + ".inf" }
    }
}
Function global:Get-WindowsDriver {
    [CmdletBinding()] Param ([String]$Path, [String]$ScratchDirectory)
    # The source's own driver isn't signed, which is none of the build's business
    [PSCustomObject]@{ Driver = "oem99.inf"; OriginalFileName = "C:\store\theirs.inf"; DriverSignature = "Unsigned" }
    For ($Index = 0; $Index -lt $global:OZOTest.Dism.Added.Count; $Index++) {
        $Name = $global:OZOTest.Dism.Added[$Index]
        $Signature = "Signed"
        If ($global:OZOTest.Dism.Unsigned -contains $Name) { $Signature = "Unsigned" }
        [PSCustomObject]@{ Driver = "oem" + $Index + ".inf"; OriginalFileName = "C:\store\" + $Name; DriverSignature = $Signature }
    }
}
Function global:Get-AppxProvisionedPackage {
    [CmdletBinding()] Param ([String]$Path, [String]$ScratchDirectory)
    Invoke-OZOTestDism -Call "packages"
    ForEach ($Name in $global:OZOTest.Dism.Packages) { [PSCustomObject]@{ DisplayName = $Name; PackageName = $Name + "_1.0_x64" } }
}
Function global:Remove-AppxProvisionedPackage {
    [CmdletBinding()] Param ([String]$Path, [String]$PackageName, [String]$ScratchDirectory)
    Invoke-OZOTestDism -Call "remove" -Detail $PackageName
}
Function global:Start-Sleep { [CmdletBinding()] Param ([Int32]$Seconds) $global:OZOTest.Calls.Add("sleep " + $Seconds) }
# The real permissions would lock an account that isn't elevated out of the work folder; record that they were asked for, and give this account full control
Function global:New-OZOAdminOnlyDirectorySecurity {
    $global:OZOTest.Calls.Add("admin-only")
    $Security = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
    $Security.SetAccessRuleProtection($true, $false)
    $Security.AddAccessRule((New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList ([Security.Principal.WindowsIdentity]::GetCurrent().User), "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow"))
    $Security
}
Function global:Invoke-OZOCapturedProcess {
    [CmdletBinding()] Param ([String]$FilePath, [String]$Arguments)
    $Name = Split-Path -Path $FilePath -Leaf
    # Run robocopy for real, only when both folders are in the test folder
    If ($Name -eq "Robocopy.exe") {
        If ($Arguments.StartsWith('"' + $global:OZOTestRoot + '\') -eq $false -Or $Arguments.Contains('" "' + $global:OZOTestRoot + '\') -eq $false) { throw ("Test guard: refused robocopy " + $Arguments) }
        $Real = & (Get-Module -Name OZO) { Param ($File, $Line) Invoke-OZOCapturedProcess -FilePath $File -Arguments $Line } $FilePath $Arguments
        If ($null -ne $global:OZOTest.OnCopy) { & $global:OZOTest.OnCopy $Arguments }
        return $Real
    }
    If ($Name -ne "oscdimg.exe") { throw ("Test guard: refused " + $FilePath) }
    $global:OZOTest.Calls.Add("oscdimg " + $Arguments)
    # Record the files that would go on the ISO, with their text, and write a stand-in for it
    $Quoted = @([Regex]::Matches($Arguments, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    $global:OZOTest.Media = @(Get-ChildItem -LiteralPath $Quoted[1] -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($Quoted[1].Length + 1) + "=" + [System.IO.File]::ReadAllText($_.FullName) } | Sort-Object)
    [System.IO.File]::WriteAllText($Quoted[2], "ISO")
    If ($null -ne $global:OZOTest.BeforeOscdimg) { & $global:OZOTest.BeforeOscdimg }
    [PSCustomObject]@{ ExitCode = $global:OZOTest.Oscdimg.ExitCode; StandardOutput = $global:OZOTest.Oscdimg.Output; StandardError = "10% complete`r100% complete"; TimedOut = $false }
}
# Write a copy of the script that runs unelevated, with the modules above, and takes the Windows and Program Files (x86) folders from the test folder
Function global:New-OZOTestCopy {
    [CmdletBinding()] Param ([String]$ScriptPath, [String]$Path)
    $Text = [System.IO.File]::ReadAllText($ScriptPath)
    ForEach ($Folder in @{ Windows = "windows"; ProgramFilesX86 = "x86" }.GetEnumerator()) {
        $Call = '[System.Environment]::GetFolderPath("' + $Folder.Key + '")'
        If ($Text.Contains($Call) -eq $false) { throw ("The script no longer calls " + $Call + "; update the test copy.") }
        $Text = $Text.Replace($Call, ('($global:OZOTestRoot + "\' + $Folder.Value + '")'))
    }
    [System.IO.File]::WriteAllText($Path, ($Text -replace '(?m)^#Requires .*$', ''))
}
# Create the fake Windows temporary folder and oscdimg.exe
$null = New-Item -ItemType Directory -Force -Path (Join-Path -Path $Root -ChildPath "windows\Temp"), (Join-Path -Path $Root -ChildPath "x86\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg")
[System.IO.File]::WriteAllText((Join-Path -Path $Root -ChildPath "x86\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe"), "not a program")
