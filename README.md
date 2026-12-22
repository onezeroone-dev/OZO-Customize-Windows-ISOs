# OZO Customize Windows ISOs

OZO Customize Windows ISOs builds customized Windows installer ISOs from a build folder. A file named `build.json` in the folder describes the build: an answer file for unattended setup, the Windows edition to keep, drivers to add, AppX packages to remove and extra files for the media. It is for administrators who install Windows on their own machines or lab virtual machines and want the same installer every time.

It replaces [OZO Windows Installer Customizer](https://github.com/onezeroone-dev/OZO-Windows-Installer-Customizer).

**Status:** in development; there is no release yet. Today the repository holds the strict `build.json` validator, which checks a build folder before anything is built. The tool that builds the ISO comes next.

## Prerequisites

- Windows, with Windows PowerShell 5.1 or PowerShell 7.
- [Pester](https://pester.dev) 5.5 or later, to run the tests.

## Installation

There is nothing to install yet. Clone the repository to try the validator or run the tests. The released tool is planned for the PowerShell Gallery.

## Usage

The validator checks a build folder against the shared `build.json` contract, described in [the contract folder's README](contract/README.md). Dot-source it, then run `Test-OZOBuildFolder` on a build folder:

```powershell
. .\Source\OZOBuildJson.ps1
Test-OZOBuildFolder -LiteralPath "C:\Builds\Example"
```

`Test-OZOBuildFolder` writes one error object (with `Code`, `Pointer` and `Message`) for each problem it finds, and nothing when the folder is valid. The `windows` part of `build.json` is still being designed, so for now the validator accepts any object there.

## Running the tests

The unit tests check the validator against every case of the shared test corpus in `contract/corpus/`, and run the validator's own unit tests. From the root of the repository, in a session that isn't elevated, run them in both PowerShell 7 and Windows PowerShell 5.1:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

The script exits with 0 only when every test passed. It refuses to run in an elevated session, and it names each skipped test and the reason. For example, the symbolic link test is skipped when the account can't create symbolic links.

To check the code style, run [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) with the repository's settings. It reports nothing when the code is clean:

```powershell
Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
```

## License

Copyright (C) 2026 Andy Lievertz.

OZO Customize Windows ISOs is released under the [GNU General Public License, version 3 only (GPL-3.0-only)](LICENSE).

## Acknowledgements

This project was developed with Claude (Anthropic) through Claude Code. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
