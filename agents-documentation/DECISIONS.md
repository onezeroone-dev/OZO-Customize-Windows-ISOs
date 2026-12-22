# Decisions

- **D1 (the human, 2026-12-21):** Windows and Linux ISOs are separate tools; this is the Windows one. It fully replaces OWIC.
- **D2 (onboarding, 2026-12-22):** public from the first commit (the human), so secret scanning and push protection cover all of it. Nothing private belongs here; our own build folders live in OZO-ISOBuild-Library.
- **D3 (onboarding, 2026-12-22):** GPL-3.0-only (plan P6); Windows line endings (CRLF); PowerShell script on 5.1 and 7 (the lab calls it in-process).
- **D4 (plan H9):** the OWIC converter is a parameter set that only creates a new, empty build folder; driver folders must be inside the build folder; converted jobs report an existing target as `Exists`, exit 0 (a change from OWIC, stated in the CHANGELOG).
- **D5 (plan H8):** OWIC's 0.2.0 is not released; its code moves here. OWIC gets a docs-only deprecation release.
