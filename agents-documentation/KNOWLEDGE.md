# Knowledge

- The agreed `build.json` keys and checks: Orchestrator [build-json-keys.md](../../claude/global-projects/ozo-systems-automation/build-json-keys.md). Change that page first, then the script.
- PowerShell pitfalls: `~/Git/Orchestrator/claude/knowledge/powershell-pitfalls.md` (headlines first).
- The script is one file, `ozo-customize-windows-isos.ps1`. Classes: `Main` (the run, the log, the exit code), `OzoPath` (path, link and permission checks), `OzoBuild` (reads `build.json`; every check; changes nothing), `OzoISO` (builds). Constructors do the work, as in the lab script.
- Order of a build: checks, hash, ShouldProcess, admin-only work folder, mount, copy, dismount, add files, oscdimg into `<name>.<random>.partial.iso` in the output folder, rename. Clean-up is in `Finally`.
- `ConvertFrom-Json` traps handled in `ReadBuild`: keys ignore case; an empty file gives `$null`; a root list of one object arrives as the object; integers are Int32 on 5.1 and Int64 on 7.
- oscdimg (2.56, **Verified** 2026-12-26 with small ISOs): labels over 32 characters fail; hidden files are left out without `-h`; errors go to standard output, progress to standard error.
- `Mount-DiskImage` works while this process holds the ISO open with read sharing; `Copy-Item` reads `\\?\Volume{GUID}\` in 5.1 and 7, and robocopy doesn't (error 123). **Verified** 2026-12-26.
- Tests: `Tests/Support/OZOTestFakes.ps1` defines global functions in place of the disk-image and Windows image commands, oscdimg and the logger (no Pester mocks). robocopy is real, on TestDrive only. `New-OZOTestCopy` removes `#Requires` and points `GetFolderPath` at the test folder; it throws if the script stops calling it that way. `Get-SuggestedCommand` in the test file parses the command that a message suggests; use it for any new message with a command in it.

## Live proof (Verified 2026-12-26)

- Elevated in a lab VM, on 5.1 and 7, with a 5 GB Windows 11 Enterprise Evaluation source: 70 to 94 seconds a build, about 25 of them the hash.
- `-bootdata:1#pEF,e,b` starts a Hyper-V Generation 2 VM with Secure Boot on (Microsoft Windows template) and a virtual TPM; no Setup bypass is needed. After Setup's own restarts nobody presses a key at the boot prompt, so the VM goes on from its disk.
- Files copied off the ISO are read-only: robocopy and `Copy-Item` keep the attribute that Windows gives files on a disc.
- Under PowerShell Direct the console shows none of the script's messages (OZOLogger writes there only when `[Environment]::UserInteractive`); read the `One Zero One/Operational` log.
- oscdimg needs only the ADK's "Oscdimg (DesktopEditions)" package. In the lab, `adksetup /quiet` failed with 15605 (it couldn't download its packages), and that one .msi with its three .cab files, from the same Microsoft folder, installed oscdimg in the default place.

## The Windows image (step 2)

Order in `OzoISO`: `CheckImage` and `CheckSpace` on the mounted ISO, copy, add files, then `ChangeImage`: copy the drivers, clear read-only, mount, remove AppX, add drivers, save, export. `ImageMounted` is set before the mount and cleared only when Windows no longer lists the folder; while it is set, `CleanUp` leaves the work folder alone.

All **Verified** 2026-12-26 in the lab client (build 26100), unless marked:

- `Mount-WindowsImage` refuses a read-only `install.wim`: "You do not have permissions to mount and modify this image."
- **`Add-WindowsDriver` without `-ForceUnsigned` added a changed, so unsigned, network driver with no error or warning.** `Get-WindowsDriver` then says `DriverSignature` "Unsigned". It also added arm64 and x86 drivers to an x64 image, as `Signed`.
- `-Recurse` stops with an error at any `.inf` that isn't a driver (`autorun.inf`), and DISM's text names the file. It returns the drivers more than once.
- A discard while a program held one file open failed after nearly 3 minutes and left the mount as `Invalid`. It can't be saved then; a discard after the file was closed took 2 seconds.
- The mount costs about 0.6 GB, not the 18 GB that `ImageSize` says: files stay in the `.wim` until they are read or changed.
- `Export-WindowsImage` keeps the source's compression by default, and is quick for that reason (under 30 seconds).
- With 2 processors: mount about 2 minutes, save about 5.
- The evaluation ISO has one image: index 1, "Windows 11 Enterprise Evaluation". Choosing among editions was tested with an ISO made in the lab: the same image as index 2, between two tiny ones.
- In the installed Windows the driver is `oem0.inf`; `OriginalFileName` (or pnputil's "Original Name") holds `oemvista.inf`. **Verified** 2026-12-27.
- The "image had" list in the build's removeAppx warning is the source's provisioned list: compare an installed VM with it. The warning appears only when a name isn't found, so put a made-up name in the test build. An install adds Microsoft.MicrosoftEdge.Stable to the list. **Verified** 2026-12-27.

## Test command

From the repo root, in a session that isn't elevated, in both editions:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

From Claude Code's Bash tool, start 5.1 with `env -u PSModulePath powershell.exe ...` (powershell-pitfalls.md). Code check: `Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1` (reports nothing).
