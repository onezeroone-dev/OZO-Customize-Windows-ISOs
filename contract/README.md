# The build.json contract (copy)

This folder is a copy of the `build.json` contract that OZO Customize Windows ISOs shares with OZO Customize Linux ISOs. It holds:

- the JSON schema, `build.schema.json`;
- the normative error rules, `errors.md`;
- the Linux image adapters, `linux-adapters.md`;
- the parameter specification, in `spec/`;
- the shared test corpus, in `corpus/`.

**The canonical copy** is kept in a private repository, Orchestrator, in `claude/global-projects/ozo-systems-automation/build-contract/`, while the contract settles. Every file here except this README must stay **byte-identical** to the canonical copy: change the canonical copy first, then copy the changed files here unchanged, never the other way round. `.gitattributes` marks this folder `-text`, so Git never converts its line endings or encodings. The corpus holds a byte order mark (BOM), CR LF line endings, invalid UTF-8 and a NUL character on purpose.

When this clone sits inside Orchestrator, the unit tests compare every file here with the canonical copy; elsewhere they skip that check.
