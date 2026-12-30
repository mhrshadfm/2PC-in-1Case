# Third-party notices

The 2PCin1Case scripts are under the [MIT License](LICENSE). That license covers only them. The release ZIP also contains
the programs below. They were made by other people, belong to them, and keep their own licenses. They are not affiliated
with 2PCin1Case. The files are the ones that their authors published; their SHA-256 values are in
[scripts/programs.json](scripts/programs.json).

You do not need these links to install 2PCin1Case. They are here so that everybody can see who made what.

| Program | Used for | Author | License | Project |
|---|---|---|---|---|
| App Sandbox 0.1.15 | The virtual PC that shares the graphics card | James Stringer | [MIT](licenses/AppSandbox-LICENSE.txt), with [parts of others](licenses/AppSandbox-THIRD-PARTY-NOTICES.md), among them [Mesa](licenses/Mesa-LICENSE.txt) | <https://github.com/jamesstringer90/appsandbox> |
| Sunshine 2026.914.233613 | Sends the picture from the second Windows | LizardByte and contributors | [GPL-3.0](licenses/GPL-3.0.txt) | <https://github.com/LizardByte/Sunshine> |
| Moonlight 6.2.0 and 6.0.1 | Shows the picture on the second PC | Moonlight Game Streaming Project | [GPL-3.0](licenses/GPL-3.0.txt) | <https://github.com/moonlight-stream/moonlight-qt> |
| ViGEmBus 1.22.0 | Game controllers | Nefarius Software Solutions e.U. | [BSD-3-Clause](licenses/ViGEmBus-LICENSE.txt) | <https://github.com/nefarius/ViGEmBus> |
| OpenSSH for Windows 10.0.0.0 | Lets the main PC set up the second Windows | OpenSSH authors, Microsoft | [BSD-style](licenses/OpenSSH-LICENCE.txt) | <https://github.com/PowerShell/Win32-OpenSSH> |

## Source code of the GPL programs

Sunshine and Moonlight are used unchanged. Their source code, as the projects published it for exactly these versions, is
available at no charge:

- On the [release page of 0.9.0](https://github.com/mhrshadfm/2PC-in-1Case/releases/tag/v0.9.0), in
  `GPL-source-code-v0.9.0.zip`. The programs in the newer release ZIPs are the same: Sunshine 2026.914.233613 with its submodules, Moonlight 6.2.0 and Moonlight 6.0.1.
- Also at the projects themselves, under the tags `v2026.914.233613`, `v6.2.0` and `v6.0.1`.

Both programs also contain libraries made by others, for example Qt, SDL, FFmpeg and OpenSSL, under their own licenses.

`moonlight-x64.pack` and `moonlight-x86.pack` contain the unchanged files of the portable Moonlight 6.0.1, only packed
in a simpler way, because Windows 7 cannot unpack a ZIP from a script. `Copy-Moonlight` in
[install.ps1](For%20the%20second%20PC/files/install.ps1) shows the format.

## Not included

- **Windows 11.** You download it from Microsoft yourself, and you need your own license for the second Windows.
- **Microsoft update KB2999226**, needed only on Windows 7. Setup downloads it from Microsoft.
- **Files that App Sandbox gets from Microsoft** while it installs the second Windows.

Windows, NVIDIA, GeForce, Steam, Counter-Strike and the other names here are trademarks of their owners.
