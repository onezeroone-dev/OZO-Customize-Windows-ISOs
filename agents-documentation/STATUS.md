# Status (resume here)

Last update: 2026-12-22 (onboarded; no code yet).

## Where it stands

Created public and onboarded on 2026-12-22: LICENSE (GPL-3.0-only), README stub,
SECURITY.md, .gitattributes (CRLF), this folder. No code, no tests.

## Next steps

1. **Plan step 4a (Pshelly):** design the `windows` part of `build.json`
   (separate `media` and `image` sections; `edition` by name or index; a
   folder-path type for drivers, `$OEM$` and media; `source` allows
   `sha256` only, Pshelly 2026-12-22); copy in the shared contract and
   corpus from Orchestrator [build-contract/](../../claude/global-projects/ozo-systems-automation/build-contract/) (add `corpus/** -text`
   to .gitattributes); write the strict 5.1 validator and run the corpus's
   `windows` column; merge OWIC 0.2.0 and the lab's Windows code behind
   `build.json`; carry H1 in; the OWIC converter (H9).
2. Confirm for the contract: Pshelly checks `BJ-NOT-FOR-KIND` and the
   `windowsPartPending` filter (build-contract README).

## Tests

No suite yet: **Critical** (house testing standard). Pester, DISM and oscdimg
mocked; OWIC's and the lab's Windows tests carried over where they apply.

## Open

- OWIC's H1 (HIGH) moves here and stays open until the human closes it.
