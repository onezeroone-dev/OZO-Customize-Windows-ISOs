# History

Finished text moved out of STATUS.md, newest first. Each entry is word for word; only heading levels change.

## STATUS.md's summary and next steps before step 3 was finished (2026-12-27)

Last handoff: 2026-12-27. **Step 3 lacks one test and Commela's pass.** Contesta's audit is answered (D36, D37) and PaulBlart's review is closed (D33 to D35). Reports: `../../claude/reviews/2026-12-27-contesta-ocwi-plan-3.md` and `2026-12-27-paulblart-ocwi-plan-3.md`.

[ISO customizers plan 3](../../claude/plans/ozo-systems-automation-iso-customizers-plan-3.md) is **approved**; this repo is **OCWI**. **Step 1 is done and proven** (an unattended install from a built ISO). **Step 2 is done and proven** (2026-12-27: a VM installed from the 5.1-built ISO has the edition and the driver, and lacks the three AppX packages). Evidence: [LOG.md](LOG.md). Older text: [HISTORY.md](HISTORY.md).

### Next steps

1. **Pshelly, one test (Contesta's R1, must have before the Gallery):** a source ISO that can't be opened or hashed must fail the build with exit 1. The script does this today; no test would notice if it stopped. A trial test is in her report, "Rerun".
2. **Commela, the end of step 3:** the README and a "Moving from OWIC" page (what changed for someone who used OZO-Windows-Installer-Customizer, which stays as it is). In the same pass:
   - The README must say how to close the source and output folders to other accounts, new and existing: the script's warning says it does. Tested commands are in PaulBlart's report, "Round 2", L2. Don't suggest a recursive `/setowner` or `/reset`: it can follow a link out of the folder.
   - Check the wording of step 1's advice for a folder that already exists.
   - Version 1.0.0, not 0.1.0, in `.VERSION`, the CHANGELOG and any test that names it: new software starts there (`../../claude/knowledge/releases-and-publishing.md`). Record it in DECISIONS.md.
   - Then Contesta, a short run on 5.1 and 7, and Lawra on the licence and credits.
3. **Step 4 waits for the human:** the Gallery.

## STATUS.md as it stood on 2026-12-26, before plan 3

### Status (resume here)

**Re-planned 2026-12-26 (the human): plan 1 is superseded by plan 2** (`~/Git/Orchestrator/claude/plans/ozo-systems-automation-iso-customizers-plan-2.md`, **Draft**: it waits for the human's approval and its questions 1 to 11). Where the text below speaks of plan 1, its steps 4a to 5b, the strict validator, the contract corpus or a WSL front end, plan 2 wins. Start no code before plan 2 is approved. For this repo: the tool reads `build.json` with `ConvertFrom-Json` and plain checks; about 85 lines of `Source/OZOBuildJson.ps1` survive and `contract/` is removed in W1 (Pshelly's report, `~/Git/Orchestrator/claude/reviews/2026-12-26-pshelly-iso-customizers-plan-2.md`); W1 is a real elevated build from OWIC 0.2.0's code and needs the human's relicensing word first (question 6). The proposal's questions 2 to 8 are now plan 2's questions 1 and 5. H1 (HIGH) stays open.

Last handoff: 2026-12-24 (plan step 4a, job 1: contract copy, validator, tests, Windows-part proposal; Pshelly; Commela reviewed; the human answered Q1).

#### Where it stands

- **Contract copy:** `contract/` holds byte-identical copies of the Orchestrator
  [build-contract/](../../claude/global-projects/ozo-systems-automation/build-contract/)
  (revision 2): schema, errors.md, linux-adapters.md, spec/, corpus/. `.gitattributes`
  has `contract/** -text`. Blob hashes compared for all 180 files when copied;
  `Tests/Unit/Corpus.Tests.ps1` compares the bytes on every run when this clone
  sits inside Orchestrator.
- **Validator:** `Source/OZOBuildJson.ps1` (dot-source it), written from errors.md
  alone: phases 0-3, the outer part, `kind: linux` refused, the `windows` part
  still "any object" but required for `kind: windows` (rule 5). 5.1 and 7.
- **Corpus:** all 164 cases agree with expected.json's `windows` column, exact
  order, on 5.1.26100 and 7.6.11. No disagreements, no known failures.
- **Tests:** 257 passed, 1 skipped (symbolic link: the account lacks the
  privilege) on both editions; PSScriptAnalyzer clean. Four mutants (NOT-FOR-KIND,
  Unicode case folding, culture sort, trailing data) all killed.
- **Documentation:** Commela reviewed the wording on 2026-12-22: the proposal's questions (each now stands alone), the validator's comments and help (house style; no code change, tokens compared), README.md (prerequisites, usage, tests, Acknowledgements) and contract/README.md.
- **Windows part:** design proposal only, [windows-part-proposal.md](windows-part-proposal.md),
  with eight questions for the human.

#### Next steps

1. **The human:** answer the proposal's questions 2-8, one at a time (Q1 is
   decided, DECISIONS D6; Q2, the boot prompt, was asked on 2026-12-23: the
   consultant recommends A, keep the prompt by default, lab builds set
   `bootPrompt: false`). Then DeBrA folds the `windows`
   part into the canonical contract (schema, errors.md, corpus cases, the
   `windows` column), and `windowsPartPending` goes. Copy the new revision here
   unchanged.
2. **Pshelly:** implement the `windows` part in the validator against the new
   corpus; decide with the human how the validator ships (inlined in the
   Gallery script at build time, or a module, see below).
3. Merge OWIC 0.2.0's and the lab's Windows code behind `build.json` (staging,
   ACLs, H1); the converter parameter set (H9).
4. Contesta audits the suite once the tool code lands.

#### Open

- OWIC's H1 (HIGH) moves here and stays open until the human closes it.
- **Packaging of the validator:** a Gallery script is one file, so
  `Source/OZOBuildJson.ps1` must either be inlined into the published script by
  a build step or become a module (a new module, or part of a tool module); the
  human decides. The strict JSON reader (`ConvertFrom-OZOBuildJsonByte`) is
  general enough for OZOStrings one day (reusable-code.md); kept here for now
  because its errors are the contract's codes.
- Performance: a hostile 64 KB file of 32,000 tiny array items takes about 3.5 s
  (7) or 7 s (5.1); real files take milliseconds.

#### Tests

`pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1` and
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`
(KNOWLEDGE.md). DISM and oscdimg mocks arrive with the tool code.
