# Development and releases

The runtime is in `src/PinnedBackpacks/Scripts`. This repository contains no game
files, save data, runtime reflection dumps, personal installation receipts or diagnostic
mod. Release 1.0.1 preserves the four Lua files used by the tested installation.

## Build offline

Python **3.10 or newer**, using only the standard library, is sufficient for packaging.
No installed game, Steam library, Lua interpreter or Python packages are required.
Run the following commands from the repository root.

Build the mod-only ZIP in `dist/`. This command reads the source and documentation,
creates the archive and its SHA-256 manifest, and writes `dist/SHA256SUMS.txt`:

```text
python tools/package.py
```

To build both variants, first obtain the official
[UE4SS_v4.0.0.zip](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0)
yourself and put it in the ignored `vendor/` directory. The next command verifies
its exact SHA-256 before reading the two loader DLLs and upstream license. It also
adds the tested loader settings and a `mods.txt` containing only this mod:

```text
python tools/package.py --ue4ss-zip vendor/UE4SS_v4.0.0.zip
```

This does not download, install or execute any third-party code. The archive digest
and upstream release URL are pinned in `mod.json`. The full bundle is for a clean
installation only. Do not ship a shared `mods.txt` or loader settings in mod-only.

Use `--output` to choose another artifact directory. This command produces both
packages and their checksums in `release-output/` instead of the default `dist/`:

```text
python tools/package.py --ue4ss-zip vendor/UE4SS_v4.0.0.zip --output release-output
```

Archive members have sorted names and fixed timestamps/permissions. Repeated builds
with identical inputs in the same toolchain produce identical ZIP bytes. Each
`manifest.json` lists every member except the manifest itself, with SHA-256 and byte
size. It records the variant, mod version, tested game build and loader version;
the game hash is compatibility information, not a requirement to have the game installed.

Verify a built ZIP's layout, member checksums and sizes without installing it:

```text
python tools/package.py --verify dist/PinnedBackpacks-1.0.1-mod-only.zip
```

## Tests

Run the Python packaging tests. They use temporary fixture directories and synthetic
PE headers, never execute DLLs and do not touch an installed game or saves:

```text
python -m unittest discover -s tests -p "test_*.py"
```

If Lua **5.3 or 5.4** is already installed, run the 14 state-model and 7 storage tests.
This original Python wrapper creates and cleans a temporary fixture directory, then
invokes the selected interpreter; it does not install Lua or any packages:

```text
python tools/test_lua.py
```

For an interpreter outside PATH, provide its path. This command uses that executable
to run only the standalone state/storage suite, not the game runtime:

```text
python tools/test_lua.py --lua path/to/lua
```

The Lua runner is not an in-game mod. The model's legacy `requests` helper is tested
with its explicit eligibility flag; the live adapter independently discovers all
portable containers using native inventory references. These tests do not simulate
the Unreal UI, dragging, ownership traversal or multiplayer.

The underlying 21 model/storage tests were previously executed in UE4SS during
development. Live checks covered 24 portable containers, 25 inventory cycles and
five windows' native drag handlers, late positioning and cold-restart positions.
The user later confirmed installation and normal operation. Private raw diagnostic
logs and save IDs are deliberately not included here. Recheck the live behavior
when changing `pinned_runtime.lua` or supporting a new game build.

## Prepare a release

1. Update `mod.json`, version labels/filenames in both READMEs and `CHANGELOG.md`
   together. Update the runtime's version message if its version changes.
2. Run packaging tests and the Lua suite when an interpreter is available.
3. Build both variants in one invocation using the pinned upstream archive. Inspect
   the ZIP lists: mod-only must contain no DLLs or shared configuration.
4. Confirm each archive's manifest, documentation links, license notices and checksums.
5. Review the source file list before the first commit. Keep `dist/`, `vendor/`,
   caches, private saves and logs out of source control.
6. Publish source and a release in your own GitHub repository when ready. Attach
   the two generated ZIPs and `SHA256SUMS.txt` to the matching release; do not ask
   players to install GitHub's automatic Source code archive.

No CI downloads or automatic publishing are configured. Credentials and repository
owner URLs are not embedded in the source. No commit, remote or push is necessary
to inspect, test or package this local repository.

## License

Original project code is MIT licensed. Preserve `LICENSE` and the upstream UE4SS
notice when redistributing a full bundle; see `third-party/NOTICE.md`.
