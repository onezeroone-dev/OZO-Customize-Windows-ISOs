# The build.json contract (copy)

This folder is a copy of the `build.json` contract shared by
OZO-Customize-Windows-ISOs and OZO-Customize-Linux-ISOs: the schema
(`build.schema.json`), the normative error rules (`errors.md`), the Linux
image adapters (`linux-adapters.md`), the parameter specification (`spec/`)
and the shared test corpus (`corpus/`).

**The canonical copy** lives in the Orchestrator repository, in
`claude/global-projects/ozo-systems-automation/build-contract/` (a staging
home until the contract settles). Every file here must stay
**byte-identical** to it: change the canonical copy first, then copy the
changed files here unchanged, never the other way round. `.gitattributes`
marks this folder `-text`, so Git never converts line endings or encodings
(the corpus holds a BOM, CR LF, invalid UTF-8 and a NUL on purpose).

The only file that isn't a copy is this README.
