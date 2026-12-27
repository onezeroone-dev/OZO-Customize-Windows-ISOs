# Status (resume here)

Last update: 2026-12-26.

[ISO customizers plan 3](../../claude/plans/ozo-systems-automation-iso-customizers-plan-3.md) is **approved**; this repo is **OCWI**. **Step 1's code and unit tests are done; its install proof is not.** The script has never built a real Windows ISO or run elevated. Older text: [HISTORY.md](HISTORY.md).

## Next steps

1. **Finish step 1 in a lab VM.** Done when a VM installs unattended from an ISO this script built.
   - Run `coordinate` first. Use an elevated session inside a lab VM through PowerShell Direct (`~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`), with the ADK's Deployment Tools and the three modules. Source ISO: a Windows client evaluation ISO.
   - Check in particular what no test covers: `#Requires` with the real modules; the real admin-only work folder; a full-size source ISO; `-bootdata` starting a Generation 2 VM; that the work folder is gone and the source ISO dismounted afterwards.
   - The boot prompt needs a key press.
2. **Step 2:** edition choice, drivers and AppX removal, written fresh. `windows.image` is refused as "not supported yet" until then. An AppX name that isn't in the image only warns (the human, 2026-12-26). Ideas: [windows-part-proposal.md](windows-part-proposal.md). OWIC gives ideas only, no code (it is GPL-2.0-only).
3. **Step 3:** Contesta, one PaulBlart review, Commela (README and "Moving from OWIC" page).
4. **Step 4 waits for the human:** the Gallery.

## Open questions

- D9 to D20 in [DECISIONS.md](DECISIONS.md) are marked "Independent, for review". D9 (source ISO with its own answer file) and D11 (existing ISO is exit 1) matter most.
- A "Pro N" build needs a multi-edition Windows 11 ISO, which only the human can supply. Optional.

## Security

OWIC's H1 (HIGH: the guide's folders are writable by any account) must not be repeated: the README locks the build folder down first, and the script warns when another account can change the build folder, `build.json`, a file or folder it names, the source ISO or the output folder. Folders above the build folder aren't checked.

## Tests

`pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1` and
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`.
Last run 2026-12-26: 106 passed, 0 skipped, on 5.1 and 7.
