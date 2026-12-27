# Status (resume here)

Last handoff: 2026-12-26.

[ISO customizers plan 3](../../claude/plans/ozo-systems-automation-iso-customizers-plan-3.md) is **approved**; this repo is **OCWI**. **Step 1 is done and proven** (an unattended install from a built ISO). **Step 2 is coded, unit-tested and built live** on 5.1 and 7, but no VM has been installed from a step 2 ISO yet. Evidence: [LOG.md](LOG.md). Older text: [HISTORY.md](HISTORY.md).

## Next steps

1. **Step 2's install proof (Pshelly):** read `../../claude/labs/ozo-lab-host.md` (installing Windows 11 in a new Gen2 VM) and `ozo-ad-lab.md` first, and name the VM "OZO ISO Test Win ...". Install a Generation 2 VM from `ocwi-image-ps51.iso` (below) and check inside it: the edition; the driver (`pnputil /enum-drivers` or `Get-WindowsDriver -Online` shows `oemvista.inf`, "TAP-Windows Provider V9", 9.27.0.0); that `Get-AppxProvisionedPackage -Online` and `Get-AppxPackage -AllUsers` have no Microsoft.BingNews, Microsoft.MicrosoftSolitaireCollection or Microsoft.XboxGamingOverlay; and the step 1 marks (marker files, computer name).
2. **Step 3:** Contesta, one PaulBlart review, Commela (README and "Moving from OWIC" page).
3. **Step 4 waits for the human:** the Gallery.

Not covered live: Ctrl+C or a power cut in the middle of a build, a full disk, an image that stays mounted after three tries, a real multi-edition ISO, and physical hardware.

## In the lab client

`C:\ISO Builds` (admin-only): `Custom ISOs\ocwi-image-ps51.iso`, built from `Example Image\` (keep both for the install proof), `Source ISO\`, and `Tools\run.ps1`, which now also takes `-Source`. `Example Unsigned\` and `Example Broken\` make a build fail after the image is mounted.

## Open questions

- D9 to D32 in [DECISIONS.md](DECISIONS.md) are marked "Independent, for review". D9 (source ISO with its own answer file) and D11 (existing ISO is exit 1) matter most, then D25 (an unsigned driver fails the build, because DISM adds one silently) and D22 (drivers or removeAppx need an edition on a multi-edition ISO).
- A "Pro N" build needs a multi-edition Windows 11 ISO, which only the human can supply. Optional.

## Security

OWIC's H1 (HIGH: the guide's folders are writable by any account) must not be repeated: the README locks the build folder down first, and the script warns when another account can change the build folder, `build.json`, a file or folder it names, the source ISO or the output folder. Folders above the build folder aren't checked.

## Tests

`pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1` and
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`.
Last run 2026-12-26: 158 passed, 0 skipped, on 5.1 and 7.
