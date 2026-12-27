# Status (resume here)

Last handoff: 2026-12-26.

[ISO customizers plan 3](../../claude/plans/ozo-systems-automation-iso-customizers-plan-3.md) is **approved** (the human, 2026-12-26). This
repo is **OCWI**, the public tool that builds Windows ISOs. It holds no tool
code yet, only plan 1's strict validator and contract copy, which plan 3
retires. Older text: [HISTORY.md](HISTORY.md).

## Next steps

1. **Plan 3, step 1 (Pshelly).** Done when a VM installs unattended from an
   ISO this tool built.
   - Base it on `../../OZO-Lab-Customize-ISOs/ozo-lab-customize-isos.ps1`:
     the classes `OzoISOBase` and `OzoISO` (mounting, staging, image export,
     oscdimg, safe publishing) and their tests. Leave out the Linux classes
     and what only the lab needs. **Read that repo, never change it.**
   - Read `build.json` with `ConvertFrom-Json` and plain checks. Start from
     the outer keys in `../../OZO-ISOBuild-Library/Builds/*/build.json` and,
     for the `windows` part, "Keys" in
     [windows-part-proposal.md](windows-part-proposal.md) (ideas; no `BJ-`
     codes). Agree the shared keys with OCLI's step 1.
   - Remove `Source/OZOBuildJson.ps1`, `contract/` and their tests. Pshelly's
     report says which path checks are worth keeping:
     `~/Git/Orchestrator/claude/reviews/2026-12-26-pshelly-iso-customizers-plan-2.md`.
   - Unless the human says otherwise, defaults follow the lab script: UEFI
     only, and the "press any key" boot prompt stays (so a test VM needs a
     key press).
   - Test build: an elevated session inside a lab VM through PowerShell
     Direct (`~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`; run `coordinate`
     first). It needs the ADK's Deployment Tools. Source ISO:
     `~/Downloads/Development/microsoft-windows-client-evaluation.iso`.
2. **Step 2:** edition choice, drivers and AppX removal, written fresh. OWIC
   gives ideas only, no code (it is GPL-2.0-only).
3. **Step 3:** Contesta, one PaulBlart review, Commela (README and "Moving
   from OWIC" page).
4. **Step 4 waits for the human:** the Gallery.

## Open questions

- Two step 2 defaults the human hasn't confirmed; the consultant recommends:
  when a build's file clashes with one on the source ISO, the source's file
  wins, with a warning; an AppX name that isn't in the image only warns.
- A "Pro N" build needs a multi-edition Windows 11 ISO, which only the human
  can supply. Optional.

## Security

OWIC's H1 (HIGH: the guide's folders are writable by any account) must not be
repeated here: never tell people to build under `C:\` without locking the
folder down, and warn when another account can change an input.

## Tests

`pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1` and
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`.
Last run 2026-12-22: 257 passed, 1 skipped, on 5.1 and 7 (the old validator).
