# Status (resume here)

Last handoff: 2026-12-26.

[ISO customizers plan 3](../../claude/plans/ozo-systems-automation-iso-customizers-plan-3.md) is **approved**; this repo is **OCWI**. **Step 1 is done and proven** (an unattended install from a built ISO). **Step 2 is done and proven** (2026-12-27: a VM installed from the 5.1-built ISO has the edition and the driver, and lacks the three AppX packages). Evidence: [LOG.md](LOG.md). Older text: [HISTORY.md](HISTORY.md).

## Next steps

1. **Step 3:** Contesta, one PaulBlart review, Commela (README and "Moving from OWIC" page).
2. **Step 4 waits for the human:** the Gallery.

Not covered live: Ctrl+C or a power cut in the middle of a build, a full disk, an image that stays mounted after three tries, a real multi-edition ISO, an install from an ISO built on 7 with step 2's features, and physical hardware.

## In the lab client

`C:\ISO Builds` (admin-only): `Custom ISOs\ocwi-image-ps51.iso`, built from `Example Image\` (both used for the install proof, which is done), `Source ISO\`, and `Tools\run.ps1`, which now also takes `-Source`. `Example Unsigned\` and `Example Broken\` make a build fail after the image is mounted.

## Open questions

- D9, D11, D22 and D25 were agreed by the human (2026-12-27). The rest of D9 to D32 in [DECISIONS.md](DECISIONS.md) are still marked "Independent, for review".
- A "Pro N" build needs a multi-edition Windows 11 ISO, which only the human can supply. Optional.

## Security

OWIC's H1 (HIGH: the guide's folders are writable by any account) must not be repeated: the README locks the build folder down first, and the script warns when another account can change the build folder, `build.json`, a file or folder it names, the source ISO or the output folder. Folders above the build folder aren't checked.

## Tests

`pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1` and
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`.
Last run 2026-12-26: 158 passed, 0 skipped, on 5.1 and 7.
