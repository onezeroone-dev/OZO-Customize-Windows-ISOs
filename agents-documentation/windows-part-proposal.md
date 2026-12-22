# Proposal: the `windows` part of `build.json`

Status: **proposal** (Pshelly, 2026-12-22, ISO customizers plan step 4a).
Nothing here is implemented; the validator still accepts any object as
`windows`. The questions at the end are for the human to answer; the rest is
for the consultant and the reviewers (DeBrA for the schema, Linny for Windows
Setup behaviour, PaulBlart for the trust boundaries, Snakey for the shared
corpus).

Abbreviations: **OWIC** is OZO-Windows-Installer-Customizer, the tool this
one replaces; **H1** to **H12** are the human's answers in the ISO
customizers plan (`claude/plans/ozo-systems-automation-iso-customizers-plan-1.md`
in Orchestrator, "The human's answers").

Ground rules carried over from `contract/errors.md`: ordinal comparison,
lengths in UTF-8 bytes, ASCII patterns that must match the whole value, and
the same gating rules (a value with an error isn't looked into, and neither
are unknown or wrong-case keys). Every build-folder path is relative and
inside the build folder (H9).

## Shape

```json
{
  "schemaVersion": 1,
  "kind": "windows",
  "name": "windows-11-pro-xps-9530",
  "volumeId": "WIN11_PRO_XPS",
  "source": { "verify": "sha256", "sha256": "<64 hex>", "file": "iso/Win11_24H2_English_x64.iso" },
  "windows": {
    "media": {
      "answerFile": "Autounattend.xml",
      "oem": "oem",
      "folders": [ { "path": "OZO AD Lab", "target": "/OZO AD Lab" } ],
      "boot": ["uefi"],
      "bootPrompt": true
    },
    "image": {
      "edition": "Windows 11 Pro",
      "drivers": ["drivers/dell-xps-15-9530"],
      "removeAppx": ["Microsoft.BingNews", "Microsoft.GetHelp"]
    }
  }
}
```

There are two sections because they are two different jobs with different
costs. **`media`** changes files on the ISO: cheap, with no DISM and no
elevation beyond mounting the ISO. **`image`** services `sources/install.wim`
with DISM (export, mount, add drivers, remove packages, commit). A build that
only adds an answer file never mounts a WIM.

### Keys

| Place | Key | Type | Required | Default | Notes |
|---|---|---|---|---|---|
| root | `windows` | object | yes, for `kind: windows` | | Under rule 5, a build's own part is already `BJ-MISSING-KEY` when it is absent; the validator reports that today. |
| `windows` | `media` | object | no | no media changes | |
| `windows` | `image` | object | no | `install.wim` copied unchanged, every edition kept | |
| `media` | `answerFile` | build-folder **file** path | no | none | Copied to the media root as `autounattend.xml` (Windows Setup's search name; the media is read without regard to case). |
| `media` | `oem` | build-folder **folder** path | no | none | Copied to `sources/$OEM$` on the media, so Setup copies `$$` to `%WINDIR%` and `$1` to the system drive. Replaces OWIC's logo, icon and wallpaper handling without mounting the WIM. **Inferred** from Microsoft's `$OEM$` documentation; Linny or a live test must confirm it on Windows 11 24H2 media installs before it is relied on. |
| `media` | `folders` | array of `{path, target}`, at most 32 | no | `[]` | `path`: build-folder folder path; `target`: a media folder (pattern below). The folder's contents go to `target`. |
| `media` | `boot` | array of `bios`, `uefi`, at least 1, unique | no | `["uefi"]` | Today both OWIC and the lab build UEFI only (`-b efisys.bin`). `bios` adds the El Torito BIOS entry (`etfsboot.com`, `-bootdata:2#...`). |
| `media` | `bootPrompt` | boolean | no | `true` | `true`: `efisys.bin` ("Press any key to boot from CD or DVD", today's behaviour); `false`: `efisys_noprompt.bin`. |
| `image` | `edition` | string (name) or integer (index) | yes | | Exported alone to a new `install.wim` (as both tools do today). Name: matched **ordinally** against `ImageName` at build time; index: 1 to 99. |
| `image` | `drivers` | array of build-folder folder paths, at most 32, unique | no | `[]` | `Add-WindowsDriver -Recurse` per folder. No `-ForceUnsigned` (deliberately not offered). |
| `image` | `removeAppx` | array of strings, at most 128, unique | no | `[]` | Provisioned packages to remove, by `DisplayName`. |

### Value rules

| Value | Length (UTF-8 bytes) | Pattern |
|---|---|---|
| `edition` as a name | 128 | `[A-Za-z0-9](?:[A-Za-z0-9 ._()+-]{0,126}[A-Za-z0-9.)])?` (covers "Windows Server 2025 Datacenter (Desktop Experience)") |
| `edition` as an integer | | `-?(0\|[1-9][0-9]*)` then 1 to 99 by lexeme (`BJ-RANGE`) |
| `removeAppx[]` | 128 | `[A-Za-z0-9][A-Za-z0-9.-]{0,127}` (`Microsoft.windowscommunicationsapps` is real, so lower case stays allowed) |
| media `target` | 520 | `(?:/[A-Za-z0-9_](?:[A-Za-z0-9._ -]{0,62}[A-Za-z0-9_-])?){1,8}` (the build-folder segment rule, so `OZO AD Lab` fits; no `$`, so nobody can write `$OEM$` by hand) |

### The folder-path type (drivers, `$OEM$`, media)

A **build-folder folder path** has the same lexical rules as a build-folder
file path (empty or over 255 bytes, `BJ-PATH-ABSOLUTE`, `BJ-PATH-TRAVERSAL`,
`BJ-PATH-DEVICE`, then the rest of `BJ-PATH-CHARS`), so it is always inside
the build folder (H9: drivers must be inside, no exception). One extra
lexical rule: the path `.` is not allowed (the whole build folder would carry
`build.json` and the answer file onto the image).

Phase 3 for a folder path:

1. walk to it segment by segment, as for a file (`BJ-FILE-NOT-FOUND`,
   `BJ-FILE-LINK`); the last segment must be a folder: **`BJ-NOT-FOLDER`** (new)
   when it is a file;
2. then walk the whole tree below it, without following anything: any
   reparse point is `BJ-FILE-LINK`, anything that is neither a file nor a
   folder is `BJ-FILE-NOT-REGULAR`, both at the folder path's pointer (one
   pair per path, however many offenders; the message names the first);
3. names inside the tree are not pattern-checked, because driver packs use
   any name NTFS allows; nor are they checked for siblings that differ only
   in ASCII case, because NTFS doesn't allow those anyway.

A file path that names a folder stays `BJ-FILE-NOT-REGULAR` (today's rule).

### Cross-field rules

- **Reserved media targets** (`BJ-RESERVED-TARGET`), compared **ASCII
  case-folded** because Windows reads the media without regard to case (unlike
  the Linux initrd targets, which are ordinal): `/autounattend.xml`, `/sources`
  and everything below it (`install.wim`, `boot.wim`, `$OEM$`), `/boot`,
  `/efi`, `/bootmgr`, `/bootmgr.efi`, `/setup.exe`. A folder target equal to
  or below another item's target is `BJ-DUPLICATE-ITEM` (same "earlier items
  with no error" rule as `extraFiles`).
- **Duplicates** (`BJ-DUPLICATE-ITEM`): `drivers` ordinal on the path;
  `removeAppx` **ASCII case-folded** (see the questions: OWIC matched without
  regard to case); `boot` ordinal, as in the Linux part.
- **Clashes with the source ISO's own files** can only be seen at build time:
  an engine rule, not a `BJ-` code (see the questions).
- No `BJ-NOT-FOR-IMAGE` equivalent is needed: there is one Windows adapter.

### New codes and pointers

| Code | Rule | Pointer |
|---|---|---|
| `BJ-NOT-FOLDER` | A folder path names a file. | the path |
| (reused) `BJ-TYPE`, `BJ-PATTERN`, `BJ-RANGE`, `BJ-COUNT`, `BJ-ENUM`, `BJ-DUPLICATE-ITEM`, `BJ-RESERVED-TARGET`, `BJ-PATH-*`, `BJ-FILE-*` | As in errors.md. `edition` of any other type (boolean, array, a number with a fraction) is `BJ-TYPE`. | the value |

Pointers, for the record: `/windows/media/answerFile`, `/windows/media/oem`,
`/windows/media/folders/3/target`, `/windows/image/edition`,
`/windows/image/drivers/0`, `/windows/image/removeAppx/12`.

Engine codes (step 4c names them; listed so the boundary is clear):
`ENG-EDITION-NOT-FOUND` (no `ImageName` equal, or no such index),
`ENG-DRIVER` (DISM refused a driver folder), `ENG-MEDIA-CLASH` only if the
human chooses to fail on a clash.

## How OWIC 0.2.0 maps onto it (the converter, H9)

| OWIC job key | `build.json` | Note |
|---|---|---|
| `Enabled` | (none) | One build folder per job; the converter skips or reports disabled jobs. |
| `Name` | (none; the message only) | Free text with spaces; doesn't fit `name`. |
| `OSName`, `Version`, `Edition` | `image.edition` = `"<OSName> <Version> <Edition>"` | Exactly OWIC's `IndexName`. |
| `Feature`, `Build` | `name` = lower-cased `ozo-<OSName>-<Version>-<Edition>-<Feature>-<Build>`, spaces to `-` | OWIC's output was `OZO-Windows-11-Pro-24H2-000.iso` next to the source ISO; `name` must be lower case, and `-OutputPath` decides the folder. A visible change (question). |
| `Files.answerPath` | `media.answerFile` = `Autounattend.xml` | The file must be inside the build folder. |
| `Files.sourceISOPath` | `source` `{verify: sha256, sha256: <computed>}`, no `file` | The converter hashes the ISO; the operator supplies it with `-SourcePath`, or copies it in and adds `file`. |
| `Files.logoPath`, `iconPath`, `wallpaperPath` | `media.oem` = `oem`, files in `oem/$$/System32/OEM/` named as the answer file names them | OWIC read the names from the answer file at build time; with `$OEM$` the operator places them once. |
| `Drivers[]` | `image.drivers[]` = `drivers/<leaf>` | Absolute folders outside the build folder are not allowed (H9). |
| `removeAppxProvisionedPackages[]` | `image.removeAppx[]` | Case-insensitive in OWIC (`-Contains`). |
| `Paths.TempDir`, `Paths.OscdimgPath` | (none) | Tool settings, never in `build.json` (`BJ-UNKNOWN-KEY`). |
| `-NoCleanup` | (none) | A tool switch, if kept. |

## How OZO-Lab-Customize-ISOs maps onto it (step 5a)

| Lab behaviour | `build.json` |
|---|---|
| Builds `OZO-AD-Lab-Windows-Client.iso` / `-Server.iso` | `name`: `ozo-ad-lab-windows-client` (the lab renames the output to its fixed file name; H10 keeps the lab's names) |
| `Builds\Windows Client\Autounattend.xml` | `media.answerFile`: `Autounattend.xml` |
| The `OZO AD Lab` scripts folder copied to the media root | `media.folders`: `[{ "path": "OZO AD Lab", "target": "/OZO AD Lab" }]` |
| Index 1 (client) / 2 (server) of the evaluation ISO | `image.edition`: `1` / `2` |
| Evaluation ISO downloaded by Implement-Prerequisites | `source`: `sha256` of the pinned evaluation ISO, supplied with `-SourcePath` |
| UEFI only, `efisys.bin` (the "press any key" prompt the README warns about) | `media.boot`: `["uefi"]`, `media.bootPrompt`: `true` (unchanged), or `false` if the human wants the prompt gone |
| Volume label from the ISO's label argument | `volumeId` |
| The ISO's file wins on a name clash | the engine's clash rule (question 4) |

## Corpus cases to add (windows column; `windowsPartPending` then goes)

Valid: `windows-minimal` (`"windows": {}`, if allowed), `windows-owic-equivalent`,
`windows-lab-client`, `windows-lab-server`, `windows-edition-index`,
`windows-edition-name-parentheses`, `windows-bios-and-uefi`, `windows-no-prompt`,
`windows-media-only`.

Invalid: `windows-part-missing`, `windows-part-not-object`, `windows-unknown-key`,
`windows-media-key-case`, `edition-missing`, `edition-boolean`, `edition-float`,
`edition-zero`, `edition-100`, `edition-huge` (5000 digits), `edition-name-trailing-newline`,
`edition-name-kelvin`, `drivers-absolute`, `drivers-unc`, `drivers-traversal`,
`drivers-dot`, `drivers-duplicate`, `drivers-too-many`, `removeappx-bad-chars`,
`removeappx-duplicate-case`, `media-target-reserved-sources`, `media-target-autounattend-case`,
`media-target-nested-duplicate`, `media-target-dollar`, `boot-empty-windows`,
`bootprompt-string`, `answer-file-absolute-windows`.

Disk: `windows-driver-folder-missing`, `windows-driver-is-file` (`BJ-NOT-FOLDER`),
`windows-oem-wrong-case`, `windows-answer-file-is-folder`. Links inside a folder
tree stay unit tests (errors.md, "Disk rules").

## Questions for the human

Each question changes what operators see or do. The design above already
uses the recommended option, so a different answer changes the design too.
Every question says what is being decided, the options, Pshelly's
recommendation and what each option costs.

### 1. Is the `windows` part required for `kind: windows`?

- **Deciding:** what the smallest valid Windows `build.json` is.
- **Option A (recommended):** `windows` is required, as `linux` is for Linux
  builds, but `media` and `image` inside it are both optional. So
  `"windows": {}` is valid: it re-masters the ISO under a new name and
  volume ID and changes nothing else.
- **Option B:** also require `media.answerFile`, since every build so far
  has one.
- **Cost:** with A, a build that leaves out its answer file is still valid,
  and nothing warns that it was forgotten. With B, a build can't re-master
  an ISO without an answer file, and the corpus loses its `windows-minimal`
  case.

### 2. What is the default boot prompt?

- **Deciding:** the value of `media.bootPrompt` when a build leaves it out.
  A build can always set the other value.
- **Option A (recommended):** `true`, the "Press any key to boot from CD or
  DVD" prompt (`efisys.bin`), as both OWIC and the lab build today.
- **Option B:** `false`, no prompt (`efisys_noprompt.bin`).
- **Cost:** with A, the lab keeps the key press its README lists as a known
  limitation, unless the lab's build folders set `false`. With B, every
  build that doesn't set the key boots differently from today.

### 3. Is BIOS boot on by default?

- **Deciding:** the default of `media.boot` when a build leaves it out.
- **Option A (recommended):** `["uefi"]`, today's behaviour in both tools;
  a build adds `bios` to get the El Torito BIOS entry as well.
- **Option B:** the proposal names no other option; the obvious one is a
  default that includes `bios`.
- **Cost:** with A, nothing changes for today's builds, and a build for a
  BIOS-only machine must ask for `bios`. With B, every ISO gains a BIOS boot
  entry that today's tools don't write.

### 4. What happens when a media folder file clashes with a source ISO file?

- **Deciding:** what the build does when a file from `media.folders` has
  the same path as a file already on the source ISO. This can only be seen
  at build time, so it is an engine rule, not a `BJ-` code. Today the lab
  lets the ISO's file win, silently.
- **Option A (recommended):** the ISO's file wins, and the result carries a
  warning.
- **Option B:** the build fails (`ENG-MEDIA-CLASH`).
- **Option C:** the operator's file wins.
- **Cost:** with A, the operator's file is left out and only the warning
  says so. With B, a build stops over a clash the operator may not care
  about. With C, an operator's file can replace one of the ISO's own files
  (the reserved targets still protect `/sources`, `/boot`, `/efi` and
  Setup's own files).

### 5. How are `removeAppx` names matched?

- **Deciding:** two things. First, how a listed name is matched against a
  package's `DisplayName`, and how duplicates in the list are found.
  Second, what happens when a listed package isn't in the image.
- **Matching, option A (recommended):** ASCII case-insensitive at build
  time, and ASCII case-folded duplicates, as OWIC matched without regard to
  case; converted OWIC lists keep working.
- **Matching, option B:** ordinal (exact) matching, as the contract compares
  everywhere else.
- **Missing package, option A (recommended):** a warning; OWIC logged it and
  went on.
- **Missing package, option B:** the proposal names no other option; the
  obvious one is to fail the build.
- **Cost:** matching A makes `removeAppx` the one place where the contract
  isn't ordinal; matching B breaks converted OWIC lists whose case differs
  from the image's. A missing-package warning means a misspelt name leaves
  the package in the image, with only the warning to say so; failing the
  build stops builds whose lists name a package that a newer image no
  longer has.

### 6. Accept the new output file name for converted OWIC jobs?

- **Deciding:** whether to accept a visible change for people converting
  OWIC jobs, and to state it in the converter's help and the CHANGELOG.
- **What changes:** `name` must be lower case, so a converted job writes
  `ozo-windows-11-pro-24h2-000.iso` instead of
  `OZO-Windows-11-Pro-24H2-000.iso`, and writes it into `-OutputPath`
  instead of next to the source ISO.
- **Recommended:** accept it and state it in the converter's help and the
  CHANGELOG. The proposal names no alternative: the lower-case rule for
  `name` is already in the contract.
- **Cost:** on NTFS the case difference rarely matters, but scripts that
  look for the old name in the old folder break.

### 7. What does the converter write?

- **Deciding:** how far the OWIC converter goes. H9 says it "only creates a
  new, empty build folder".
- **Option A (recommended):** it writes `build.json` and the folder layout
  (`drivers/<leaf>/`, `oem/$$/System32/OEM/`), and its output lists the
  files the operator must copy in (answer file, drivers, logo, icon,
  wallpaper). It copies nothing.
- **Option B:** it copies those files in too.
- **Cost:** with A, the operator copies the files by hand, and the build
  folder isn't usable until they do. With B, the converter does more than
  H9's "new, empty build folder" and copies whole driver folders.

### 8. Should the OEM logo, icon and wallpaper go through `$OEM$`?

- **Deciding:** how OEM branding files reach the installed system.
- **Option A (recommended):** `media.oem`. The operator places the files
  once in `oem/$$/System32/OEM/`, named as the answer file names them, and
  Windows Setup copies them from `sources/$OEM$` on the media.
- **Option B:** OWIC's way: mount the WIM, read the answer file for the
  file names, and copy the files into the image.
- **Cost:** A is simpler and doesn't need `image`, but the operator places
  the files by hand once, and it depends on Setup honouring
  `sources/$OEM$` on media installs. That is inferred from Microsoft's
  documentation and not yet verified; Linny or a live test must confirm it
  on Windows 11 24H2 before it is relied on. B needs DISM and a mounted WIM
  even for a build that changes nothing else in the image.
