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

- **D9 (agreed by the human, 2026-12-27): an `autounattend.xml` on the source ISO.** If the build names an answer file, the build is refused. "The source's file wins" would give an ISO that installs, and may erase a disk, with someone else's answers. If the build names none, the source's stays, with a warning. An answer file that arrives through `media.folders` follows the ordinary rule.
- **D10 Independent, for review: two of the build's own files for one path** are refused, because no order between them is stated.
- **D11 (agreed by the human, 2026-12-27): an ISO that already exists is exit 1,** not the lab script's "skipped", exit 0: the caller asked for an ISO and gets none.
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

Independent, for review (Pshelly, 2026-12-26, plan 3 step 2; the human was away):

- **D22 (agreed by the human, 2026-12-27): `drivers` or `removeAppx` without `edition`, on an ISO with several editions,** is refused, with the list of editions. With one edition, `edition` can be left out.
- **D23 Independent, for review: an ISO without `sources\install.wim`** (`install.esd` from the Media Creation Tool, or a split `install.swm`) is refused when the build has an image key. Exporting the edition from an `.esd` to a `.wim` would work, but no build needs it. Without image keys such an ISO still builds.
- **D24 Independent, for review: a string in `edition` is always a name and a number always an index,** so `"2"` is a name. Names ignore case. A name that two images share is refused; the index is asked for.
- **D25 (agreed by the human, 2026-12-27): an unsigned driver, or one changed after signing, fails the build.** DISM adds most of them without `-ForceUnsigned` and without an error, although 64-bit Windows won't load them (KNOWLEDGE.md), so the script reads `DriverSignature` afterwards. A driver that the source ISO already had isn't judged. A driver for another processor type isn't noticed, by DISM or by the script; the README says so.
- **D26 Independent, for review: one failing driver fails the build,** a stray `.inf` such as `autorun.inf` included. Skipping it would give an ISO that lacks something the build asked for.
- **D27 Independent, for review: a name given twice in `removeAppx`** counts once, without a warning. Names not in the image share one warning, which lists the image's packages.
- **D28 Independent, for review: the edition is always exported to a new `install.wim`** when anything changed, also from a single-edition ISO. That drops the other editions and the space that saving leaves behind. The kept edition gets index 1. When `edition` names the only edition and nothing else changes, `install.wim` stays as it is, byte for byte.
- **D29 Independent, for review: `-WhatIf` doesn't look into the source ISO,** because it would have to mount it. A wrong edition shows up only in a real build, after the hash and before the copy; the `-WhatIf` message says so.
- **D30 Independent, for review: the free-space check is new,** for all builds, and refuses. It needs the source ISO's size and the build's own folders in the work folder, and the same in the output folder; image keys add the size of `install.wim`, and 2 GB when the image is mounted (measured: about 0.6 GB). A drive that Windows can't measure, such as a network share, isn't checked.
- **D31 Independent, for review: a failed dismount is tried three times,** 5 seconds apart. If the image is still mounted, or Windows can't say, the work folder stays, and the error gives the commands to run. The warning about a work folder left by a killed build gives them too.
- **D32 Independent, for review: drivers go into the installed Windows only,** not into Windows Setup (`boot.wim`), as the key's name and the agreed page say. A computer whose disk or network Setup can't see needs more than this.

The human, 2026-12-27, from plan 3 step 3's reviews:

- **D33 (the human, 2026-12-27): the warning about leftover work folders names only folders with the script's own names,** `ozo-customize-windows-isos.` and 32 lower-case hexadecimal digits. Others are ignored without a message, because every account can create folders in Windows\Temp. Paths in the commands that a message suggests are quoted with PowerShell's own `EscapeSingleQuotedStringContent`.
- **D34 (the human, 2026-12-27): the README creates the build folder closed,** with OZOFiles' `New-OZODirectoryWithSecurity`, which stops if the folder exists, instead of closing it afterwards with `icacls`.
- **D35 (the human, 2026-12-27): links in the source ISO's path stay allowed** (THREAT-MODEL.md, "Noted, no change").

Independent, for review (Pshelly, 2026-12-27, plan 3 step 3):

- **D36 Independent, for review: the name check in D33 is exact,** capitals included, because the script only ever writes lower-case digits.
- **D37 Independent, for review: no CHANGELOG entry for D33 and D34.** 0.1.0 isn't released, and its one row lists features; nobody has a version without these fixes.

Plan 3 step 3, the documentation pass (2026-12-27):

- **D38 (house rule; the human's instruction, 2026-12-27): the first version is 1.0.0,** not 0.1.0, which was a placeholder and never released.
- **D39 Independent, for review: "Moving from OWIC" compares with OWIC 0.1.0,** its only release, not with the unreleased 0.2.0 in the repo. It says plainly that 0.1.0 never added drivers or removed AppX packages (checked in the code at tag `v0.1.0`: it reads two properties that don't exist; OWIC's public changelog says so too), because people who move get a different ISO.
- **D40 Independent, for review: the page says not to reuse `C:\Imaging`,** because every account can usually change a folder made directly under `C:\`. It gives the reason in general terms and doesn't name OWIC's open H1. Leaving it out would send people's old, open folder into a new build.
- **D41 Independent, for review: the page suggests a `robocopy` command in the answer file** for the logo, icon and wallpaper, which have no key. The page says that this exact command is untested.
- **D42 Independent, for review: Lawra's README text is in as she wrote it:** the warranty sentence, "Trademarks", "Sharing a built ISO" and the credit "directed this work" (the human's rule of 2026-12-21). Left out: her optional sentence that this project is based on OZO Lab Customize ISOs, and the thanks to Sonic, which the human must decide.
