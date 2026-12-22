# Knowledge

- The `build.json` contract (schema, error codes, corpus, rules for 5.1 validators): Orchestrator [build-contract/](../../claude/global-projects/ozo-systems-automation/build-contract/), especially errors.md's PowerShell notes (ordinal comparison only).
- PowerShell pitfalls: `~/Git/Orchestrator/claude/knowledge/powershell-pitfalls.md` (headlines first).
- The contract's copy in this repo is `contract/` (byte-identical to the Orchestrator canonical copy; `contract/** -text` in .gitattributes). Change the canonical copy first, then copy. `Tests/Unit/Corpus.Tests.ps1` compares the two when this clone sits inside Orchestrator (skipped otherwise).
- The validator is `Source/OZOBuildJson.ps1` (dot-source it). Its comments and comment-based help follow the OZOTaskScheduler house style (Commela, 2026-12-22): keep `# Determine if` / `# ElseIf determine if` above every branch, a fact-and-action line inside each, and `.DESCRIPTION` in the third person. Entry points: `Test-OZOBuildFolder` (phases 0-3), `Test-OZOBuildJsonContent` (phases 1-2); phase functions `ConvertFrom-OZOBuildJsonByte`, `Test-OZOBuildJsonDocument`, `Test-OZOBuildFolderFile`. Output: `OZO.BuildJsonError` objects (Code, Pointer, Message), sorted; nothing when valid. Own tokenizer (one `[regex]::Matches` pass), no `ConvertFrom-Json`; numbers kept as lexemes; ordinal comparisons only.
- The `windows` part is "any object" until `windows-part-proposal.md` is approved; the corpus suite drops `/windows` pairs for `windowsPartPending` cases (and says so in the test title).
- Performance: a real build.json validates in milliseconds; a hostile 64 KB file of 32,000 tiny array items takes about 3.5 s on 7 and 7 s on 5.1 (per-node function calls). Acceptable for now; revisit if the tool validates untrusted folders in bulk.

## Test command

From the repo root, in a session that isn't elevated, in both editions:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

From Claude Code's Bash tool, start 5.1 with `env -u PSModulePath powershell.exe ...` (powershell-pitfalls.md). Code check: `Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1` (reports nothing).
