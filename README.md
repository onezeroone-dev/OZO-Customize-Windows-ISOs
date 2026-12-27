# OZO Customize Windows ISOs

OZO Customize Windows ISOs builds customized Windows installer ISOs from a build folder. A file named `build.json` in the folder describes the build: an answer file for unattended setup, the Windows edition to keep, drivers to add, AppX packages to remove and extra files for the media. It is for administrators who install Windows on their own machines or lab virtual machines and want the same installer every time.

It replaces [OZO Windows Installer Customizer](https://github.com/onezeroone-dev/OZO-Windows-Installer-Customizer).

**Status:** in development; there is no release yet. This version adds an answer file and your own files to an ISO. Choosing the Windows edition, adding drivers and removing AppX packages come next.

**An ISO with an answer file can erase the disk of a computer that starts from it, without asking.** Try it on a virtual machine first.

## Prerequisites

- Windows, with Windows PowerShell 5.1 or PowerShell 7, and an Administrator session.
- The Deployment Tools of the [Windows ADK](https://learn.microsoft.com/windows-hardware/get-started/adk-install), in their default folder.
- The PowerShell modules OZO 1.11.0, OZOLogger 1.2.1 and OZOFiles 1.4.0, or later.
- A Windows installer ISO. The ISOs that the script builds start only on UEFI computers.
- Free space for a copy of the source ISO on the Windows drive, and for the finished ISO in the output folder.

## Installation

There is no release yet: clone the repository. The released script is planned for the PowerShell Gallery.

## Usage

1. In an Administrator session, make a build folder that other accounts can't change. A new folder directly under `C:\` can usually be changed by every account on the computer, so lock it down first:

   ```powershell
   New-Item -ItemType Directory -Path "C:\ISO Builds\Example"
   icacls "C:\ISO Builds" /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F" "${Env:USERDOMAIN}\${Env:USERNAME}:(OI)(CI)F"
   ```

   Only administrators, the system and your account can then use it. The script warns if another account can change the build folder, a file it uses, the source ISO or the output folder.

2. Add your files, and a `build.json`:

   ```json
   {
     "schemaVersion": 1,
     "kind": "windows",
     "name": "example-client",
     "source": {
       "verify": "sha256",
       "sha256": "the source ISO's SHA-256 hash, 64 hexadecimal digits"
     },
     "windows": {
       "media": {
         "answerFile": "autounattend.xml",
         "folders": [
           { "path": "files", "target": "/My Files" }
         ]
       }
     }
   }
   ```

   Get the hash with `Get-FileHash -LiteralPath "D:\ISO\windows.iso"`, and compare it with the one Microsoft publishes, if there is one.

3. Check the build, then run it. The output folder must exist:

   ```powershell
   .\ozo-customize-windows-isos.ps1 -BuildPath "C:\ISO Builds\Example" -SourcePath "D:\ISO\windows.iso" -OutputPath "D:\ISO\Custom" -WhatIf
   .\ozo-customize-windows-isos.ps1 -BuildPath "C:\ISO Builds\Example" -SourcePath "D:\ISO\windows.iso" -OutputPath "D:\ISO\Custom"
   ```

The script returns the finished ISO as a file object. It exits with `0` when the ISO was built, or when `-WhatIf` found no problem, and `1` otherwise.

### Keys of build.json

| Key | Required | What it does |
|---|---|---|
| `schemaVersion` | Yes | Always `1`. |
| `kind` | Yes | Always `windows`. |
| `name` | Yes | The ISO's name, saved as `<name>.iso`: up to 64 lower-case letters, digits, dots, underscores and hyphens, starting with a letter or digit. Its first 32 characters are the volume label. |
| `source.verify` | Yes | Always `sha256`. |
| `source.sha256` | Yes | The source ISO's SHA-256 hash. |
| `source.file` | No | The source ISO's path in the build folder. `-SourcePath` wins if both are given. |
| `windows` | Yes | What to change; `{}` changes nothing. |
| `windows.media.answerFile` | No | The answer file. It goes to the ISO's root as `autounattend.xml`. |
| `windows.media.folders` | No | A list of folders. The contents of `path` go to the folder `target` on the ISO; `/` is the ISO's root. |

Paths are inside the build folder and use `/`. Key names must match exactly, capitals included. If a key appears twice, the last one counts.

### Good to know

- The script never replaces an ISO. Move or delete the old one first.
- If the source ISO already has a file with the same path as one of yours, the source ISO's file stays and the script warns you. A source ISO that already has an `autounattend.xml` is refused if your build has an answer file.
- Empty folders aren't copied to the ISO.
- When a computer starts from the ISO, it still asks you to press a key.
- The script writes its messages to the `One Zero One/Operational` event log as well as the console. In a session with no desktop, such as PowerShell remoting, the console shows none of them, not even errors: check the exit code, and read the log.
- The ISO holds your answer file, passwords included, and gets the output folder's permissions. Keep it as safe as the answer file.

## Running the tests

The unit tests run the script on made-up builds, with stand-ins for the disk-image commands, `oscdimg` and the log, so they never mount or build an ISO. They need [Pester](https://pester.dev) 5.5 or later, and clones of OZO-PowerShell-Module, OZOLogger-PowerShell-Module and OZOFiles-PowerShell-Module beside this one. From the root of the repository, in a session that isn't elevated, run them in both PowerShell 7 and Windows PowerShell 5.1:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

The script exits with 0 only when every test passed. It refuses to run in an elevated session, and it names each skipped test and the reason.

To check the code style, run [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) with the repository's settings. It reports nothing when the code is clean:

```powershell
Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
```

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

Copyright (C) 2026 Andy Lievertz.

OZO Customize Windows ISOs is released under the [GNU General Public License, version 3 only (GPL-3.0-only)](LICENSE).

## Acknowledgements

This project was developed with Claude (Anthropic) through Claude Code. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
