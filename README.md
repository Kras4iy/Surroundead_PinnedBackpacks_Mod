# PinnedBackpacks

[Українська інструкція](README.uk.md)

Pin portable container windows in **SurrounDead**. Pinned windows reopen with your
character inventory and remember their positions, including after restarting the game.

Backpacks, medical bags, weapon cases, secure containers, toolboxes, wallets and
other portable container windows are supported. Each nested container is pinned
individually. Only containers currently carried by your character reopen automatically.

## Requirements

- Windows x64 and SurrounDead. Version **1.0.1** was tested on Steam build **27632406**,
  Unreal Engine **5.6.1**.
- **UE4SS 4.0.0**. Other loader versions and later game updates are not verified.
- Singleplayer. Multiplayer is not supported by this release.

Players do **not** need Python, Lua or development tools to install a release ZIP.
Download the named ZIP from this repository's **Releases** section. GitHub's automatic
“Source code” archives are for development, not ready-to-install packages.

## Choose a download

| Release archive | Use it when | Contents |
|---|---|---|
| `PinnedBackpacks-1.0.1-mod-only.zip` | UE4SS is already installed | The mod and documentation; no shared loader files |
| `PinnedBackpacks-1.0.1-with-ue4ss.zip` | Installing on a clean game without UE4SS | The mod, verified UE4SS 4.0.0 binaries and tested loader settings |

**Do not copy the with-UE4SS bundle over an existing loader installation.** It includes
shared `mods.txt`, loader settings and DLLs. Replacing those can disable other mods or
replace the loader they require. Use the mod-only package instead.

## Find the installation folder

In Steam, open **SurrounDead → Manage → Browse local files**, then open:

```text
SurrounDead\Binaries\Win64\
```

This folder contains `SurrounDead-Win64-Shipping.exe`. In the instructions below,
`Win64` always means this folder, not the folder containing the small launcher EXE.

Close the game before installing or updating. Back up your saves from
`%LOCALAPPDATA%\SurrounDead\Saved\SaveGames` to a location outside the game folder.
If you already have mods, also back up their loader configuration before editing it.

## Install on a clean game

1. Download and extract `PinnedBackpacks-1.0.1-with-ue4ss.zip`.
2. Copy the **contents** of its `Win64` folder into the game's `Win64` folder.
   Do not create another nested `Win64` folder.
3. The result should include:

   ```text
   Win64/
     SurrounDead-Win64-Shipping.exe  (existing game file)
     dwmapi.dll
     ue4ss/
       UE4SS.dll
       UE4SS-settings.ini
       Mods/
         mods.txt
         PinnedBackpacks/
           Scripts/
             main.lua
             pinned_runtime.lua
             pin_state.lua
             state_store.lua
   ```

4. Start the game normally through Steam and load a singleplayer save.
5. Open a portable container. A pin should appear immediately left of its red **×**.

If you find an existing `ue4ss` directory, `UE4SS.dll` or `dwmapi.dll`, stop using the
full bundle and follow the existing-loader instructions below. Do not replace a DLL
used by another loader or graphics tool.

## Install alongside an existing UE4SS installation

1. Check the installed loader version. This mod was tested with **UE4SS 4.0.0**.
   Do not automatically downgrade or upgrade a loader used by other mods.
2. Extract `PinnedBackpacks-1.0.1-mod-only.zip`.
3. Copy only `Win64/ue4ss/Mods/PinnedBackpacks` into the existing `ue4ss/Mods` directory.
4. Edit the existing `ue4ss/Mods/mods.txt`. Add this line, or change this mod's existing
   entry from `0` to `1`. It enables PinnedBackpacks; keep all other mod entries:

   ```text
   PinnedBackpacks : 1
   ```

5. In the existing `ue4ss/UE4SS-settings.ini`, check these tested values under
   `[General]`. Merge just these keys, keeping the rest of the file. They disable
   the UObject array cache and schedule game-thread work through EngineTick:

   ```ini
   [General]
   bUseUObjectArrayCache = false
   DefaultExecuteInGameThreadMethod = EngineTick
   ```

6. Restart the game. Hot reload is not part of the tested installation procedure.

UE4SS supports multiple Lua mods in separate folders, but compatibility with individual
mods is not guaranteed. Inventory replacements, container-window changes and mods
that reposition the same windows are the most likely to conflict. See the
[UE4SS Lua mod guide](https://docs.ue4ss.com/release/guides/creating-a-lua-mod.html).

## Use the pins

- Open a container normally and click its pin. **Gold means pinned; gray means unpinned.**
- Drag the title bar to place the window. Pinning does not lock it in place.
- Close and reopen the character inventory: pinned, carried containers reopen at
  their saved positions. Unpinned parent windows do not open just to expose a pinned child.
- The red **×** closes a window until the next inventory opening. Unpinning disables
  automatic reopening for that container.
- Allow about half a second after moving or changing a pin for the state to be written.

The mod stores pins separately for each save name and each item's persistent ID in:

```text
%LOCALAPPDATA%\SurrounDead\Saved\Mods\PinnedBackpacks\state.json
```

The previous valid state is retained as `state.json.bak`. The mod does not edit game
EXEs, PAK files or `.sav` files. A renamed save uses a separate pin profile.

## Update, disable or remove

- **Update:** close the game, back up the pin-state directory, and replace only
  `ue4ss/Mods/PinnedBackpacks` with the new mod-only package. Keep shared settings
  and the other mods. Existing version-1 pin data is supported by 1.0.1.
- **Disable:** change this mod's line to `PinnedBackpacks : 0` and restart the game.
- **Remove:** close the game, delete only `ue4ss/Mods/PinnedBackpacks`, and remove
  only its line from `mods.txt`. Leave shared DLLs and UE4SS configuration in place.
  Saved pin data remains available if you reinstall.
- **Reset pins:** with the game closed, rename the AppData `PinnedBackpacks` state
  directory to `PinnedBackpacks.backup`. A new empty state will be created when needed.
  This does not reset your game saves.

## Troubleshooting and tested coverage

If the pin is missing, check the folder nesting, the enabled `mods.txt` entry and the
loader version. Inspect `Win64/ue4ss/UE4SS.log` for `[PinnedBackpacks]` messages.
If the problem appears with other mods, compare a temporary test with the other
inventory mods disabled. Preserve their files and test on a copy of your save.
Do not assume a new game update is compatible with this release.

Development checks covered 24 portable containers, 25 inventory close/open cycles,
native dragging, late initial positioning, and exact positions for five containers
after a full restart. Installation and normal operation were subsequently reported
working by the user. Automated drag checks called the game's native handler rather
than injecting physical mouse movement. Cross-mod combinations, multiplayer, live
drop/pickup and resolution changes have not been validated; no FPS benchmark was run.

For bug reports, include game build, UE4SS version, mod version, other inventory mods,
reproduction steps and relevant `[PinnedBackpacks]` log lines. Redact personal paths;
do not upload your saves or pin-state files unless you deliberately choose to share them.

## Source, releases and license

See [DEVELOPMENT.md](DEVELOPMENT.md) for offline packaging and tests. Releases contain
SHA-256 manifests; `SHA256SUMS.txt` lists the downloadable ZIP checksums.

PinnedBackpacks is released under the [MIT license](LICENSE).
[UE4SS 4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) is a separate
dependency with its own [copyright notice and license](third-party/UE4SS-LICENSE).
See [third-party notices](third-party/NOTICE.md) and the [changelog](CHANGELOG.md).
