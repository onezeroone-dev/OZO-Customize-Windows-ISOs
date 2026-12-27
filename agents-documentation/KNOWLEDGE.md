# Knowledge

- The agreed `build.json` keys and checks: Orchestrator [build-json-keys.md](../../claude/global-projects/ozo-systems-automation/build-json-keys.md). Change that page first, then the script.
- PowerShell pitfalls: `~/Git/Orchestrator/claude/knowledge/powershell-pitfalls.md` (headlines first).
- The script is one file, `ozo-customize-windows-isos.ps1`. Classes: `Main` (the run, the log, the exit code), `OzoPath` (path, link and permission checks), `OzoBuild` (reads `build.json`; every check; changes nothing), `OzoISO` (builds). Constructors do the work, as in the lab script.
- Order of a build: checks, hash, ShouldProcess, admin-only work folder, mount, copy, dismount, add files, oscdimg into `<name>.<random>.partial.iso` in the output folder, rename. Clean-up is in `Finally`.
- `ConvertFrom-Json` traps handled in `ReadBuild`: keys ignore case; an empty file gives `$null`; a root list of one object arrives as the object; integers are Int32 on 5.1 and Int64 on 7.
- oscdimg (2.56, **Verified** 2026-12-26 with small ISOs): labels over 32 characters fail; hidden files are left out without `-h`; errors go to standard output, progress to standard error.
- `Mount-DiskImage` works while this process holds the ISO open with read sharing; `Copy-Item` reads `\\?\Volume{GUID}\` in 5.1 and 7, and robocopy doesn't (error 123). **Verified** 2026-12-26.
- Tests: `Tests/Support/OZOTestFakes.ps1` defines global functions in place of the disk-image commands, oscdimg and the logger (no Pester mocks). robocopy is real, on TestDrive only. `New-OZOTestCopy` removes `#Requires` and points `GetFolderPath` at the test folder; it throws if the script stops calling it that way.

## Test command

From the repo root, in a session that isn't elevated, in both editions:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

From Claude Code's Bash tool, start 5.1 with `env -u PSModulePath powershell.exe ...` (powershell-pitfalls.md). Code check: `Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1` (reports nothing).
