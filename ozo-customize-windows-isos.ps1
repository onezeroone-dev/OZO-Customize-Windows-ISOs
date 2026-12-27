#Requires -Version 5.1
#Requires -Modules @{ModuleName="OZO";ModuleVersion="1.11.0"},@{ModuleName="OZOLogger";ModuleVersion="1.2.1"},@{ModuleName="OZOFiles";ModuleVersion="1.4.0"}
#Requires -RunAsAdministrator

<#PSScriptInfo
    .VERSION 1.0.0
    .GUID 155bf4ca-0756-4e76-94fa-d8bd7b8d2e6e
    .AUTHOR Andy Lievertz <alievertz@onezeroone.dev>
    .COMPANYNAME One Zero One
    .COPYRIGHT Copyright (C) 2026 Andy Lievertz. Released under the GNU General Public License, version 3 only (GPL-3.0-only).
    .TAGS Windows ISO Unattend Autounattend Deployment ADK
    .LICENSEURI https://github.com/onezeroone-dev/OZO-Customize-Windows-ISOs/blob/main/LICENSE
    .PROJECTURI https://github.com/onezeroone-dev/OZO-Customize-Windows-ISOs
    .ICONURI
    .EXTERNALMODULEDEPENDENCIES
    .REQUIREDSCRIPTS
    .EXTERNALSCRIPTDEPENDENCIES
    .RELEASENOTES https://github.com/onezeroone-dev/OZO-Customize-Windows-ISOs/blob/main/CHANGELOG.md
#>

<#
    .SYNOPSIS
    Builds a customized Windows installer ISO from a source ISO and a build folder.
    .DESCRIPTION
    The ozo-customize-windows-isos script reads build.json in a build folder, checks the source ISO against the SHA-256 hash given there, and works on a copy of the source ISO's files: it adds the build's answer file and folders, keeps only the Windows edition that the build names, adds its drivers to that edition and removes its AppX packages. It then saves a new ISO for UEFI computers in the output folder. It never changes the source ISO or the build folder, never replaces an existing ISO, and never asks a question unless you use -Confirm. It returns the finished ISO as a file object, writes its messages through OZOLogger, and exits with 0 when the ISO was built, when -WhatIf found no problem or when you answered No to -Confirm, and with 1 otherwise. An ISO with an answer file can erase the disk of a computer that starts from it, without asking.
    .PARAMETER BuildPath
    Specifies the build folder, which holds build.json and the files it names. Required.
    .PARAMETER SourcePath
    Specifies the source Windows ISO. Required unless build.json has source.file; if both are given, this one is used. Its hash must match source.sha256 either way.
    .PARAMETER OutputPath
    Specifies the existing folder to save the ISO in, as <name>.iso, with the name from build.json. Required.
    .PARAMETER WhatIf
    Runs the checks, including the source ISO's hash, and shows the ISO that the script would build, without building it. Free space, and what the source ISO holds, such as its editions, are checked only when the ISO is built.
    .PARAMETER Confirm
    Prompts you for confirmation after the checks, before building the ISO.
    .EXAMPLE
    ozo-customize-windows-isos -BuildPath "C:\ISO Builds\Lab Client" -SourcePath "D:\ISO\windows.iso" -OutputPath "D:\ISO\Custom"
    Builds the ISO that C:\ISO Builds\Lab Client\build.json describes, and saves it in D:\ISO\Custom.
    .EXAMPLE
    ozo-customize-windows-isos -BuildPath "C:\ISO Builds\Lab Client" -OutputPath "D:\ISO\Custom" -WhatIf
    Checks a build whose build.json names its source ISO in source.file, without building anything.
    .INPUTS
    None. You can't pipe objects to this script.
    .OUTPUTS
    System.IO.FileInfo. The finished ISO, or nothing if none was built. The exit code is 0 or 1.
    .LINK
    https://github.com/onezeroone-dev/OZO-Customize-Windows-ISOs/blob/main/README.md
    .NOTES
    Run this script in an Administrator PowerShell session (Windows PowerShell 5.1 or PowerShell 7). It requires the Windows ADK Deployment Tools, in their default folder. While it works, it needs free space for a copy of the source ISO on the Windows drive, in a new folder in Windows\Temp that only administrators can open, and for the finished ISO in the output folder. Choosing an edition, adding drivers or removing AppX packages needs room for a second copy of install.wim in the work folder, and up to 2 GB more; the script checks the free space before it copies anything.

    Copyright (C) 2026 Andy Lievertz. SPDX-License-Identifier: GPL-3.0-only. This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, version 3 only. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See https://www.gnu.org/licenses/gpl-3.0.html for details.
#>

# Parameters; none is marked mandatory, because PowerShell would then prompt for a missing one
[CmdletBinding(SupportsShouldProcess = $true)] Param(
    [Parameter(Mandatory=$false,HelpMessage="Specifies the build folder, which holds build.json and the files it names.")][String]$BuildPath,
    [Parameter(Mandatory=$false,HelpMessage="Specifies the source Windows ISO.")][String]$SourcePath,
    [Parameter(Mandatory=$false,HelpMessage="Specifies the existing folder to save the ISO in.")][String]$OutputPath
)
Set-StrictMode -Version Latest

# CLASSES
# Main class; runs the whole process
Class Main {
    # PROPERTIES
    [PSCustomObject]     $ozoLogger = $null
    [System.IO.FileInfo] $ISO       = $null
    [Int32]              $ExitCode  = 1
    # METHODS: Constructor method
    Main([String]$BuildPath,[String]$SourcePath,[String]$OutputPath,[System.Management.Automation.PSCmdlet]$Cmdlet) {
        # Create a logger object and log a process start message
        $this.ozoLogger = (New-OZOLogger)
        $this.ozoLogger.Write("Process starting.","Information")
        # Read and check the build
        $Build = [OzoBuild]::new($BuildPath,$SourcePath,$OutputPath,$Cmdlet)
        # Try to verify the source ISO and build the custom ISO, and let go of the source ISO in Finally
        Try {
            # Determine if the checks passed; the hash takes a while, so it comes last
            If ($Build.Problems.Count -eq 0) {
                # Checks passed; verify the source ISO
                $this.ozoLogger.Write(("Checking the SHA-256 hash of " + $Build.SourceISO + "."),"Information")
                $Build.VerifySource()
            }
            # Iterate over the warnings and problems; log each one
            ForEach ($Warning in $Build.Warnings) { $this.ozoLogger.Write($Warning,"Warning") }
            ForEach ($Problem in $Build.Problems) { $this.ozoLogger.Write($Problem,"Error") }
            # Determine if there is a problem
            If ($Build.Problems.Count -gt 0) {
                # There is a problem; log that nothing was built
                $this.ozoLogger.Write("No ISO was built.","Error")
            # ElseIf determine if ShouldProcess confirms building the ISO
            } ElseIf ($Cmdlet.ShouldProcess($Build.OutputISO,"Build custom ISO") -eq $true) {
                # ShouldProcess confirms; build the ISO
                $this.BuildISO($Build)
            } Else {
                # ShouldProcess does not confirm, which isn't a failure; log it
                $this.ozoLogger.Write(($Build.OutputISO + " was not built, because -WhatIf was used or the confirmation was declined. Free space, and what the source ISO holds, such as its editions, are checked only when the ISO is built."),"Information")
                $this.ExitCode = 0
            }
        } Finally {
            $Build.CloseSource()
        }
        # Log a process complete message
        $this.ozoLogger.Write("Process complete.","Information")
    }
    # METHODS: BuildISO method
    Hidden [Void] BuildISO([OzoBuild]$Build) {
        $this.ozoLogger.Write(("Building " + $Build.OutputISO + "."),"Information")
        $NewISO = [OzoISO]::new($Build)
        # Iterate over the warnings and problems; log each one
        ForEach ($Warning in $NewISO.Warnings) { $this.ozoLogger.Write($Warning,"Warning") }
        ForEach ($Problem in $NewISO.Problems) { $this.ozoLogger.Write($Problem,"Error") }
        # Determine if the ISO was built
        If ($NewISO.Succeeded -eq $true) {
            # ISO was built; keep it for the pipeline
            $this.ISO = [System.IO.FileInfo]::new($Build.OutputISO)
            $this.ExitCode = 0
            $this.ozoLogger.Write(("Built " + $Build.OutputISO + "."),"Information")
        } Else {
            # ISO was not built; log it
            $this.ozoLogger.Write("No ISO was built.","Error")
        }
    }
}

# OzoPath class; checks of paths, links and permissions
Class OzoPath {
    # METHODS: Resolve static method
    static [String] Resolve([String]$Path,[System.Management.Automation.PSCmdlet]$Cmdlet) {
        # Return the full file system path, which needn't exist, from a path that can be relative to PowerShell's location or on a PowerShell drive; or an empty string if it isn't one
        Try {
            [System.Management.Automation.ProviderInfo] $Provider = $null
            [System.Management.Automation.PSDriveInfo] $Drive = $null
            [String] $FullPath = $Cmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path,[ref]$Provider,[ref]$Drive)
            # Determine if it is a file system path; return it without a trailing backslash, unless it is the root of a drive
            If ($Provider.Name -eq "FileSystem") {
                If ($FullPath.Length -gt 3) { return $FullPath.TrimEnd("\") }
                return $FullPath
            }
        } Catch {
            # Failure, as when the drive doesn't exist; it isn't a file system path
            $null = $_
        }
        return ""
    }
    # METHODS: TestEntry static method
    static [Boolean] TestEntry([String]$Path) {
        # Return whether a file, folder or link exists, reading its own attributes without following it
        Try {
            $null = [System.IO.File]::GetAttributes($Path)
            return $true
        } Catch [System.IO.FileNotFoundException],[System.IO.DirectoryNotFoundException] {
            # Entry doesn't exist; return false
            return $false
        }
    }
    # METHODS: FindLink static method
    static [String] FindLink([String]$Path,[Boolean]$Recurse) {
        # Return the first junction or symbolic link that is the item or, with Recurse, is inside it, or an empty string; the module function never enters a link, and throws if a folder can't be read
        [String] $Link = (Get-OZOReparsePoint -LiteralPath $Path -Recurse:$Recurse -ErrorAction Stop | Select-Object -First 1)
        # Determine if none was found; a [String] can hold $null, so return an empty string
        If ([String]::IsNullOrEmpty($Link) -eq $true) { return "" }
        return $Link
    }
    # METHODS: GetProblem static method
    static [String] GetProblem([String]$Path) {
        # Return what is wrong with a relative path from build.json, or an empty string
        If ([String]::IsNullOrWhiteSpace($Path) -eq $true) { return "is empty" }
        If ($Path.Contains("\") -eq $true) { return "must use / between folders, not \" }
        If ($Path.StartsWith("/") -eq $true -Or $Path -match '\A[A-Za-z]:') { return "must be relative, not a full path" }
        If ($Path -match '[<>:"|?*\x00-\x1f]') { return "holds a character that Windows doesn't allow in a file name" }
        # Iterate over the path's parts
        ForEach ($Part in $Path.Split([Char]"/")) {
            If ($Part -eq "") { return "has an empty part (a / at the end, or two together)" }
            If ($Part -eq "." -Or $Part -eq "..") { return "must not hold . or .. as a part" }
            If ($Part -match '[ .]\z') { return ("has a part that ends with a space or a dot ('" + $Part + "'), which Windows doesn't keep") }
            If ([OzoPath]::TestDeviceName($Part) -eq $true) { return ("holds '" + $Part + "', a name that Windows reserves for a device") }
        }
        return ""
    }
    # METHODS: TestDeviceName static method
    static [Boolean] TestDeviceName([String]$Name) {
        # Return whether Windows reserves the name for a device, with or without an extension
        return ($Name -match '\A(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])\s*(\.|\z)')
    }
    # METHODS: FindProblem static method
    static [String] FindProblem([String]$Folder,[String]$Path,[Boolean]$IsFolder) {
        # Return what is wrong with a file or folder that build.json names, or an empty string; go down one part at a time, so a link is found before anything follows it
        [String] $Current = $Folder
        [String[]] $Parts = $Path.Split([Char]"/")
        For ([Int32] $Index = 0; $Index -lt $Parts.Count; $Index++) {
            $Current = [System.IO.Path]::Combine($Current,$Parts[$Index])
            # Determine if this part is missing or a link
            If ([OzoPath]::TestEntry($Current) -eq $false) { return ("isn't in the build folder: " + $Current + " doesn't exist") }
            If ([OzoPath]::FindLink($Current,$false) -ne "") { return ("leads through a junction or symbolic link, " + $Current + "; use an ordinary file or folder") }
            # Determine if this part is a file where a folder belongs, or the other way around
            [Boolean] $NeedFolder = ($IsFolder -eq $true -Or $Index -lt ($Parts.Count - 1))
            If ([System.IO.Directory]::Exists($Current) -ne $NeedFolder) {
                If ($NeedFolder -eq $true) { return ("must be a folder, but " + $Current + " is a file") }
                return ("must be a file, but " + $Current + " is a folder")
            }
        }
        # Determine if a folder holds a link
        If ($IsFolder -eq $true) {
            [String] $Link = [OzoPath]::FindLink($Current,$true)
            If ($Link -ne "") { return ("holds a junction or symbolic link, " + $Link + "; use only ordinary files and folders") }
        }
        return ""
    }
    # METHODS: GetWriterWarnings static method
    static [String[]] GetWriterWarnings([String[]]$Paths,[String]$Risk) {
        # Return a warning for each path that an account other than administrators and the one running the script can change; an account already named for an earlier path isn't named again
        [String] $OperatorSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        [System.Collections.Generic.List[String]] $Seen = @()
        [System.Collections.Generic.List[String]] $Found = @()
        ForEach ($Path in $Paths) {
            Try {
                [Object[]] $Writers = @(Get-OZOAclWriter -LiteralPath $Path -ErrorAction Stop | Where-Object { $_.Sid -ne $OperatorSid -And $Seen.Contains($_.Sid) -eq $false })
                # Determine if there are any new ones
                If ($Writers.Count -gt 0) {
                    # There are; remember and name them
                    ForEach ($Writer in $Writers) { $Seen.Add($Writer.Sid) }
                    $Found.Add(($Path + " can be changed by " + (@($Writers | ForEach-Object { $_.Name }) -join ", ") + ", not only by administrators and the account running this script, so " + $Risk + ". The README says how to lock a folder down."))
                }
            } Catch {
                # Failure; say so, because an unknown answer isn't a safe one
                $Found.Add(("Couldn't check which accounts can change " + $Path + ": " + $_))
            }
        }
        return $Found.ToArray()
    }
}

# OzoBuild class; reads build.json and checks everything the build needs, without changing anything
Class OzoBuild {
    # PROPERTIES: Strings
    [String] $AnswerFile = ""
    [String] $BuildDir   = ""
    [String] $Name       = ""
    [String] $OscdimgExe = ""
    [String] $OutputDir  = ""
    [String] $OutputISO  = ""
    [String] $Sha256     = ""
    [String] $SourceFile = ""
    [String] $SourceISO  = ""
    # PROPERTIES: Objects; the edition is a name, an index (Int32) or $null
    [Object] $Edition = $null
    # PROPERTIES: Lists
    [System.Collections.Generic.List[PSCustomObject]] $Drivers = @()
    [System.Collections.Generic.List[PSCustomObject]] $Folders = @()
    [System.Collections.Generic.List[String]] $Problems = @()
    [System.Collections.Generic.List[String]] $RemoveAppx = @()
    [System.Collections.Generic.List[String]] $Warnings = @()
    # PROPERTIES: Streams
    Hidden [System.IO.Stream] $SourceStream = $null
    # METHODS: Constructor method
    OzoBuild([String]$BuildPath,[String]$SourcePath,[String]$OutputPath,[System.Management.Automation.PSCmdlet]$Cmdlet) {
        $this.BuildDir = $this.GetFolder("-BuildPath",$BuildPath,$Cmdlet)
        $this.OutputDir = $this.GetFolder("-OutputPath",$OutputPath,$Cmdlet)
        # Determine if the build folder can be used; read its build.json
        If ($this.BuildDir -ne "") { $this.ReadBuild() }
        # Determine if the output folder can be used and the name is known; check that the ISO doesn't exist
        If ($this.OutputDir -ne "" -And $this.Name -ne "") {
            $this.OutputISO = [System.IO.Path]::Combine($this.OutputDir,($this.Name + ".iso"))
            If ([OzoPath]::TestEntry($this.OutputISO) -eq $true) { $this.Problems.Add(($this.OutputISO + " already exists, and this script never replaces an ISO. Move or delete it, or change name in build.json.")) }
        }
        $this.SetSource($SourcePath,$Cmdlet)
        # Determine if oscdimg.exe is missing; its folder comes from Windows, not from an environment variable, which another program can change
        $this.OscdimgExe = [System.IO.Path]::Combine([System.Environment]::GetFolderPath("ProgramFilesX86"),"Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe")
        If ([System.IO.File]::Exists($this.OscdimgExe) -eq $false) { $this.Problems.Add(($this.OscdimgExe + " not found. Install the Deployment Tools of the Windows ADK: https://learn.microsoft.com/windows-hardware/get-started/adk-install")) }
        # Determine if everything is in order so far; warn about the accounts that can change what the build uses
        If ($this.Problems.Count -eq 0) { $this.CheckWriters() }
    }
    # METHODS: GetFolder method
    Hidden [String] GetFolder([String]$Parameter,[String]$Path,[System.Management.Automation.PSCmdlet]$Cmdlet) {
        # Return the full path of a folder given as a parameter, or record what is wrong with it and return an empty string
        If ([String]::IsNullOrWhiteSpace($Path) -eq $true) {
            $this.Problems.Add(($Parameter + " is required."))
            return ""
        }
        [String] $FullPath = [OzoPath]::Resolve($Path,$Cmdlet)
        # Determine if it isn't an existing, ordinary folder
        If ($FullPath -eq "" -Or [System.IO.Directory]::Exists($FullPath) -eq $false) {
            $this.Problems.Add(($Parameter + ": the folder '" + $Path + "' doesn't exist."))
            return ""
        }
        Try {
            If ([OzoPath]::FindLink($FullPath,$false) -ne "") {
                $this.Problems.Add(($Parameter + ": " + $FullPath + " is a junction or symbolic link. Give the folder it leads to."))
                return ""
            }
        } Catch {
            # Failure; record it
            $this.Problems.Add(($Parameter + ": couldn't check " + $FullPath + ": " + $_))
            return ""
        }
        return $FullPath
    }
    # METHODS: SetSource method
    Hidden [Void] SetSource([String]$SourcePath,[System.Management.Automation.PSCmdlet]$Cmdlet) {
        # Determine if the source ISO was given on the command line, which wins over build.json
        If ([String]::IsNullOrWhiteSpace($SourcePath) -eq $false) {
            [String] $FullPath = [OzoPath]::Resolve($SourcePath,$Cmdlet)
            # Determine if it isn't an existing file
            If ($FullPath -eq "" -Or [System.IO.File]::Exists($FullPath) -eq $false) {
                $this.Problems.Add(("-SourcePath: the file '" + $SourcePath + "' doesn't exist."))
                return
            }
            $this.SourceISO = $FullPath
        # ElseIf determine if build.json names it
        } ElseIf ($this.SourceFile -ne "") {
            $this.SourceISO = $this.SourceFile
        # ElseIf determine if nothing else is wrong; a problem in build.json could be why there is none
        } ElseIf ($this.Problems.Count -eq 0) {
            $this.Problems.Add("No source ISO was given. Use -SourcePath, or add source.file to build.json.")
        }
        # Determine if there is a source ISO that Windows can't mount, because it mounts by extension
        If ($this.SourceISO -ne "" -And [System.IO.Path]::GetExtension($this.SourceISO) -ne ".iso") { $this.Problems.Add(("The source ISO's file name must end in .iso: " + $this.SourceISO)) }
    }
    # METHODS: CheckWriters method
    Hidden [Void] CheckWriters() {
        [System.Collections.Generic.List[String]] $Paths = @()
        $Paths.Add($this.BuildDir)
        $Paths.Add([System.IO.Path]::Combine($this.BuildDir,"build.json"))
        # Iterate over the files and folders that build.json names; add the folders on the way to each, and everything inside a folder
        ForEach ($Item in (@($this.AnswerFile) + @($this.Folders | ForEach-Object { $_.Path }) + @($this.Drivers | ForEach-Object { $_.Path }) | Where-Object { $_ -ne "" })) {
            [String] $Current = $this.BuildDir
            ForEach ($Part in $Item.Substring($this.BuildDir.TrimEnd("\").Length + 1).Split([Char]"\")) {
                $Current = [System.IO.Path]::Combine($Current,$Part)
                $Paths.Add($Current)
            }
            If ([System.IO.Directory]::Exists($Item) -eq $true) { $Paths.AddRange([System.IO.Directory]::GetFileSystemEntries($Item,"*",[System.IO.SearchOption]::AllDirectories)) }
        }
        $this.Warnings.AddRange([OzoPath]::GetWriterWarnings($Paths.ToArray(),"another account could change what goes into the ISO"))
        $this.Warnings.AddRange([OzoPath]::GetWriterWarnings(@($this.SourceISO),"another account could replace the source ISO, whose hash is checked at every build"))
        $this.Warnings.AddRange([OzoPath]::GetWriterWarnings(@($this.OutputDir),"another account could change or replace the finished ISO"))
    }
    # METHODS: VerifySource method
    [Void] VerifySource() {
        # Try to open the source ISO and hash it; keep it open until the build is done, so nothing can change or replace it after the check
        Try {
            $this.SourceStream = [System.IO.File]::Open($this.SourceISO,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Read,[System.IO.FileShare]::Read)
            [String] $Actual = (Get-FileHash -InputStream $this.SourceStream -Algorithm SHA256 -ErrorAction Stop).Hash
            # Determine if the hash differs; -ne ignores case
            If ($Actual -ne $this.Sha256) { $this.Problems.Add(($this.SourceISO + " isn't the ISO that build.json asks for, or is incomplete. source.sha256 is " + $this.Sha256.ToLowerInvariant() + ", but the file's is " + $Actual.ToLowerInvariant() + ".")) }
        } Catch {
            # Failure; record it
            $this.Problems.Add(("Couldn't read " + $this.SourceISO + ": " + $_))
        }
    }
    # METHODS: CloseSource method
    [Void] CloseSource() {
        # Determine if the source ISO is open
        If ($null -ne $this.SourceStream) { $this.SourceStream.Dispose() }
        $this.SourceStream = $null
    }
    # METHODS: ReadBuild method
    Hidden [Void] ReadBuild() {
        [String] $File = [System.IO.Path]::Combine($this.BuildDir,"build.json")
        [String] $Problem = ""
        [String] $Text = ""
        $Json = $null
        # Try to read the file; ReadAllText reads UTF-8 with or without a byte order mark in both editions
        Try {
            $Problem = [OzoPath]::FindProblem($this.BuildDir,"build.json",$false)
            If ($Problem -ne "") {
                $this.Problems.Add(("build.json " + $Problem + "."))
                return
            }
            $Text = [System.IO.File]::ReadAllText($File)
            $Json = (ConvertFrom-Json -InputObject $Text -ErrorAction Stop)
        } Catch {
            # Failure; record only the start of the reason, because Windows PowerShell 5.1 adds the whole file to it
            [String] $Reason = ([String]$_.Exception.Message -split "[\r\n]")[0]
            If ($Reason.Length -gt 300) { $Reason = $Reason.Substring(0,300) + "..." }
            $this.Problems.Add(($File + " can't be read as JSON: " + $Reason))
            return
        }
        # Determine if it isn't an object; an empty file gives $null without an error, and a list of one object arrives as that object
        If ($Json -isnot [System.Management.Automation.PSCustomObject] -Or $Text.TrimStart().StartsWith("[") -eq $true) {
            $this.Problems.Add(($File + " must hold one JSON object, { ... }."))
            return
        }
        # Determine if this is a build for the Linux tool; say only that
        If ($this.Has($Json,"kind") -eq $true -And $Json.kind -is [String] -And $Json.kind -ceq "linux") {
            $this.Problems.Add("build.json: kind is linux. This script builds Windows ISOs; use OZO Customize Linux ISOs for this build.")
            return
        }
        $this.CheckKeys($Json,"",@("schemaVersion","kind","name","source","windows"),@("schemaVersion","kind","name","source","windows"))
        # Determine if each shared key that is there has a valid value; ConvertFrom-Json gives an Int32 on 5.1 and an Int64 on 7
        If ($this.Has($Json,"schemaVersion") -eq $true -And (($Json.schemaVersion -isnot [Int32] -And $Json.schemaVersion -isnot [Int64]) -Or $Json.schemaVersion -ne 1)) { $this.Problems.Add("build.json: schemaVersion must be the number 1.") }
        If ($this.Has($Json,"kind") -eq $true -And ($Json.kind -isnot [String] -Or $Json.kind -cne "windows")) { $this.Problems.Add("build.json: kind must be ""windows"".") }
        If ($this.Has($Json,"name") -eq $true) {
            If ($Json.name -isnot [String] -Or $Json.name -cnotmatch '\A[a-z0-9][a-z0-9._-]{0,63}\z') {
                $this.Problems.Add("build.json: name must be 1 to 64 lower-case letters, digits, dots, underscores or hyphens, starting with a letter or digit.")
            } ElseIf ([OzoPath]::TestDeviceName($Json.name) -eq $true) {
                $this.Problems.Add(("build.json: name is '" + $Json.name + "', which Windows reserves for a device."))
            } Else {
                $this.Name = $Json.name
            }
        }
        If ($this.HasObject($Json,"source","source") -eq $true) { $this.ReadSource($Json.source) }
        If ($this.HasObject($Json,"windows","windows") -eq $true) { $this.ReadWindows($Json.windows) }
    }
    # METHODS: ReadSource method
    Hidden [Void] ReadSource([Object]$Source) {
        $this.CheckKeys($Source,"source.",@("verify","sha256","file"),@("verify","sha256"))
        If ($this.Has($Source,"verify") -eq $true -And ($Source.verify -isnot [String] -Or $Source.verify -cne "sha256")) { $this.Problems.Add("build.json: source.verify must be ""sha256"" in a Windows build.") }
        If ($this.Has($Source,"sha256") -eq $true) {
            If ($Source.sha256 -isnot [String] -Or $Source.sha256 -notmatch '\A[0-9a-fA-F]{64}\z') {
                $this.Problems.Add("build.json: source.sha256 must be a string of 64 hexadecimal digits.")
            } Else {
                $this.Sha256 = $Source.sha256
            }
        }
        If ($this.Has($Source,"file") -eq $true) { $this.SourceFile = $this.GetPath($Source.file,"source.file",$false) }
    }
    # METHODS: ReadWindows method
    Hidden [Void] ReadWindows([Object]$Windows) {
        $this.CheckKeys($Windows,"windows.",@("media","image"),@())
        # Determine if there is an image part
        If ($this.HasObject($Windows,"image","windows.image") -eq $true) { $this.ReadImage($Windows.image) }
        # Determine if there is a media part
        If ($this.HasObject($Windows,"media","windows.media") -eq $true) {
            $Media = $Windows.media
            $this.CheckKeys($Media,"windows.media.",@("answerFile","folders"),@())
            If ($this.Has($Media,"answerFile") -eq $true) { $this.AnswerFile = $this.GetPath($Media.answerFile,"windows.media.answerFile",$false) }
            If ($this.Has($Media,"folders") -eq $true) { $this.ReadFolders($Media.folders) }
            # Determine if there is an answer file; the warning below is for a build without one
            If ($this.Has($Media,"answerFile") -eq $true) { return }
        }
        $this.Warnings.Add("build.json has no windows.media.answerFile, so the ISO will install interactively, unless the source ISO or one of the build's folders holds an autounattend.xml.")
    }
    # METHODS: ReadImage method
    Hidden [Void] ReadImage([Object]$Image) {
        $this.CheckKeys($Image,"windows.image.",@("edition","drivers","removeAppx"),@())
        # Determine if there is an edition; a string is always a name, and only a number is an index
        If ($this.Has($Image,"edition") -eq $true) {
            If ($Image.edition -is [String] -And [String]::IsNullOrWhiteSpace($Image.edition) -eq $false) {
                $this.Edition = $Image.edition
            } ElseIf (($Image.edition -is [Int32] -Or $Image.edition -is [Int64]) -And $Image.edition -ge 1 -And $Image.edition -le [Int32]::MaxValue) {
                $this.Edition = [Int32]$Image.edition
            } Else {
                $this.Problems.Add("build.json: windows.image.edition must be the edition's name, such as ""Windows 11 Pro"", or its index, a whole number from 1.")
            }
        }
        # Determine if there are driver folders
        If ($this.Has($Image,"drivers") -eq $true) {
            If ($Image.drivers -isnot [Array]) {
                $this.Problems.Add("build.json: windows.image.drivers must be a list, [ ... ].")
            } Else {
                For ([Int32] $Index = 0; $Index -lt $Image.drivers.Count; $Index++) {
                    [String] $Key = "windows.image.drivers[" + $Index + "]"
                    [String] $Path = $this.GetPath($Image.drivers[$Index],$Key,$true)
                    If ($Path -eq "") { continue }
                    # Determine if the folder holds a driver; compare the extension, because the pattern *.inf also finds longer ones
                    If (@([System.IO.Directory]::GetFiles($Path,"*",[System.IO.SearchOption]::AllDirectories) | Where-Object { [System.IO.Path]::GetExtension($_) -eq ".inf" }).Count -eq 0) {
                        $this.Problems.Add(("build.json: " + $Key + " has no .inf file in it or its subfolders, so it holds no driver that can be added: " + $Path + ". Extract the driver first if it is an .exe, .msi or .cab file."))
                        continue
                    }
                    $this.Drivers.Add([PSCustomObject]@{ Path = $Path; Key = $Key })
                }
            }
        }
        # Determine if there are AppX packages to remove
        If ($this.Has($Image,"removeAppx") -eq $true) {
            If ($Image.removeAppx -isnot [Array] -Or @($Image.removeAppx | Where-Object { $_ -isnot [String] -Or [String]::IsNullOrWhiteSpace($_) -eq $true }).Count -gt 0) {
                $this.Problems.Add("build.json: windows.image.removeAppx must be a list of package names, such as [ ""Microsoft.BingNews"" ].")
            } Else {
                $this.RemoveAppx.AddRange([String[]]@($Image.removeAppx))
            }
        }
    }
    # METHODS: ServicesImage method
    [Boolean] ServicesImage() {
        # Return whether the build changes what is inside a Windows image, so it has to be mounted
        return ($this.Drivers.Count -gt 0 -Or $this.RemoveAppx.Count -gt 0)
    }
    # METHODS: ReadFolders method
    Hidden [Void] ReadFolders([Object]$List) {
        # Determine if it isn't a list
        If ($List -isnot [Array]) {
            $this.Problems.Add("build.json: windows.media.folders must be a list, [ ... ].")
            return
        }
        # Iterate over the folders
        For ([Int32] $Index = 0; $Index -lt $List.Count; $Index++) {
            [String] $Key = "windows.media.folders[" + $Index + "]"
            $Folder = $List[$Index]
            If ($Folder -isnot [System.Management.Automation.PSCustomObject]) {
                $this.Problems.Add(("build.json: " + $Key + " must be an object, { ... }."))
                continue
            }
            $this.CheckKeys($Folder,($Key + "."),@("path","target"),@("path","target"))
            [String] $Path = ""
            [String] $Target = ""
            If ($this.Has($Folder,"path") -eq $true) { $Path = $this.GetPath($Folder.path,($Key + ".path"),$true) }
            If ($this.Has($Folder,"target") -eq $true) {
                # Determine if the target is a path on the ISO; / alone is its root
                If ($Folder.target -isnot [String] -Or $Folder.target.StartsWith("/") -eq $false) {
                    $this.Problems.Add(("build.json: " + $Key + ".target must be a string that starts with /, such as ""/My Files"", or / for the ISO's root."))
                } ElseIf ($Folder.target -cne "/") {
                    $Target = $Folder.target.Substring(1)
                    [String] $Problem = [OzoPath]::GetProblem($Target)
                    If ($Problem -ne "") { $this.Problems.Add(("build.json: " + $Key + ".target " + $Problem + ".")) }
                }
            }
            # Determine if the folder can be used; keep it
            If ($Path -ne "") { $this.Folders.Add([PSCustomObject]@{ Path = $Path; Target = $Target.Replace("/","\"); Key = $Key }) }
        }
    }
    # METHODS: Has method
    Hidden [Boolean] Has([Object]$Object,[String]$Key) {
        # Return whether the object has exactly this key; PowerShell's own property lookup ignores case
        return ([Array]::IndexOf([String[]]@($Object.PSObject.Properties | ForEach-Object { $_.Name }),$Key) -ge 0)
    }
    # METHODS: HasObject method
    Hidden [Boolean] HasObject([Object]$Object,[String]$Key,[String]$FullKey) {
        # Return whether the key is there and holds an object, and record it if it holds something else
        If ($this.Has($Object,$Key) -eq $false) { return $false }
        If ($Object.$Key -is [System.Management.Automation.PSCustomObject]) { return $true }
        $this.Problems.Add(("build.json: " + $FullKey + " must be an object, { ... }."))
        return $false
    }
    # METHODS: CheckKeys method
    Hidden [Void] CheckKeys([Object]$Object,[String]$Prefix,[String[]]$Known,[String[]]$Required) {
        # Record unknown and missing keys; a key that differs from a known one only in case is reported once, with the right one
        [System.Collections.Generic.List[String]] $Suggested = @()
        ForEach ($Name in [String[]]@($Object.PSObject.Properties | ForEach-Object { $_.Name })) {
            # Determine if the key is known, compared exactly
            If ([Array]::IndexOf($Known,$Name) -ge 0) { continue }
            [String] $Hint = ""
            ForEach ($Key in $Known) { If ([String]::Equals($Key,$Name,[System.StringComparison]::OrdinalIgnoreCase) -eq $true) { $Hint = $Key } }
            If ($Hint -ne "") {
                $Suggested.Add($Hint)
                $this.Problems.Add(("build.json: unknown key " + $Prefix + $Name + "; did you mean " + $Prefix + $Hint + "?"))
            } ElseIf (($Prefix + $Name) -ceq "linux" -Or ($Prefix + $Name) -ceq "source.release") {
                $this.Problems.Add(("build.json: " + $Prefix + $Name + " is only for Linux builds. Remove it."))
            } Else {
                $this.Problems.Add(("build.json: unknown key " + $Prefix + $Name + ". The keys here are: " + ($Known -join ", ") + "."))
            }
        }
        ForEach ($Key in $Required) {
            If ($this.Has($Object,$Key) -eq $false -And $Suggested.Contains($Key) -eq $false) { $this.Problems.Add(("build.json: " + $Prefix + $Key + " is missing.")) }
        }
    }
    # METHODS: GetPath method
    Hidden [String] GetPath([Object]$Value,[String]$Key,[Boolean]$IsFolder) {
        # Return the full path of a file or folder in the build folder, or record what is wrong with it and return an empty string
        If ($Value -isnot [String]) {
            $this.Problems.Add(("build.json: " + $Key + " must be a string."))
            return ""
        }
        [String] $Problem = [OzoPath]::GetProblem($Value)
        Try {
            If ($Problem -eq "") { $Problem = [OzoPath]::FindProblem($this.BuildDir,$Value,$IsFolder) }
        } Catch {
            # Failure; record it
            $Problem = ("couldn't be checked: " + $_)
        }
        If ($Problem -ne "") {
            $this.Problems.Add(("build.json: " + $Key + " " + $Problem + "."))
            return ""
        }
        return [System.IO.Path]::Combine($this.BuildDir,$Value.Replace("/","\"))
    }
}

# OzoISO class; builds one ISO from a build that passed its checks
Class OzoISO {
    # PROPERTIES: Booleans; ImageMounted is true from just before the Windows image is mounted until Windows says that it isn't
    [Boolean] $ImageMounted = $false
    [Boolean] $Mounted      = $false
    [Boolean] $Succeeded    = $false
    # PROPERTIES: Constants; the room that a mounted Windows image and its changes take, measured at about 1 GB, with some to spare
    static [Int64] $MountSpace = 2GB
    # PROPERTIES: Numbers; ImageIndex stays 0 when the build doesn't change install.wim
    [Int32] $ImageCount = 0
    [Int32] $ImageIndex = 0
    # PROPERTIES: Strings
    [String] $MountDir   = ""
    [String] $PartialISO = ""
    [String] $WorkDir    = ""
    # PROPERTIES: Lists
    [System.Collections.Generic.List[String]] $Problems = @()
    [System.Collections.Generic.List[String]] $Warnings = @()
    # METHODS: Constructor method
    OzoISO([OzoBuild]$Build) {
        # Turn off confirmation prompts for everything this constructor calls, clean-up included; Main has already asked, and a No to a later prompt would skip that step without an error
        $ConfirmPreference = "None"
        # Set the work folder and the unfinished ISO, with a random part, so two builds never share them and no other account can guess them
        [String] $TempDir = [System.IO.Path]::Combine([System.Environment]::GetFolderPath("Windows"),"Temp")
        [String] $Random = [Guid]::NewGuid().ToString("N")
        [String] $NewWorkDir = [System.IO.Path]::Combine($TempDir,("ozo-customize-windows-isos." + $Random))
        [String] $MediaDir = [System.IO.Path]::Combine($NewWorkDir,"media")
        [String] $FilesDir = [System.IO.Path]::Combine($NewWorkDir,"files")
        $this.PartialISO = [System.IO.Path]::Combine($Build.OutputDir,($Build.Name + "." + $Random + ".partial.iso"))
        $this.WarnLeftovers($TempDir)
        # Try each step in turn, and clean up in Finally, so a failure or Ctrl+C at any step leaves nothing mounted and no copy behind; each step records its own failure
        Try {
            If (
                $this.CreateWorkDir($NewWorkDir,$MediaDir,$FilesDir) -eq $true -And
                $this.CopySource($Build,$MediaDir) -eq $true -And
                $this.DismountSource($Build.SourceISO) -eq $true -And
                $this.AddFiles($Build,$MediaDir,$FilesDir) -eq $true -And
                $this.ChangeImage($Build,$MediaDir,$FilesDir) -eq $true -And
                $this.CreateISO($Build,$MediaDir) -eq $true -And
                $this.PublishISO($Build.OutputISO) -eq $true
            ) { $this.Succeeded = $true }
        } Finally {
            $null = $this.DismountImage()
            $null = $this.DismountSource($Build.SourceISO)
            $this.CleanUp()
        }
    }
    # METHODS: GetReason static method
    static [String] GetReason([PSCustomObject]$Result) {
        # Return the last lines that a program wrote, without its progress, as its own reason for a failure
        [String[]] $Lines = @(($Result.StandardOutput + "`n" + $Result.StandardError) -split "[\r\n]+" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" -And $_ -notmatch '\d+% complete' } | Select-Object -Last 4)
        If ($Lines.Count -eq 0) { return "it gave no reason" }
        return ($Lines -join " ")
    }
    # METHODS: WarnLeftovers method
    Hidden [Void] WarnLeftovers([String]$TempDir) {
        # Warn about work folders that a build stopped by a power cut or a closed window left; another build could still be using one, so never delete them. Every account can create folders here, so name only those with a name that this script gives, and never repeat any other name
        Try {
            ForEach ($Folder in @([System.IO.Directory]::GetDirectories($TempDir,"ozo-customize-windows-isos.*") | Where-Object { [System.IO.Path]::GetFileName($_) -cmatch '\Aozo-customize-windows-isos\.[0-9a-f]{32}\z' })) { $this.Warnings.Add(("Found the work folder " + $Folder + ", which belongs to another build that is running or was interrupted. If no other build is running, " + [OzoISO]::GetDismountAdvice([System.IO.Path]::Combine($Folder,"mount")) + "delete it.")) }
        } Catch {
            # Failure; the work folder can't be created either, and that failure is recorded
            $null = $_
        }
    }
    # METHODS: GetDismountAdvice static method
    static [String] GetDismountAdvice([String]$Folder) {
        # Return what to run before a work folder is deleted, or an empty string if no Windows image was ever mounted in it
        If ([System.IO.Directory]::Exists($Folder) -eq $false) { return "" }
        return ("run Dismount-WindowsImage -Path '" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Folder) + "' -Discard if Get-WindowsImage -Mounted lists that folder, and only then ")
    }
    # METHODS: CreateWorkDir method
    Hidden [Boolean] CreateWorkDir([String]$NewWorkDir,[String]$MediaDir,[String]$FilesDir) {
        Try {
            # Create the work folder with its admin-only permissions, owned by Administrators, in one step, so it is never open to other accounts; the module function throws if anything is already there or a folder above it is a link
            $null = New-OZODirectoryWithSecurity -LiteralPath $NewWorkDir -Security (New-OZOAdminOnlyDirectorySecurity) -WhatIf:$false -Confirm:$false -ErrorAction Stop
            $this.WorkDir = $NewWorkDir
            $null = [System.IO.Directory]::CreateDirectory($MediaDir)
            $null = [System.IO.Directory]::CreateDirectory($FilesDir)
            return $true
        } Catch {
            # Failure; record it
            $this.Problems.Add(("Couldn't create the work folder " + $NewWorkDir + ": " + $_))
            return $false
        }
    }
    # METHODS: CopySource method
    Hidden [Boolean] CopySource([OzoBuild]$Build,[String]$MediaDir) {
        [String] $SourceISO = $Build.SourceISO
        # Try to mount the source ISO without a drive letter, and copy its files from the volume's own path
        Try {
            # Determine if it isn't mounted yet; if it is, someone else mounted it, so use it and leave it mounted
            If ((Get-DiskImage -ImagePath $SourceISO -ErrorAction Stop).Attached -eq $false) {
                $null = Mount-DiskImage -ImagePath $SourceISO -NoDriveLetter -ErrorAction Stop
                $this.Mounted = $true
            }
            [String] $Volume = (Get-DiskImage -ImagePath $SourceISO -ErrorAction Stop | Get-Volume -ErrorAction Stop).Path
            [String[]] $Items = @(Get-ChildItem -LiteralPath $Volume -Force -ErrorAction Stop | ForEach-Object { $_.FullName })
            If ($Items.Count -eq 0) { throw "the ISO holds no files" }
            # Determine if the image or the free space doesn't suit the build; each check records its own problem, before the long copy
            If ($this.CheckImage($Build,$Volume) -eq $false -Or $this.CheckSpace($Build,$Volume) -eq $false) { return $false }
            Copy-Item -Force -Recurse -LiteralPath $Items -Destination $MediaDir -ErrorAction Stop
        } Catch {
            # Failure; record it
            $this.Problems.Add(("Couldn't copy the files of the source ISO " + $SourceISO + ": " + $_))
            return $false
        }
        # Determine if the UEFI boot file is missing
        If ([System.IO.File]::Exists([System.IO.Path]::Combine($MediaDir,"efi\microsoft\boot\efisys.bin")) -eq $false) {
            $this.Problems.Add(($SourceISO + " doesn't look like a Windows installer ISO for UEFI computers: it has no efi\microsoft\boot\efisys.bin."))
            return $false
        }
        return $true
    }
    # METHODS: CheckImage method
    Hidden [Boolean] CheckImage([OzoBuild]$Build,[String]$Volume) {
        # Determine if the build asks for nothing that concerns install.wim; leave the file alone
        If ($null -eq $Build.Edition -And $Build.ServicesImage() -eq $false) { return $true }
        # Determine if the source ISO has no install.wim; an .esd file can't be mounted, and .swm files are one image in several parts
        [String] $Sources = [System.IO.Path]::Combine($Volume,"sources")
        [String[]] $Names = @(Get-ChildItem -LiteralPath $Volume -Force -ErrorAction Stop | Where-Object { $_.Name -eq "sources" } | ForEach-Object { Get-ChildItem -LiteralPath $Sources -Force -ErrorAction Stop } | Where-Object { $_.Name -match '\Ainstall[0-9]*\.(wim|esd|swm)\z' } | ForEach-Object { $_.Name })
        If (@($Names | Where-Object { $_ -eq "install.wim" }).Count -eq 0) {
            [String] $Has = "no Windows image that this script knows"
            If ($Names.Count -gt 0) { $Has = "sources\" + ($Names -join ", sources\") + ", which this script can't change" }
            $this.Problems.Add(("The source ISO has no sources\install.wim, which windows.image needs; it has " + $Has + ". Use an ISO with an install.wim, such as Microsoft's own ISO download (the Media Creation Tool makes an install.esd), or remove windows.image from build.json."))
            return $false
        }
        # Get the editions, and the one that the build asks for; -eq ignores case
        [Object[]] $Images = @(Get-WindowsImage -ImagePath ([System.IO.Path]::Combine($Sources,"install.wim")) -ErrorAction Stop)
        [String] $List = (@($Images | ForEach-Object { [String]$_.ImageIndex + " = " + $_.ImageName }) -join ", ")
        [Object[]] $Found = $Images
        If ($Build.Edition -is [String]) {
            $Found = @($Images | Where-Object { $_.ImageName -eq $Build.Edition })
        } ElseIf ($null -ne $Build.Edition) {
            $Found = @($Images | Where-Object { $_.ImageIndex -eq $Build.Edition })
        }
        # Determine if there isn't exactly one
        If ($Found.Count -ne 1) {
            [String] $Problem = ("build.json: the source ISO has no edition " + $Build.Edition + ", which windows.image.edition asks for.")
            If ($null -eq $Build.Edition) {
                $Problem = "build.json: windows.image has drivers or removeAppx, but no edition, and the source ISO has several. Add windows.image.edition, which also removes the other editions from the ISO."
            } ElseIf ($Found.Count -gt 1) {
                $Problem = ("build.json: the source ISO has more than one edition named " + $Build.Edition + ". Give the index of the right one as windows.image.edition.")
            }
            $this.Problems.Add(($Problem + " The source ISO has: " + $List + "."))
            return $false
        }
        $this.ImageCount = $Images.Count
        $this.ImageIndex = $Found[0].ImageIndex
        return $true
    }
    # METHODS: CheckSpace method
    Hidden [Boolean] CheckSpace([OzoBuild]$Build,[String]$Volume) {
        # Add up what the build writes in the work folder and in the output folder; the build's own folders are copied to the work folder first
        [Int64] $Source = [System.IO.FileInfo]::new($Build.SourceISO).Length
        [Int64] $Own = 0
        ForEach ($Folder in (@($Build.Folders) + @($Build.Drivers) | Where-Object { $null -ne $_ })) {
            ForEach ($File in [System.IO.DirectoryInfo]::new($Folder.Path).GetFiles("*",[System.IO.SearchOption]::AllDirectories)) { $Own += $File.Length }
        }
        [Int64] $WorkNeed = $Source + $Own
        [Int64] $OutputNeed = $Source + $Own
        # Determine if install.wim is written a second time, and if an image is mounted, whose changed files are kept beside it until it is saved
        If ($this.ImageIndex -gt 0 -And ($Build.ServicesImage() -eq $true -Or $this.ImageCount -gt 1)) {
            $WorkNeed += (Get-Item -LiteralPath ([System.IO.Path]::Combine($Volume,"sources\install.wim")) -Force -ErrorAction Stop).Length
            If ($Build.ServicesImage() -eq $true) { $WorkNeed += [OzoISO]::MountSpace }
        }
        # Get the drives; one that Windows can't measure, such as a network share, isn't checked, and fails with its own error if it fills up
        $WorkDrive = Get-Volume -FilePath $this.WorkDir -ErrorAction SilentlyContinue
        $OutputDrive = Get-Volume -FilePath $Build.OutputDir -ErrorAction SilentlyContinue
        # Determine if both folders are on one drive, which then needs room for both
        If ($null -ne $WorkDrive -And $null -ne $OutputDrive -And $WorkDrive.Path -eq $OutputDrive.Path) {
            $WorkNeed += $OutputNeed
            $OutputDrive = $null
        }
        [Boolean] $Enough = $true
        ForEach ($Check in @(
            [PSCustomObject]@{ Drive = $WorkDrive; Need = $WorkNeed; Folder = $this.WorkDir }
            [PSCustomObject]@{ Drive = $OutputDrive; Need = $OutputNeed; Folder = $Build.OutputDir }
        )) {
            If ($null -eq $Check.Drive -Or $Check.Drive.SizeRemaining -ge $Check.Need) { continue }
            $this.Problems.Add(("Not enough free space on the drive that holds " + $Check.Folder + ": the build needs about " + [OzoISO]::FormatSize($Check.Need) + ", and " + [OzoISO]::FormatSize($Check.Drive.SizeRemaining) + " is free."))
            $Enough = $false
        }
        return $Enough
    }
    # METHODS: FormatSize static method
    static [String] FormatSize([Int64]$Bytes) {
        # Return a size in GB with one decimal
        return (($Bytes / 1GB).ToString("0.0",[System.Globalization.CultureInfo]::InvariantCulture) + " GB")
    }
    # METHODS: ChangeImage method
    Hidden [Boolean] ChangeImage([OzoBuild]$Build,[String]$MediaDir,[String]$FilesDir) {
        # Determine if there is nothing to do: the build doesn't concern install.wim, or asks only for the one edition that is there
        If ($this.ImageIndex -eq 0 -Or ($Build.ServicesImage() -eq $false -And $this.ImageCount -eq 1)) { return $true }
        [String] $Image = [System.IO.Path]::Combine($MediaDir,"sources\install.wim")
        [String] $NewImage = [System.IO.Path]::Combine($this.WorkDir,"install.wim")
        [String] $Scratch = [System.IO.Path]::Combine($this.WorkDir,"scratch")
        [String] $Step = ""
        Try {
            $Step = "preparing install.wim"
            $null = [System.IO.Directory]::CreateDirectory($Scratch)
            # Clear the read-only attribute, which files copied from an ISO have; Windows won't mount a read-only image for changes
            [System.IO.File]::SetAttributes($Image,[System.IO.FileAttributes]::Normal)
            # Determine if the inside of the image changes; if not, the export below is enough
            If ($Build.ServicesImage() -eq $true) {
                # Copy the driver folders first, so what is added can't change after the check for links
                For ([Int32] $Index = 0; $Index -lt $Build.Drivers.Count; $Index++) {
                    $Step = "copying the drivers of " + $Build.Drivers[$Index].Key
                    $this.CopyBuildItem($Build.Drivers[$Index].Path,[System.IO.Path]::Combine($FilesDir,("driver" + $Index)),"/E")
                }
                $Step = "mounting the Windows image"
                [String] $NewMountDir = [System.IO.Path]::Combine($this.WorkDir,"mount")
                $null = [System.IO.Directory]::CreateDirectory($NewMountDir)
                $this.MountDir = $NewMountDir
                # Set this first, because a mount that fails halfway can leave something to dismount
                $this.ImageMounted = $true
                $null = Mount-WindowsImage -ImagePath $Image -Index $this.ImageIndex -Path $this.MountDir -ScratchDirectory $Scratch -ErrorAction Stop
                $Step = "removing AppX packages"
                $this.RemovePackages($Build.RemoveAppx,$Scratch)
                For ([Int32] $Index = 0; $Index -lt $Build.Drivers.Count; $Index++) {
                    $Step = "adding the drivers of " + $Build.Drivers[$Index].Key
                    $this.AddDrivers($Build.Drivers[$Index],[System.IO.Path]::Combine($FilesDir,("driver" + $Index)),$Scratch)
                }
                $Step = "saving the Windows image"
                $null = Dismount-WindowsImage -Path $this.MountDir -Save -ScratchDirectory $Scratch -ErrorAction Stop
                # Determine if Windows still lists the image as mounted, although it was saved; the method records its own failure
                If ($this.DismountImage() -eq $false) { return $false }
            }
            # Export the edition to a new file, which leaves the other editions and the space of removed files behind, and put it in place of the old one
            $Step = "exporting the edition to a new install.wim"
            $null = Export-WindowsImage -SourceImagePath $Image -SourceIndex $this.ImageIndex -DestinationImagePath $NewImage -ScratchDirectory $Scratch -ErrorAction Stop
            [System.IO.File]::Delete($Image)
            [System.IO.File]::Move($NewImage,$Image)
            return $true
        } Catch {
            # Failure; record it with Windows' own reason
            $this.Problems.Add(("Couldn't change the Windows image, while " + $Step + ": " + [OzoISO]::GetMessage($_)))
            return $false
        }
    }
    # METHODS: GetMessage static method
    static [String] GetMessage([System.Management.Automation.ErrorRecord]$Failure) {
        # Return the error's own text on one line; the imaging commands spread theirs over several
        return (([String]$Failure) -replace '\s+',' ').Trim()
    }
    # METHODS: RemovePackages method
    Hidden [Void] RemovePackages([System.Collections.Generic.List[String]]$Names,[String]$Scratch) {
        # Determine if there is nothing to remove
        If ($Names.Count -eq 0) { return }
        [Object[]] $Packages = @(Get-AppxProvisionedPackage -Path $this.MountDir -ScratchDirectory $Scratch -ErrorAction Stop)
        [System.Collections.Generic.List[String]] $Missing = @()
        # Iterate over the names, each once; Sort-Object -Unique ignores case, as DisplayName does
        ForEach ($Name in @($Names | Sort-Object -Unique)) {
            [Object[]] $Found = @($Packages | Where-Object { $_.DisplayName -eq $Name })
            If ($Found.Count -eq 0) { $Missing.Add($Name) }
            ForEach ($Package in $Found) { $null = Remove-AppxProvisionedPackage -Path $this.MountDir -PackageName $Package.PackageName -ScratchDirectory $Scratch -ErrorAction Stop }
        }
        # Determine if there are names that the image doesn't have; only warn (the human, 2026-12-26)
        If ($Missing.Count -gt 0) { $this.Warnings.Add(("windows.image.removeAppx: the Windows image has no " + ($Missing -join ", ") + ", so nothing was removed for it. The image had: " + (@($Packages | ForEach-Object { $_.DisplayName } | Sort-Object -Unique) -join ", ") + ".")) }
    }
    # METHODS: AddDrivers method
    Hidden [Void] AddDrivers([PSCustomObject]$Folder,[String]$CopyDir,[String]$Scratch) {
        [String[]] $Added = @(Add-WindowsDriver -Path $this.MountDir -Driver $CopyDir -Recurse -ScratchDirectory $Scratch -ErrorAction Stop | ForEach-Object { $_.Driver })
        # Determine if any of them isn't signed; Windows adds most of those without an error, but 64-bit Windows then doesn't load them
        [String[]] $Unsigned = @(Get-WindowsDriver -Path $this.MountDir -ScratchDirectory $Scratch -ErrorAction Stop | Where-Object { [Array]::IndexOf($Added,$_.Driver) -ge 0 -And [String]$_.DriverSignature -eq "Unsigned" } | ForEach-Object { [System.IO.Path]::GetFileName($_.OriginalFileName) })
        If ($Unsigned.Count -gt 0) { throw ("Windows says that these drivers aren't signed, or were changed after signing: " + ($Unsigned -join ", ") + ". Get signed ones from the hardware's maker.") }
    }
    # METHODS: DismountImage method
    Hidden [Boolean] DismountImage() {
        # Discard the mounted image, if there is one, and return whether nothing is mounted any more; ask Windows instead of trusting the step that failed
        [String] $Reason = ""
        For ([Int32] $Try = 1; $this.ImageMounted -eq $true -And $Try -le 3; $Try++) {
            Try {
                # Determine if Windows doesn't list the folder; nothing is mounted there
                If (@(Get-WindowsImage -Mounted -ErrorAction Stop | Where-Object { $_.Path -eq $this.MountDir }).Count -eq 0) {
                    $this.ImageMounted = $false
                    continue
                }
                # Wait before another try, because a virus scanner or an open window can hold a file for a while
                If ($Try -gt 1) { Start-Sleep -Seconds 5 }
                $null = Dismount-WindowsImage -Path $this.MountDir -Discard -ErrorAction Stop
                $this.ImageMounted = $false
            } Catch {
                # Failure; keep the reason and try again
                $Reason = [OzoISO]::GetMessage($_)
            }
        }
        If ($this.ImageMounted -eq $false) { return $true }
        # Record what to do by hand, once; the clean-up tries again
        [String] $Start = ("Couldn't dismount the Windows image in " + $this.MountDir)
        If (@($this.Problems | Where-Object { $_.StartsWith($Start) }).Count -eq 0) { $this.Problems.Add(($Start + ": " + $Reason + " Close any program that uses files there, then run Dismount-WindowsImage -Path '" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($this.MountDir) + "' -Discard. If that fails, restart the computer and run Clear-WindowsCorruptMountPoint. Delete " + $this.WorkDir + " only when Get-WindowsImage -Mounted no longer lists the folder.")) }
        return $false
    }
    # METHODS: DismountSource method
    Hidden [Boolean] DismountSource([String]$SourceISO) {
        # Determine if this script mounted the source ISO
        If ($this.Mounted -eq $false) { return $true }
        Try {
            $null = Dismount-DiskImage -ImagePath $SourceISO -ErrorAction Stop
            $this.Mounted = $false
            return $true
        } Catch {
            # Failure; record it
            [String] $Problem = ("Couldn't dismount " + $SourceISO + ": " + $_ + " Close any program that uses its files, then run Dismount-DiskImage -ImagePath '" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($SourceISO) + "'.")
            # Determine if the first try didn't record it already; the clean-up tries again
            If ($this.Problems.Contains($Problem) -eq $false) { $this.Problems.Add($Problem) }
            return $false
        }
    }
    # METHODS: CopyBuildItem method
    Hidden [Void] CopyBuildItem([String]$FromDir,[String]$ToDir,[String]$Options) {
        # Copy a folder, or one file in it, with robocopy, which doesn't enter junctions (/XJ) and copies a symbolic link as a link (/SL); a drive's root needs a final dot, because a backslash would escape the closing quote
        If ($FromDir.EndsWith("\") -eq $true) { $FromDir = $FromDir + "." }
        $Result = (Invoke-OZOCapturedProcess -FilePath ([System.IO.Path]::Combine([System.Environment]::SystemDirectory,"Robocopy.exe")) -Arguments ("""" + $FromDir + """ """ + $ToDir + """ " + $Options + " /XJ /SL /R:0 /W:0 /NP /NJH /NJS /NFL /NDL") -ErrorAction Stop)
        # Determine if robocopy failed; exit codes 0 to 7 are success
        If ($Result.ExitCode -ge 8 -Or $Result.ExitCode -lt 0) { throw ("robocopy exited with " + $Result.ExitCode + ": " + [OzoISO]::GetReason($Result)) }
        # Determine if the copy holds a link, put in the build folder after it was checked
        [String] $Link = [OzoPath]::FindLink($ToDir,$true)
        If ($Link -ne "") { throw ("a junction or symbolic link was copied (" + [System.IO.Path]::GetFileName($Link) + ")") }
    }
    # METHODS: AddFiles method
    Hidden [Boolean] AddFiles([OzoBuild]$Build,[String]$MediaDir,[String]$FilesDir) {
        # Copy the build's files into the work folder first, so nothing can change between the checks below and the ISO, then add each one that the source ISO doesn't have
        [System.Collections.Generic.List[PSCustomObject]] $Files = @()
        Try {
            # Determine if there is an answer file
            If ($Build.AnswerFile -ne "") {
                [String] $FileName = [System.IO.Path]::GetFileName($Build.AnswerFile)
                [String] $CopyDir = [System.IO.Path]::Combine($FilesDir,"answer")
                $this.CopyBuildItem([System.IO.Path]::GetDirectoryName($Build.AnswerFile),$CopyDir,("""" + $FileName + """"))
                $Files.Add([PSCustomObject]@{ Copy = [System.IO.Path]::Combine($CopyDir,$FileName); Target = "autounattend.xml"; Key = "windows.media.answerFile" })
                # Determine if the source ISO has an answer file of its own; refuse, because an ISO that installs with someone else's answers isn't what the build asks for
                If ([OzoPath]::TestEntry([System.IO.Path]::Combine($MediaDir,"autounattend.xml")) -eq $true) { throw "the source ISO already has an autounattend.xml, which this script never replaces. Use an ISO without one, such as Microsoft's own, or remove windows.media.answerFile from build.json to keep the source ISO's" }
            }
            # Iterate over the folders
            For ([Int32] $Index = 0; $Index -lt $Build.Folders.Count; $Index++) {
                $Folder = $Build.Folders[$Index]
                [String] $CopyDir = [System.IO.Path]::Combine($FilesDir,("folder" + $Index))
                $this.CopyBuildItem($Folder.Path,$CopyDir,"/E")
                [String[]] $Copies = [System.IO.Directory]::GetFiles($CopyDir,"*",[System.IO.SearchOption]::AllDirectories)
                If ($Copies.Count -eq 0) { $this.Warnings.Add(($Folder.Path + " holds no files, so " + $Folder.Key + " adds nothing to the ISO.")) }
                ForEach ($Copy in $Copies) { $Files.Add([PSCustomObject]@{ Copy = $Copy; Target = [System.IO.Path]::Combine($Folder.Target,$Copy.Substring($CopyDir.Length + 1)); Key = $Folder.Key }) }
            }
            $this.CheckTargets($Files)
            # Find every clash with the source ISO before adding anything, then add the rest
            [String[]] $Clashes = @($Files | Where-Object { [OzoISO]::TestClash($MediaDir,$_.Target) -eq $true } | ForEach-Object { $_.Target })
            ForEach ($File in $Files) {
                If ([Array]::IndexOf($Clashes,$File.Target) -ge 0) { continue }
                [String] $Target = [System.IO.Path]::Combine($MediaDir,$File.Target)
                $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($Target))
                [System.IO.File]::Move($File.Copy,$Target)
            }
        } Catch {
            # Failure; record it
            $this.Problems.Add(("Couldn't add the build's files to the ISO: " + ([String]$_).TrimEnd(".") + "."))
            return $false
        }
        # Determine if there were clashes; the source ISO's files win (the human, 2026-12-26)
        If ($Clashes.Count -gt 0) {
            [String] $More = ""
            If ($Clashes.Count -gt 20) { $More = ", and " + ($Clashes.Count - 20) + " more" }
            $this.Warnings.Add(("Kept the source ISO's own files, and left out " + $Clashes.Count + " of the build's that have the same paths: " + (@($Clashes | Select-Object -First 20) -join ", ") + $More + "."))
        }
        # Determine if the ISO has an answer file that the build didn't name
        If ($Build.AnswerFile -eq "" -And [System.IO.File]::Exists([System.IO.Path]::Combine($MediaDir,"autounattend.xml")) -eq $true) { $this.Warnings.Add("The ISO holds an autounattend.xml, from the source ISO or one of the build's folders, so it can install without asking, and erase a disk.") }
        return $true
    }
    # METHODS: CheckTargets method
    Hidden [Void] CheckTargets([System.Collections.Generic.List[PSCustomObject]]$Files) {
        # Throw if two of the build's own files need the same path on the ISO, or one needs a folder where another is a file; Windows ignores case
        $Targets = [System.Collections.Generic.Dictionary[String,String]]::new([System.StringComparer]::OrdinalIgnoreCase)
        ForEach ($File in $Files) {
            If ($Targets.ContainsKey($File.Target) -eq $true) { throw ($Targets[$File.Target] + " and " + $File.Key + " both put a file at /" + $File.Target.Replace("\","/") + " on the ISO") }
            $Targets.Add($File.Target,$File.Key)
        }
        ForEach ($File in $Files) {
            [String] $Parent = [System.IO.Path]::GetDirectoryName($File.Target)
            While ([String]::IsNullOrEmpty($Parent) -eq $false) {
                If ($Targets.ContainsKey($Parent) -eq $true) { throw ($Targets[$Parent] + " puts a file at /" + $Parent.Replace("\","/") + " on the ISO, where " + $File.Key + " needs a folder") }
                $Parent = [System.IO.Path]::GetDirectoryName($Parent)
            }
        }
    }
    # METHODS: TestClash static method
    static [Boolean] TestClash([String]$MediaDir,[String]$Target) {
        # Return whether the source ISO has a file or folder at the target, or a file where the target needs a folder
        If ([OzoPath]::TestEntry([System.IO.Path]::Combine($MediaDir,$Target)) -eq $true) { return $true }
        [String] $Parent = [System.IO.Path]::GetDirectoryName($Target)
        While ([String]::IsNullOrEmpty($Parent) -eq $false) {
            If ([System.IO.File]::Exists([System.IO.Path]::Combine($MediaDir,$Parent)) -eq $true) { return $true }
            $Parent = [System.IO.Path]::GetDirectoryName($Parent)
        }
        return $false
    }
    # METHODS: CreateISO method
    Hidden [Boolean] CreateISO([OzoBuild]$Build,[String]$MediaDir) {
        # Set the volume label from the name; oscdimg accepts at most 32 characters
        [String] $Label = $Build.Name
        If ($Label.Length -gt 32) { $Label = $Label.Substring(0,32) }
        # Try to create the ISO: -m allows any size, -h includes hidden files, and the boot entry is for UEFI (pEF) with no floppy emulation (e)
        Try {
            $Result = (Invoke-OZOCapturedProcess -FilePath $Build.OscdimgExe -Arguments ("-m -h -u2 -udfver102 -l" + $Label + " -bootdata:1#pEF,e,b""" + [System.IO.Path]::Combine($MediaDir,"efi\microsoft\boot\efisys.bin") + """ """ + $MediaDir + """ """ + $this.PartialISO + """") -ErrorAction Stop)
            If ($Result.ExitCode -ne 0) { throw ("oscdimg exited with " + $Result.ExitCode + ": " + [OzoISO]::GetReason($Result)) }
            # Make Windows write the ISO to the disk before it gets its final name, so a power cut can't leave half an ISO under that name
            $Stream = [System.IO.File]::Open($this.PartialISO,[System.IO.FileMode]::Open,[System.IO.FileAccess]::Write,[System.IO.FileShare]::ReadWrite)
            Try { $Stream.Flush($true) } Finally { $Stream.Dispose() }
            return $true
        } Catch {
            # Failure; record it
            $this.Problems.Add(("Couldn't create the ISO: " + $_))
            return $false
        }
    }
    # METHODS: PublishISO method
    Hidden [Boolean] PublishISO([String]$OutputISO) {
        # Try to give the finished ISO its name; the move fails if anything with that name appeared since the check, and never replaces it
        Try {
            [System.IO.File]::Move($this.PartialISO,$OutputISO)
            return $true
        } Catch {
            # Failure; record it
            $this.Problems.Add(("Couldn't save the finished ISO as " + $OutputISO + ": " + $_))
            return $false
        }
    }
    # METHODS: CleanUp method
    Hidden [Void] CleanUp() {
        # Try to remove the unfinished ISO and the work folder; a failure is a warning, because it doesn't change whether the ISO was built
        [String[]] $Paths = @($this.PartialISO,$this.WorkDir)
        # Determine if a Windows image is still mounted; never delete anything under it, because that can damage the image and leave a mount that is hard to remove
        If ($this.ImageMounted -eq $true) { $Paths = @($this.PartialISO) }
        ForEach ($Path in $Paths) {
            Try {
                If ($Path -ne "" -And [OzoPath]::TestEntry($Path) -eq $true) { Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop }
            } Catch {
                # Failure; record it
                $this.Warnings.Add(("Couldn't remove " + $Path + ": " + $_ + " Delete it yourself."))
            }
        }
    }
}

# MAIN
# Determine if the script was run rather than dot-sourced; the tests dot-source it to load the classes without building anything
If ($MyInvocation.InvocationName -ne ".") {
    # Try to create a Main object, which runs the whole process
    Try {
        $ozoMain = [Main]::new($BuildPath,$SourcePath,$OutputPath,$PSCmdlet)
    } Catch {
        # Failure; report it and end with exit code 1, because an exception that isn't caught here can end the script with 0
        $global:LASTEXITCODE = 1
        $PSCmdlet.ThrowTerminatingError($_)
    }
    # Determine if an ISO was built; return it
    If ($null -ne $ozoMain.ISO) { $ozoMain.ISO }
    # Exit with the Main object's exit code
    exit $ozoMain.ExitCode
}
