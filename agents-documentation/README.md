# OZO-Customize-Windows-ISOs: agent documentation

Customizes Windows installer ISOs from a build folder described by `build.json`
(answer file, edition, drivers, AppX removal, extra media). PowerShell 5.1 and 7,
published on the PowerShell Gallery. Successor to OZO-Windows-Installer-Customizer
(OWIC). Global project: OZO Systems Automation.

Reading order: STATUS.md, then PLAN.md, DECISIONS.md, KNOWLEDGE.md as needed;
SOURCES.md and LOG.md for background.

## Contributors

- Consultant (Claude): onboarding, 2026-12-22; coordinating step 4a.
- Pshelly: contract copy, the strict build.json validator and its Pester suite, the Windows-part proposal (2026-12-22); the script and its tests (2026-12-26); the install proof, security fixes and audit tests (2026-12-27).
- Commela: wording, comments and help review (2026-12-22); the 1.0.0 documentation and "Moving from OWIC" (2026-12-27).
- PaulBlart: threat model and security review (2026-12-27).
- Contesta: test audit and the 1.0.0 run (2026-12-27).
- Lawra: licence and credits review (2026-12-27).
