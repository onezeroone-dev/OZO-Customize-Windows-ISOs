# build.json validation: error codes and reporting rules

Staging draft (step 3 of the ISO customizers plan), revision 2. Normative
for both hand-written validators: the Python engine (standard library only,
3.12+) and the PowerShell tools (Windows PowerShell 5.1 and PowerShell 7).
Where `build.schema.json` and this file differ, this file wins; the schema
is documentation and a test-time oracle.

**The contract:** for the same input, both validators report the same set of
`(code, pointer)` pairs in the same order. Message wording is free.

## Output

- Every error is a pair: a **code** from the tables below and a **pointer**,
  an RFC 6901 JSON Pointer into the decoded document (`""` is the whole
  file; `/` in a key is written `~1` and `~` is written `~0`; array items by
  zero-based index).
- **All errors are reported**, not only the first, within the phase that
  failed (see "Phases"). Duplicate pairs are reported once.
- **Order:** sort by the pointer's UTF-8 bytes, compared byte by byte
  (shorter first when one is a prefix of the other), then by code, compared
  as ASCII. So `/linux/extraFiles/10` comes before `/linux/extraFiles/2`.
  - Python: `sorted(errors, key=lambda e: (e.pointer.encode("utf-8"), e.code))`.
  - PowerShell: compare `[Text.Encoding]::UTF8.GetBytes()` arrays; don't
    use `Sort-Object` on the strings (culture-aware, case-insensitive) and
    don't rely on `[StringComparer]::Ordinal` (UTF-16 order differs from
    UTF-8 order once a key holds characters above U+FFFF).
- The engine's `--json` result carries the first error's code in `code`
  (`spec/parameters.json`); the full list goes to standard error.

## Comparing and measuring strings

These two rules apply everywhere in this file.

- **Ordinal comparison.** Every comparison of keys, enum values, reserved
  words, device names and duplicate items is ordinal: code point by code
  point, nothing ignored, nothing folded. Where a rule says "ASCII
  case-folded", fold only `A`-`Z` to `a`-`z`, by hand, and compare the
  results ordinally.
  - Python's `==`, `in` on a `set` or `dict`, and `str` sorting are ordinal.
    Never use `str.lower()`, `str.casefold()` or `str.upper()` for these
    rules (they fold U+212A KELVIN SIGN to `k`, U+017F LONG S to `s`, U+0130 to
    `i` plus U+0307).
  - PowerShell: use `[String]::Equals($a, $b, [StringComparison]::Ordinal)`,
    `[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)`
    or `[Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)`.
    **Never** `-eq`, `-ceq`, `-in`, `-contains`, `switch` or `@{}` for these
    rules: they compare with the current culture, which ignores U+00AD SOFT
    HYPHEN (`"na$([char]0xAD)me" -ceq "name"` is true; Pshelly) and, case-insensitively, folds
    U+212A to `k`. `ToLowerInvariant()` and `ToUpperInvariant()` fold
    non-ASCII too; hand-roll the ASCII fold (for `BJ-KEY-CASE` and the
    case-folded rules below).
- **Lengths are UTF-8 bytes.** Every length limit in this file counts the
  value's **UTF-8 bytes**: Python `len(s.encode("utf-8"))`, PowerShell
  `[Text.Encoding]::UTF8.GetByteCount($s)`. Never `len(s)` (code points) or
  `$s.Length` (UTF-16 units): the three disagree once a value holds
  non-ASCII text (corpus case `invalid/path-utf8-bytes.json`). Patterns
  whose classes are ASCII-only count the same either way.

## Phases

Each phase runs only if the earlier ones found nothing.

| Phase | Needs | Reports |
|---|---|---|
| 0. Build file | the folder | `BJ-NO-BUILD-FILE`, or `BJ-FILE-LINK` / `BJ-FILE-NOT-REGULAR` at `""` for build.json itself |
| 1. Bytes and JSON | the bytes | exactly one error, except `BJ-DUPLICATE-KEY`, which lists every duplicate |
| 2. Structure | the decoded document | every error, with the gating rules below |
| 3. Disk | the folder | every error |

Phase 0 and 3 run only when validating a folder. A validator must also offer
a content-only entry point (phases 1 and 2 on given bytes): the corpus uses
both (`mode` in `corpus/expected.json`).

**Original folder, then staged copy.** Each tool runs phases 0 to 3 on the
operator's original build folder **before** staging it, and again on the
staged copy. The first run reports links clearly (`BJ-FILE-LINK`); the
second guards against changes made while copying. Staging drops links
(robocopy `/XJ /SL` skips junctions), so on the staged copy a linked file or
folder is simply missing and would show up only as `BJ-FILE-NOT-FOUND`.

## Phase 1: bytes and JSON

Checked in this order; the first that fails is the only error (pointer `""`):

| Code | Rule |
|---|---|
| `BJ-TOO-LARGE` | More than 65536 bytes (BOM included). Read at most 65537 bytes. |
| `BJ-ENCODING` | After removing **one** leading UTF-8 BOM (`EF BB BF`), the bytes are not strict UTF-8: invalid bytes, overlong forms, encoded surrogates (`ED A0 80`), UTF-16. Decode the whole file before parsing. Python: `bytes.decode("utf-8")` (strict), never `utf-8-sig`, which would also eat a second BOM's meaning. PowerShell: `New-Object Text.UTF8Encoding($false, $true)` (throws on invalid bytes); `Get-Content` and 5.1's default encodings don't. |
| `BJ-TOO-DEEP` | Nesting depth over 16. Measured before parsing on the decoded text: scan left to right; outside strings, add 1 for `[` or `{` and subtract 1 for `]` or `}` (never below 0); the depth is the highest count. A string starts at `"`; inside it, a `\` and the character after it are skipped, and the string ends at the next `"`; an unterminated string runs to the end. The root object is depth 1. |
| `BJ-SYNTAX` | No JSON value starts at the first non-whitespace character, or the value inside an array or object breaks RFC 8259: empty file; comments; trailing commas; single quotes; `NaN`, `Infinity`; unescaped control characters in strings; leading zeros inside an array or object (`[01]`); a second BOM (U+FEFF is not whitespace); a `\u` escape that leaves an unpaired surrogate (`"\ud800"`). Whitespace is only space, tab, LF and CR. |
| `BJ-TRAILING-DATA` | The root value ends where the longest valid JSON value prefix ends (as Python's `JSONDecoder.raw_decode` decides); anything after it but whitespace is trailing data: a second document, text, a NUL. So at the root, `01`, `truex` and `1.` are `BJ-TRAILING-DATA` (the value is `0`, `true`, `1`), while inside a container the same text is `BJ-SYNTAX`. |
| `BJ-DUPLICATE-KEY` | An object has the same key twice, compared after decoding escapes (`"name"` and `"n\u0061me"` are the same key) and ordinally. Reported at the key's pointer, every duplicate in the file, sorted; then stop: the document's meaning is ambiguous. |

So a file with both a syntax error and a duplicate key reports `BJ-SYNTAX`,
and an unpaired-surrogate escape in the root value is `BJ-SYNTAX` even when
trailing data follows it.

Notes for implementers:

- **Python:** `json.JSONDecoder(object_pairs_hook=..., parse_constant=...,
  parse_int=..., parse_float=...)` with `raw_decode` after skipping
  whitespace, then check the rest is whitespace. Have the hook return the
  pairs (don't raise in it: the hook sees inner objects first, which would
  break the ordering above), then walk the tree once for surrogates
  (`BJ-SYNTAX`) and duplicates. `parse_constant` must raise (it receives
  `NaN`, `Infinity`, `-Infinity`). `json` accepts `"\ud800"`; the walk must
  refuse it. `parse_int` must keep the lexeme (for example return an
  instance of a small class holding the string): with plain `int`, a number
  of more than 4300 digits makes `json` raise a plain `ValueError`
  (`sys.get_int_max_str_digits()`), which isn't a JSON error (corpus case
  `invalid/schema-version-5000-digits.json`).
- **PowerShell 5.1:** `ConvertFrom-Json` can't be used: it matches keys
  without regard to case, so `name`/`Name` collide or merge, and it gives no
  duplicate-key or position information. Write a small tokenizer (the
  grammar is tiny) that records keys exactly and numbers as their lexemes.
  At the root, stop at the end of the first complete value (the longest
  valid prefix), as `raw_decode` does.
- **Numbers:** keep the lexeme. An integer field accepts only
  `-?(0|[1-9][0-9]*)`; `1.0` and `1e0` are `BJ-TYPE`. Compare integers
  **by lexeme**: strip a leading `-` from `-0`, then compare the digits as a
  string with the wanted value (`"1"`); for a range, a lexeme longer than the
  limit's digits is out of range. On 5.1, `[System.Numerics.BigInteger]::Parse`
  also works. Never `[int]`, `[long]` or `[decimal]` (`[decimal]` overflows
  at about 7.9e28; corpus cases `schema-version-huge.json` and
  `schema-version-5000-digits.json`). `-0` is the integer 0.
- **Booleans are not integers.** In Python `True == 1` and
  `isinstance(True, int)`; test the type exactly.

## Phase 2: structure

### Codes

| Code | Rule | Pointer |
|---|---|---|
| `BJ-TYPE` | Wrong JSON type, including `null` anywhere (leave a key out instead) and a non-integer number for an integer field. The root must be an object. `"kind": 5` is `BJ-TYPE`, not `BJ-ENUM`. | the value |
| `BJ-SCHEMA-VERSION` | `schemaVersion` is an integer other than 1 (newer files are refused, not half-read). | `/schemaVersion` |
| `BJ-UNKNOWN-KEY` | A key the format doesn't define at that place. Tool settings (oscdimg path, staging, keyring, key, fingerprint, key URL, WSL distro) are never defined, so they land here. | the key |
| `BJ-KEY-CASE` | A key equal to a defined key under **ASCII** case folding only (`Name`, `ANSWERFILE`). Not also reported as missing. Unicode folding is wrong here: `"\u212Aind"` (KELVIN SIGN), `"\u017Fource"` (LONG S) and `"\u0130mage"` (capital I with dot) are unknown keys, and `"na\u00ADme"` (with a soft hyphen) is not `name`. | the key as written |
| `BJ-MISSING-KEY` | A required key is absent (and no `BJ-KEY-CASE` variant of it is present). | where the key would be |
| `BJ-ENUM` | A string not in the allowed set (ordinal: `"Linux"` is not `"linux"`). Includes `verify: "none"` (H5) and `method: "patch"` (H1). | the value |
| `BJ-PATTERN` | A string that fails its pattern or its length limit (UTF-8 bytes). Check the length limit **before** the pattern. Patterns are **full matches** (see below). | the value |
| `BJ-RANGE` | An integer outside its range (`timeoutSeconds` 1 to 3599). | the value |
| `BJ-COUNT` | An array with too few or too many items (`boot` at least 1; `extraFiles` and `firmware` at most 32). | the array |
| `BJ-DUPLICATE-ITEM` | `boot`, `firmware`: an item equal (ordinal) to an earlier item of the same array that had no error. `extraFiles`: a `target` equal (ordinal) to the `target` of an earlier item whose `target` had no error, whatever that item's `path` (so `/late.sh` and `/Late.sh` are no error). | the later item (for `extraFiles`, its `/target`) |
| `BJ-TOO-LONG` | `installerArgs` or `targetArgs` joined with single spaces is over 512 UTF-8 bytes (checked only when every word is valid). | the array |
| `BJ-CONFLICT` | A `source` key that doesn't belong to the form `verify` selects: `release` or `mirror` with `sha256`; `sha256` or `file` with a download method. Not value-checked. | the key |
| `BJ-KIND-NOT-SUPPORTED` | `kind` is valid but belongs to the other tool. | `/kind` |
| `BJ-WRONG-KIND-PART` | The other kind's part is present (`windows` in a `kind: linux` file, `linux` in a `kind: windows` file). | the part |
| `BJ-NOT-FOR-KIND` | `kind` is `windows` and `source.verify` is a download method: a Windows source is verified by `sha256` only (Pshelly, 4a). Both tools check it (it is an outer rule). | `/source/verify` |
| `BJ-NOT-FOR-IMAGE` | Valid on its own, but not for this `linux.image`: `firmware` other than `debian/netboot-mini`; `targetArgs` with `almalinux/boot`; a download `verify` other than the image's; a `release` form the image doesn't take. | the key |
| `BJ-RESERVED-ARG` | A kernel word whose part before the first `=`, ASCII case-folded, is `url`, `file`, `preseed/url`, `preseed/file`, `ks`, `inst.ks`, `stage2`, `inst.stage2`, `initrd` or `boot_image`: the engine sets these, or they would load a different answer file. | the word |
| `BJ-RESERVED-TARGET` | An initrd target the engine owns: `/preseed.cfg`, `/ks.cfg`, `/firmware` or below it; for `extraFiles`, also `linux.publicKey.target`. | the target |
| `BJ-PATH-ABSOLUTE` | A build-folder path that starts with `/` or `\`, or with a drive: an ASCII letter `A`-`Z` or `a`-`z` and `:` (`C:`, `C:/`, `C:\`). Covers UNC (`//`, `\\`). | the path |
| `BJ-PATH-TRAVERSAL` | A `..` segment, splitting on both `/` and `\`. | the path |
| `BJ-PATH-DEVICE` | A segment, splitting on both `/` and `\`, whose part before its first `.`, ASCII case-folded, is `con`, `prn`, `aux`, `nul`, `com0`-`com9` or `lpt0`-`lpt9` (ordinal: `co\u00ADn.cfg`, with a soft hyphen, is not a device name). So `x\con` is `BJ-PATH-DEVICE`. | the path |
| `BJ-PATH-CHARS` | Anything else wrong with a path: empty or over 255 UTF-8 bytes; `\`; `:` (alternate data streams); an empty, `.` or over-64-byte segment; a segment not matching `[A-Za-z0-9_]([A-Za-z0-9._ -]{0,62}[A-Za-z0-9_-])?` (so no leading dot, trailing dot or trailing space, no non-ASCII). | the path |

A path gets one code, decided in this order: empty or over 255 UTF-8 bytes
(`BJ-PATH-CHARS`); then `BJ-PATH-ABSOLUTE`, `BJ-PATH-TRAVERSAL`,
`BJ-PATH-DEVICE`; then the rest of `BJ-PATH-CHARS`. Build-folder paths are
`source.file`, `linux.answerFile` and `linux.extraFiles[].path`.

### Patterns

All patterns are full matches over ASCII classes, case-sensitive; no `\d`,
`\w` or `\s` (both languages make them match non-ASCII). They are written
here as bare bodies. Python: `re.fullmatch(body, s)`. PowerShell: `-cmatch`
with `'\A(?:' + body + ')\z'`; plain `-match` ignores case (and, ignoring
case, `[a-z]` matches U+212A KELVIN SIGN), and `$` in both .NET and Python
also matches before a final newline (corpus case
`invalid/name-trailing-newline.json`). Python has no `\z` before 3.14; use
`re.fullmatch`.

| Value | Length limit (UTF-8 bytes) | Pattern |
|---|---|---|
| `name` | 64 (in the pattern) | `[a-z0-9][a-z0-9._-]{0,63}` |
| `volumeId` | 32 (in the pattern) | `[A-Za-z0-9_.-]{1,32}` |
| `source.release` | 11 (in the pattern) | `[0-9]{1,3}(\.[0-9]{1,3}){0,2}`; then per image (`BJ-NOT-FOR-IMAGE`): netboot-mini `[0-9]{1,3}`, netinst `[0-9]{1,3}(\.[0-9]{1,3}\.[0-9]{1,3})?`, almalinux/boot `[0-9]{1,3}(\.[0-9]{1,3})?` |
| `source.mirror` | 256, checked before the pattern | `https://[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)*(?::[0-9]{1,5})?(?:/[A-Za-z0-9._~%+-]+)*/?` |
| `source.sha256` | 64 (in the pattern) | `[0-9a-f]{64}` |
| `linux.menu.label` | 72 (in the pattern) | `[A-Za-z0-9](?:[A-Za-z0-9 ._()/:,+-]{0,70}[A-Za-z0-9._()/:,+-])?` |
| kernel word (`installerArgs[]`, `targetArgs[]`, `publicKey.installerArg`) | 255 (in the pattern) | `[A-Za-z0-9][A-Za-z0-9._/:=,@%+\[\]-]{0,254}` (`[` and `]` for IPv6 `ip=` lines) |
| initrd target (`extraFiles[].target`, `publicKey.target`) | 520 (in the pattern) | `(?:/[A-Za-z0-9_][A-Za-z0-9._-]{0,63}){1,8}` |
| `linux.firmware[]` | 64 (in the pattern) | `[a-z0-9][a-z0-9.+-]{0,63}` |

### Keys, required and defaults

| Place | Key | Required | Default |
|---|---|---|---|
| root | `schemaVersion` | yes | |
| root | `kind` | yes | |
| root | `name` | yes | |
| root | `volumeId` | no | the source ISO's volume ID |
| root | `source` | yes | |
| root | `linux` | when `kind` is `linux` | |
| root | `windows` | step 4a decides | |
| `source` | `verify` | yes | |
| `source` | `release` | download forms | |
| `source` | `mirror` | no (download forms only) | per image (see the schema) |
| `source` | `sha256` | `sha256` form | |
| `source` | `file` | no (`sha256` form only) | the operator supplies the ISO |
| `linux` | `method` | no | `rebuild` |
| `linux` | `arch` | no | `x86_64` |
| `linux` | `boot` | no | `["bios", "uefi"]` |
| `linux` | `image` | yes | |
| `linux` | `answerFile` | yes | |
| `linux` | `installerArgs` | no | `[]` |
| `linux` | `targetArgs` | no (Debian only) | `["quiet"]` |
| `linux` | `extraFiles` | no | `[]` |
| `linux` | `firmware` | no (netboot-mini only) | `[]` |
| `linux` | `menu` | yes | |
| `linux.menu` | `label` | yes | |
| `linux.menu` | `timeoutSeconds` | no | none: wait for Enter |
| `linux` | `publicKey` | no | none |
| `linux.publicKey` | `target` | yes | |
| `linux.publicKey` | `installerArg` | no | none |
| `linux.extraFiles[]` | `path`, `target` | yes | |

### Gating: what is not checked after an error

These rules decide the exact set of errors; both validators must follow them.

1. **Root not an object:** `BJ-TYPE` at `""`, stop.
2. **schemaVersion first.** If the exact key is missing (`BJ-MISSING-KEY`),
   present only in another case (`BJ-KEY-CASE` at each variant), not an
   integer (`BJ-TYPE`) or not 1 (`BJ-SCHEMA-VERSION`), that is the only
   error. If the exact key is present and valid and a case variant is
   present too, validation carries on, and the variant is `BJ-KEY-CASE`
   among the other errors (rule 3).
3. **Keys of every object checked:** each key is exact, `BJ-KEY-CASE` or
   `BJ-UNKNOWN-KEY`. Values under unknown or wrong-case keys are never
   checked, and nothing is reported inside them.
4. **A value with an error is not looked into:** after `BJ-TYPE`, `BJ-ENUM`,
   `BJ-PATTERN` and the rest at a pointer, nothing below it is reported and
   no later cross-field rule uses it.
5. **kind:** if missing or invalid (`BJ-TYPE`, `BJ-ENUM`), neither part is
   checked at all (no `BJ-WRONG-KIND-PART`, no missing part); the outer
   keys still are. If valid but the other tool's, `BJ-KIND-NOT-SUPPORTED`
   and, again, neither part is checked. Otherwise: `BJ-WRONG-KIND-PART` for
   the other part if present; `BJ-MISSING-KEY` if the own part is absent;
   then the own part. The outer keys (`name`, `volumeId`, `source`) are
   always checked, so both tools report the same outer errors for any file,
   except rules that depend on a part (the `source` rules of rule 7 need
   `linux.image`, so the Windows tool never reports them).
6. **source:** `verify` is checked first, on its own (type, enum). With a
   valid `verify`, keys of the other form are `BJ-CONFLICT` (their values
   not checked) and the form's required key may be `BJ-MISSING-KEY`. With
   `verify` missing or invalid, each present key's value is checked on its
   own, and nothing is missing or in conflict. Then, when `kind` is valid
   and `verify` is valid: `BJ-NOT-FOR-KIND` if `kind` is `windows` and
   `verify` is a download method. Rule 6's form checks don't change when it
   fires.
7. **image-dependent rules** (`BJ-NOT-FOR-IMAGE`) run only when
   `linux.image` is valid. For `firmware` and `targetArgs` the check comes
   first; when it fires, the value isn't checked. For `source`, they run
   only when `verify` is a valid download method: first `verify` against the
   image; then, **only if `verify` had no error there** (rule 4), `release`
   against the image, and only when `release` passed its own pattern. So
   `debian/netinst` with `debian-archive-release` and `"13.1"` reports
   `BJ-NOT-FOR-IMAGE` at `/source/verify` only.
8. **Arrays:** each item is checked; `BJ-DUPLICATE-ITEM` compares only
   with earlier items that had no error. `BJ-COUNT` on an array means its
   items aren't checked.
9. **extraFiles targets:** after the pattern, the reserved set; then
   `publicKey.target` (only if that target is itself valid); then
   duplicates. A `target` with any of these errors doesn't join the set of
   seen targets: two items that both name `publicKey.target` are two
   `BJ-RESERVED-TARGET`, not a duplicate.

## Phase 3: disk

Runs on the build folder for each build-folder path; it runs only when
phase 2 found nothing, so every path has passed the lexical rules. Each tool
runs it on the original folder and on the staged copy (see "Phases").

| Code | Rule | Pointer |
|---|---|---|
| `BJ-NO-BUILD-FILE` | The folder has no entry named exactly `build.json` (found by listing the folder; on Windows `Build.json` would open anyway). | `""` |
| `BJ-FILE-NOT-FOUND` | A segment of the path isn't an entry of its folder with **exactly that case** (list the folder; don't trust `Test-Path` or `os.path.exists` on a case-insensitive file system, because the engine later reads a case-sensitive copy in WSL), or a folder on the way is a file. | the path |
| `BJ-FILE-NOT-REGULAR` | The path names a folder, device, FIFO or socket. | the path |
| `BJ-FILE-LINK` | The file, or any folder on the way, is a symbolic link, junction or other reparse point (Linux `lstat`; Windows `FileAttributes.ReparsePoint` on each segment). Also at `""` for build.json itself. | the path |
| `BJ-FILE-OUTSIDE` | The resolved path isn't under the resolved build folder (full path plus separator prefix). Unreachable after the lexical and link rules; kept as a second guard. | the path |

Walk each path one segment at a time from the build folder; the first
failing check decides its code.

### Disk rules in the corpus, and in unit tests

`corpus/disk/<case>/` folders are build folders committed to Git:
missing file, wrong case, a folder instead of a file, a path through a file,
a missing `source.file`, `Build.json`, and a lexical error that hides a
missing file. **Links can't be committed portably** (Git on Windows doesn't
create symbolic links by default, and can't store junctions), so
`BJ-FILE-LINK` and `BJ-FILE-OUTSIDE` are **validator unit tests** that build
their trees at test time:

- symbolic link to a file inside and outside the folder (Linux: `os.symlink`;
  Windows: skip with the reason when the account can't create them);
- a junction as a folder on the way (Windows only: `New-Item -ItemType
  Junction`). **Python tests on Windows:** `stat.S_ISLNK` and
  `os.path.islink` miss junctions; use `os.path.isjunction` (3.12+) or
  `os.lstat(p).st_reparse_tag` (non-zero for any reparse point);
- build.json itself a link;
- a hard link needs no rule: it is an ordinary file and the staged copy
  holds its content.

## Codes outside this file

- **Engine codes** (`ENG-` prefix) are for run-time failures that aren't
  about `build.json`'s content or the build folder's files, such as
  `ENG-BUILD-PATH` and `ENG-SOURCE-CONFLICT` (`spec/parameters.json`,
  `engineCodes`). The rest are defined in step 4c.
- **Front-end codes** (`FE-` prefix) are reserved for the PowerShell front
  end's own failures (WSL missing, version mismatch); the engine never
  writes one.

## Codes are stable

A code, once released, keeps its meaning. New rules get new codes; a
retired rule's code is never reused. Message wording may change in any
release and is not part of the contract.
