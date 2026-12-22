# Proposal: the `windows` part of `build.json`

Status: **proposal** (Pshelly, 2026-12-22, ISO customizers plan step 4a).
Nothing here is implemented; the validator still treats `windows` as any
object. The questions at the end are the human's to answer; the rest is for
the consultant and reviewers (DeBrA for the schema, Linny for Windows Setup
behaviour, PaulBlart for the trust boundaries, Snakey for the shared corpus).

Ground rules carried over from `contract/errors.md`: ordinal comparison,
UTF-8 byte lengths, full-match ASCII patterns, the same gating rules (a value
with an error isn't looked into; unknown and wrong-case keys aren't looked
into), every build-folder path relative and inside the build folder (H9).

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

Two sections because they are two different jobs with different costs:
**`media`** changes files on the ISO (cheap, no DISM, no elevation beyond
mounting), **`image`** services `sources/install.wim` (DISM: export, mount,
add drivers, remove packages, commit). A build that only adds an answer file
never mounts a WIM.

### Keys

| Place | Key | Type | Required | Default | Notes |
|---|---|---|---|---|---|
| root | `windows` | object | yes, for `kind: windows` | | Rule 5 already says the own part is `BJ-MISSING-KEY` when absent; the validator does that today. |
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
3. names inside the tree are not pattern-checked (driver packs hold any
   name NTFS allows), but a name that differs only in ASCII case from a
   sibling is impossible on NTFS anyway.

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
| ISO's file wins on a name clash | the engine's clash rule (question 4) |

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

Each changes what operators see or do; the proposal above uses the first
option.

1. **Is `windows` required for `kind: windows`?** Proposed: yes (as `linux`
   is for Linux), with `media` and `image` both optional, so `"windows": {}`
   re-masters the ISO under a new name and volume ID. Alternative: require
   `media.answerFile`, since every build so far has one.
2. **Default boot prompt.** Proposed: keep "Press any key" (`bootPrompt:
   true`) as both tools do today. The lab's README lists the key press as a
   known limitation; `false` would remove it for the lab.
3. **BIOS boot.** Proposed: default `["uefi"]` (today's behaviour), `bios`
   opt-in.
4. **A media folder file that clashes with a file of the source ISO.** The lab
   today lets the ISO's file win silently. Proposed: the ISO wins and the
   result carries a warning. Alternatives: fail the build, or let the
   operator's file win.
5. **`removeAppx` matching.** OWIC matched `DisplayName` without regard to
   case; the contract compares ordinally everywhere. Proposed: ASCII
   case-insensitive match at build time (so converted OWIC lists keep
   working) and ASCII case-folded duplicates. Also: a listed package that
   isn't in the image: proposed a warning (OWIC logged it and went on).
6. **OWIC output file name.** `name` is lower case, so a converted job
   writes `ozo-windows-11-pro-24h2-000.iso`, not
   `OZO-Windows-11-Pro-24H2-000.iso`, into `-OutputPath` instead of next to
   the source ISO. On NTFS the case difference rarely matters, but scripts
   that look for the old name in the old folder break. State it in the
   converter's help and the CHANGELOG?
7. **What the converter writes (H9 says "only creates a new, empty build
   folder").** Proposed: it writes `build.json` and the folder layout
   (`drivers/<leaf>/`, `oem/$$/System32/OEM/`) and lists, in its output, the
   files the operator must copy in (answer file, drivers, logo, icon,
   wallpaper); it copies nothing. Alternative: it copies them too.
8. **OEM logo, icon and wallpaper via `$OEM$`** instead of mounting the WIM
   and reading the answer file for their names (OWIC). Simpler and
   independent of `image`, but the operator places the files by hand once,
   and it depends on Setup honouring `sources/$OEM$` on media installs
   (Inferred; to verify live).
