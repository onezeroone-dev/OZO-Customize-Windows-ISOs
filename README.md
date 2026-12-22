# OZO Customize Windows ISOs

Customizes Windows installer ISOs from a build folder: an answer file, drivers, AppX packages to remove and extra media, described by a `build.json`. Successor to OZO-Windows-Installer-Customizer. In development; no release yet.

## Running the tests

The unit tests (Pester 5.5 or later) run the `build.json` validator (`Source/OZOBuildJson.ps1`) against every case of the shared corpus in `contract/corpus/` and its own unit tests. Run them in both editions, in a session that isn't elevated:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

The script exits with 0 only when every test passed.

## License

Copyright (C) 2026 Andy Lievertz.

OZO Customize Windows ISOs is released under the [GNU General Public License, version 3 only (GPL-3.0-only)](LICENSE).
