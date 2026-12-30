# Changelog

## 0.10.0 - second public beta

### New Features

- **Sound on the monitor.** With a monitor that has sound, the second PC plays the sound there. It does that once for each monitor, so a device that you choose by hand stays.
- **`LID-TEST.cmd`** for laptops whose monitor gets dark when the lid is closed. It tries six ways and tells which one works.
- **`LID_FIX`** turns off the two programs that caused this on the laptop of this project (Dell QuickSet and the AMD/ATI service "External Events Utility"). `REMOVE.cmd` turns them on again.
- **Lighter picture also for internet programs** such as browsers, music and chat, and for games of Epic, Riot, EA, Ubisoft, GOG, Rockstar and Xbox, not only Steam. The sharp picture comes back 5 minutes after the last one was closed.
- **The second Windows is opened again** when no picture comes, or when only a message about a lost connection is left. After 4 tries it stops.
- INSTALL asks whether the old Windows should stop asking for its password after sleep. Only a typed Y changes it.
- A history of the second PC (screens, lid, sleep, sound, how smooth the picture was) inside the second Windows, and more details in the log of INSTALL.
- [docs/SCRIPTS.md](docs/SCRIPTS.md): what every script, setting and test does.
- More tests: 13 situations with a pretend second PC, and `Run-Hidden.ps1`, which runs tests of windows without showing them.
- A contributing guide and a form for bug reports.

### Fixes

- After the lid was moved, the monitor gets its size back faster, and the second Windows is only opened again when the screens really changed.
- "My Windows" goes on when the USB stick is pulled out after INSTALL.
- Setup works from a folder with `[` or `]` in its name.
- Setup finds the Windows ISO when the Downloads folder was moved to another drive.
- Setup continues when only one drive fits, and never suggests a size that it then refuses.
- App Sandbox is unpacked completely after an interruption.
- "Always ready OFF" can be repeated when the second Windows did not turn off.
- A USB drive is not disconnected any more when the name of the second PC is not found once.
- INSTALL keeps your choice in `settings.txt`, and tells Windows 7 users to restart when the update needs it.
- README and the Remove files name everything that INSTALL changes and what stays behind.

### Security

- Only administrators and you can read the two files with passwords in the folder `For the second PC` on the main PC.

### Action Needed

- To update, follow [Update from an older version](README.md#update-from-an-older-version).

### Known Limitations

- The limitations of 0.9.0 are still there. There has been no complete installation with exactly this version yet, and no update from 0.9.0 either.
- The sound, the lid and the lighter picture were tried on one laptop (Windows 7, AMD/ATI graphics). `LID-TEST.cmd` was only tried with a pretend laptop in this version.
- 1600x900 is meant for old graphics chips. On such a laptop the picture is a little less sharp while a browser is open.

## 0.9.0 - first public beta

### New Features

- A second Windows 11 on one PC, with the same graphics card for both sides.
- Setup from start to finish, on a drive that you choose. It never partitions, formats or erases a disk.
- The second PC can be as old as Windows 7, 32-bit too.
- "Always ready": the second Windows starts when the second PC asks for it and shuts down after 30 minutes without it.
- Memory moves between both sides, with a question while you are at the PC.
- USB drives of the second PC appear in the second Windows.
- Laptops can stay closed with an external monitor, and old graphics chips get a lighter picture during games.
- "Remove" files for both PCs.

### Known Limitations

- Tested in one home only (i5-13400F, 32 GB, RTX 3080 and a Windows 7 laptop). No complete installation with exactly this version yet.
- AMD and Intel graphics cards on the main PC are untested.
- Turning the main PC on from fully off is not proven yet.
- VALORANT, League of Legends and FACEIT refuse virtual PCs.
