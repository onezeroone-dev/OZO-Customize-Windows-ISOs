# Decisions

- **D1 (the human, 2026-12-21):** Windows and Linux ISOs are separate tools; this is the Windows one. It fully replaces OWIC.
- **D2 (onboarding, 2026-12-22):** public from the first commit (the human), so secret scanning and push protection cover all of it. Nothing private belongs here; our own build folders live in OZO-ISOBuild-Library.
- **D3 (onboarding, 2026-12-22):** GPL-3.0-only (plan P6); Windows line endings (CRLF); PowerShell script on 5.1 and 7 (the lab calls it in-process).
- **D4 (plan H9):** the OWIC converter is a parameter set that only creates a new, empty build folder; driver folders must be inside the build folder; converted jobs report an existing target as `Exists`, exit 0 (a change from OWIC, stated in the CHANGELOG).
- **D5 (plan H8):** OWIC's 0.2.0 is not released; its code moves here. OWIC gets a docs-only deprecation release.
- **D6 (the human, 2026-12-22, proposal Q1):** `windows` is required for `kind: windows`; `media` and `image` are both optional, so `"windows": {}` is valid (re-masters the ISO under a new name and volume ID), matching `linux` for Linux. A build with no `media.answerFile` gets a result warning that it installs interactively. Alternative rejected: require `media.answerFile` (would refuse rare but legitimate builds, such as drivers only). The human asked that extra assets (such as the lab's "OZO AD Lab" folder) be supported: `media.folders` covers it here.
- **D7 (the human, 2026-12-26, plan 3):** OCWI is based on `OZO-Lab-Customize-ISOs`, the more recent and better code for building Windows ISOs. OWIC supplies ideas only. This replaces D4 (no converter; a "Moving from OWIC" page instead) and D5 (OWIC's code doesn't move here, and OWIC gets no deprecation release: the human rewrites its post and unlists it once OCWI works).
- **D8 (the human, 2026-12-26):** a build folder's author is trusted, so `build.json` gets plain checks that catch mistakes. The strict validator, its corpus and `contract/` are retired. OCWI and OCLI follow one `build.json` schema.

Independent, for review (Pshelly, 2026-12-26, plan 3 step 1; the human was away):

- **D9 Independent, for review: an `autounattend.xml` on the source ISO.** If the build names an answer file, the build is refused. "The source's file wins" would give an ISO that installs, and may erase a disk, with someone else's answers. If the build names none, the source's stays, with a warning. An answer file that arrives through `media.folders` follows the ordinary rule.
- **D10 Independent, for review: two of the build's own files for one path** are refused, because no order between them is stated.
- **D11 Independent, for review: an ISO that already exists is exit 1,** not the lab script's "skipped", exit 0: the caller asked for an ISO and gets none.
- **D12 Independent, for review: the work folder is in Windows\Temp,** new and random for each build, admin-only. Not in the output folder, whose other writers could rename it. Cost: free space for the source ISO on the Windows drive. A work folder left by a killed build is named in a warning, never deleted, because another build may be using it.
- **D13 Independent, for review: no mount point.** The lab script attaches the ISO to a folder with mountvol; this one copies from the volume's own path (`\\?\Volume{GUID}\`), which works in 5.1 and 7. A source ISO that was already mounted is used and left mounted.
- **D14 Independent, for review: the source ISO stays open, shared for reading only,** from the hash check to the end, so what was checked is what gets copied.
- **D15 Independent, for review: oscdimg's command line differs from the lab's.** `-bootdata:1#pEF,e,b` marks the boot entry as UEFI with no floppy emulation (the lab's `-b` writes platform 0, 1.44 MB floppy emulation: fine on Hyper-V, untested elsewhere); `-h` keeps hidden files, which oscdimg otherwise leaves out silently; `-m` lifts the size limit; the label is cut to 32 characters, oscdimg's maximum.
- **D16 Independent, for review: minimum module versions** (`ModuleVersion`), the house default; the lab scripts pin exact ones by the human's decision for them only.
- **D17 Independent, for review: no parameter is `Mandatory`,** because PowerShell would prompt. A missing one is an error, exit 1. The output folder must exist.
- **D18 Independent, for review: "the operator" is the account running the script.** Someone who elevates with another account is warned about their own desktop account.
- **D19 Independent, for review: device names** (`nul`, `con`) are refused as `name`, although the agreed key rules don't mention them.
- **D20 Independent, for review: `-WhatIf` runs every check,** the source ISO's hash included, and exits 1 if one fails.
- **D21 Independent, for review: no console messages in a session with no desktop.** That is OZOLogger's design, shared by all OZO scripts, so this script doesn't work around it; the README says to check the exit code and the log.
