# Threat model

How this file is used: `~/Git/Orchestrator/claude/knowledge/security-reviews.md`.
Risks accepted for every software project:
`~/Git/Orchestrator/claude/knowledge/accepted-risks.md`.

Agreed with the human: 2026-12-27. Written by PaulBlart. Last security review: 2026-12-27 (plan 3, round 2; M1 fix verified, L3 closed in the README).

**Inherits from:** none

**Tier:** Published: other people install it from the PowerShell Gallery, and it always runs as an administrator.

## Worth protecting

- **What the ISO installs.** The operator trusts a built ISO to install the Windows they chose, with only their own changes, on a machine, as SYSTEM.
- **The answer file,** in the build folder, the work folder and the finished ISO. It can hold passwords and product keys.
- **The machine that runs the script,** because the script runs as an administrator.

## In scope

- **Another ordinary account on the same machine,** before, during and after a build, where the script's own choices or the README's steps give it a way in: to change what goes into the ISO, to read the answer file, or to make the script or the operator do something as an administrator.
- **Someone who can swap or change the source ISO,** but not the hash in `build.json`. The script downloads nothing; it must use only an ISO that matches the hash.
- **Someone who sends a change to this repo or its Gallery packages,** the OZO modules it needs included.

## Out of scope

- **The author of a build folder.** They are trusted: they decide what runs on the installed machine. The checks on `build.json` catch mistakes.
- **A bad source ISO whose hash the operator put in `build.json`.** The script can't tell; the README says to compare the hash with Microsoft's.
- **Microsoft's own tools, images and signing being compromised:** the ADK, DISM and signed drivers.
- **Anyone who gets hold of a built ISO.** They can read all of it; the README tells operators to keep it safe.
- **Folders the operator chose where another account can write,** if they didn't follow the README. The script has no default folders; it warns, and builds.
- **Code already running as the operator, not elevated.** Microsoft doesn't treat User Account Control as a security boundary ([servicing criteria](https://www.microsoft.com/en-us/msrc/windows-security-servicing-criteria)).
- **What Windows Setup does after it starts.** The answer file and Windows decide that.

## Safety mechanisms

- The checks on `build.json`: keys, types, paths, links and device names.
- Never replacing an ISO, and refusing a source ISO that has its own answer file when the build names one (D9, D11).
- The checks on editions and driver signatures (D22, D25): they find a wrong or damaged driver, not a hostile one.
- The free-space check, the dismount retries, and never deleting a work folder that could still be in use.
- The "press any key" prompt when a computer starts from the ISO.

## Accepted risks

None yet.

## Noted, no change

- **The source ISO's path may lead through a junction or symbolic link,** unlike the paths in `build.json` (the human, 2026-12-27). Refusing links would refuse ISOs that people reach that way today. The hash is checked at every build, and the script warns when another account can change the source ISO.
