# Status (resume here)

Last handoff: 2026-12-27. **Step 3 lacks one test and Commela's pass.** Contesta's audit is answered (D36, D37) and PaulBlart's review is closed (D33 to D35). Reports: `../../claude/reviews/2026-12-27-contesta-ocwi-plan-3.md` and `2026-12-27-paulblart-ocwi-plan-3.md`.

[ISO customizers plan 3](../../claude/plans/ozo-systems-automation-iso-customizers-plan-3.md) is **approved**; this repo is **OCWI**. **Step 1 is done and proven** (an unattended install from a built ISO). **Step 2 is done and proven** (2026-12-27: a VM installed from the 5.1-built ISO has the edition and the driver, and lacks the three AppX packages). Evidence: [LOG.md](LOG.md). Older text: [HISTORY.md](HISTORY.md).

## Next steps

1. **Pshelly, one test (Contesta's R1, must have before the Gallery):** a source ISO that can't be opened or hashed must fail the build with exit 1. The script does this today; no test would notice if it stopped. A trial test is in her report, "Rerun".
2. **Commela, the end of step 3:** the README and a "Moving from OWIC" page (what changed for someone who used OZO-Windows-Installer-Customizer, which stays as it is). In the same pass:
   - The README must say how to close the source and output folders to other accounts, new and existing: the script's warning says it does. Tested commands are in PaulBlart's report, "Round 2", L2. Don't suggest a recursive `/setowner` or `/reset`: it can follow a link out of the folder.
   - Check the wording of step 1's advice for a folder that already exists.
   - Version 1.0.0, not 0.1.0, in `.VERSION`, the CHANGELOG and any test that names it: new software starts there (`../../claude/knowledge/releases-and-publishing.md`). Record it in DECISIONS.md.
   - Then Contesta, a short run on 5.1 and 7, and Lawra on the licence and credits.
3. **Step 4 waits for the human:** the Gallery.

Not covered live: Ctrl+C or a power cut in the middle of a build, a full disk, an image that stays mounted after three tries, a real multi-edition ISO, an install from an ISO built on 7 with step 2's features, and physical hardware.

## In the lab client

`C:\ISO Builds` (admin-only): `Custom ISOs\ocwi-image-ps51.iso`, built from `Example Image\` (both used for the install proof, which is done), `Source ISO\`, and `Tools\run.ps1`, which now also takes `-Source`. `Example Unsigned\` and `Example Broken\` make a build fail after the image is mounted.

## Text for the day 1.0.0 is published

Written by Commela, 2026-12-27; nothing here is true before that day.

- **`CHANGELOG.md`:** replace `Not released` with the date, in the form
  `2026-Dec-31`.
- **`SECURITY.md`:** replace the paragraph under "Supported versions" with:

  ```markdown
  Only the latest release of `ozo-customize-windows-isos` gets security fixes.
  ```

- **`README.md`, introduction:** delete the paragraph that starts with
  "**Status:** in development".
- **`README.md`, "Prerequisites":** in the item about the modules, replace
  "[Installation](#installation) says how to get them." with "`Install-Script`
  installs them with the script."
- **`README.md`, "Installation":** replace the whole section with the text
  below, and try it on a clean computer in both 5.1 and 7.
- **`README.md`, "Usage", step 4:** remove `.\` and `.ps1` from both commands.
- **`Documentation/Moving-from-OWIC.md`, "Example", step 5:** the same, and
  replace "Check the build, then run it, from the folder that holds the
  script:" with "Check the build, then run it:".

````markdown
## Installation

The script is published to the [PowerShell Gallery](https://learn.microsoft.com/powershell/gallery/overview). In an Administrator PowerShell session, run:

```powershell
Install-Script -Name ozo-customize-windows-isos
```

This command installs the script and the modules it needs.

If you have an older version of one of these modules and the command refuses to replace it, follow that module's verified-upgrade procedure: [OZO](https://github.com/onezeroone-dev/OZO-PowerShell-Module/blob/main/Documentation/Verified-Upgrade.md), [OZOLogger](https://github.com/onezeroone-dev/OZOLogger-PowerShell-Module/blob/main/Documentation/Verified-Upgrade.md) or [OZOFiles](https://github.com/onezeroone-dev/OZOFiles-PowerShell-Module/blob/main/Documentation/Verified-Upgrade.md).

If the script later says that modules are missing, run `Install-Script -Name ozo-customize-windows-isos -Force` in the same PowerShell that you run the script in (Windows PowerShell 5.1 or PowerShell 7).
````

## Open questions

- D9, D11, D22 and D25 were agreed by the human (2026-12-27). The rest of D9 to D32, and D36 and D37, in [DECISIONS.md](DECISIONS.md) are still marked "Independent, for review".
- A "Pro N" build needs a multi-edition Windows 11 ISO, which only the human can supply. Optional.

## Security

OWIC's H1 (HIGH: the guide's folders are writable by any account) must not be repeated: the README locks the build folder down first, and the script warns when another account can change the build folder, `build.json`, a file or folder it names, the source ISO or the output folder. Folders above the build folder aren't checked.

## Tests

`pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1` and
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`.
Last run 2026-12-27, lab client, Contesta at b6ef7e0: 183 passed, 0 failed, 0 skipped, exit 0, on 5.1 and 7. Take a clone for a test copy: `git archive` leaves `Tests/` out.

### Noted, no change

On 5.1, a syntax error in a one-line `build.json` logs up to 300 characters of it (Contesta's R2). No key holds a secret. The test "doesn't repeat the text of a build.json that can't be read" covers only several lines.

### Optional tests, not written

From Contesta's audit (2026-12-27), nice to have:

- A source ISO that stays mounted after every try (one failed try is tested).
- A "Couldn't check which accounts" warning when permissions can't be read.
- Relative paths follow PowerShell's location, not the process's folder.
- A build file where the source ISO has a folder is left out with the warning.
- The warning for an `autounattend.xml` that came from one of the build's folders.
- A source not named `.iso`, and a `sha256` of 65 digits, are refused.
- The warning for a folder with no files; the "and N more" of over 20 clashes.
- robocopy gets `/XJ /SL`.
- Confirmation is off inside the build, and `-Confirm` as a whole.
- `build.json` as a link, and a folder named like the ISO, are refused before the hash.
- The messages when clean-up, making the work folder or opening the source fails.
- `never prompts: no parameter is mandatory` reads the text `Mandatory=$true`; read the parsed attribute instead.
- A repeatable, opt-in live test (edition, driver, AppX). Pester 5.5 to 5.9 were never run.
