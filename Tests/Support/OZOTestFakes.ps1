<#
    .SYNOPSIS
    Loads the modules and defines the fakes that the OZO-Customize-Windows-ISOs unit tests use.
    .DESCRIPTION
    Dot-source this script before the script under test runs, in a Pester BeforeAll block or in a child process. It imports OZOLogger, OZO and OZOFiles from the repositories cloned beside this one, and stops if one is older than the script's #Requires line asks for. It then defines global functions that answer in place of the commands that touch the computer: the disk-image commands, oscdimg (robocopy is the real one, on test folders) and OZOLogger. The fakes read and record in $global:OZOTest. New-OZOTestCopy writes the copy of the script that the tests run.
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
    $global:OZOTest = @{ Root = $global:OZOTestRoot; Attached = $false; Calls = [System.Collections.Generic.List[String]]::new(); Log = [System.Collections.Generic.List[String]]::new(); Volume = (Join-Path -Path $global:OZOTestRoot -ChildPath "volume"); Oscdimg = @{ ExitCode = 0; Output = "Done." }; MountError = ""; BeforeOscdimg = $null; Media = @(); OnCopy = $null }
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
Function global:Dismount-DiskImage { [CmdletBinding()] Param ([String]$ImagePath) $global:OZOTest.Calls.Add("dismount " + $ImagePath); $global:OZOTest.Attached = $false }
Function global:Get-Volume { [CmdletBinding()] Param ([Parameter(ValueFromPipeline = $true)]$DiskImage) Process { [PSCustomObject]@{ Path = $global:OZOTest.Volume } } }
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
