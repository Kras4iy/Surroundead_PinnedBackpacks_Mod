# UE4SS

PinnedBackpacks uses UE4SS 4.0.0 at runtime. UE4SS is a separate project:
https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0

The mod-only release contains no UE4SS binaries. The optional with-UE4SS release
redistributes the unmodified `dwmapi.dll`, `ue4ss/UE4SS.dll` and `ue4ss/LICENSE`
from the official `UE4SS_v4.0.0.zip`. The upstream copyright notice and MIT license
are retained. A copy is also provided as `third-party/UE4SS-LICENSE` in this repository.

Official archive SHA-256:
`251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45`.

The packager only reads this archive. It does not download, install or execute UE4SS.
No game executables, PAK files, reflection dumps or save data are distributed.
