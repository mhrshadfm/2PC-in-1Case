# What every script and test does

You don't need this page to use 2PCin1Case. It is for everybody who wants to know what runs on their PCs, or wants to change something.

"Main PC" is the strong PC. "Second Windows" is the virtual Windows 11 on it. "Second PC" is the old PC or laptop that shows it.

## Files that you click

### On the main PC

| File | What it does |
|---|---|
| `1 - SET UP this PC.cmd` | Installs everything from start to finish. Safe to run again: finished steps are skipped |
| `2 - Always ready ON.cmd` | Installs the service: the second Windows turns on when the second PC asks for it, and off when nobody uses it |
| `Always ready OFF.cmd` | Takes the service away. The second Windows then starts when you sign in |
| `Second Windows ON.cmd` | Turns the second Windows on |
| `Second Windows OFF.cmd` | Shuts it down. It stays off until you turn it on or restart the main PC |
| `Connect the second PC again.cmd` | Makes the folder `For the second PC` again and waits for a new or freshly installed second PC |
| `Remove 2PCin1Case.cmd` | Takes the service, the tasks and the firewall rule away. The second Windows and its files are not deleted |

### On the second PC (from the USB stick)

| File | What it does |
|---|---|
| `INSTALL.cmd` | Installs Moonlight, makes the shortcuts and opens the second Windows. Run it again after an update |
| `LID-TEST.cmd` | For a laptop whose monitor gets dark when the lid is closed: finds out what helps. See [below](#the-lid-test) |
| `REMOVE.cmd` | Takes away what INSTALL made |

## Scripts of the main PC (`scripts/`)

| File | What it does |
|---|---|
| `Setup.ps1` | The setup: checks this PC, asks for a drive, finds the Windows ISO, installs the second Windows, prepares the streaming and waits for the second PC |
| `Common.ps1` | Shared parts: settings, passwords, talking to App Sandbox and to the second Windows, and making the folder for the second PC |
| `Programs.ps1` | Gets the bundled programs and checks each one against the SHA-256 in `programs.json` |
| `Stream-Setup.ps1` | Runs inside the second Windows. Installs Sunshine and accepts the second PC by its pairing code |
| `Pair-SecondPC.ps1` | The part behind `Connect the second PC again.cmd` |
| `Start-SecondWindows.ps1` | Turns the second Windows on or off, and starts it at sign-in when the service is not used |
| `Install-Service.ps1` | Installs or removes the service, its protected copy of the scripts and the firewall rule. If something fails, everything is put back |
| `Service.cs` | The Windows service. It keeps `Keep-SecondWindows.ps1` running and shuts the second Windows down normally before the main PC turns off |
| `Keep-SecondWindows.ps1` | Decides when the second Windows is on, listens for the signal of the second PC, turns it off after 30 minutes without use, and moves the memory |
| `Memory.ps1` | Changes the memory of the running second Windows, and decides when it should grow or shrink |
| `Ask-Owner.ps1` | Runs in your session. Shows the question when the second Windows needs more memory |
| `Setup-Usb.ps1` | Puts `Show-Usb.ps1` into the second Windows, or takes it away |
| `Show-Usb.ps1` | Runs inside the second Windows. Shows the USB drives of the second PC, chooses between the sharp and the lighter picture, and keeps the history of the second PC |
| `Usb-Loop.cmd` | Keeps `Show-Usb.ps1` open, except during Counter-Strike 2 |
| `Remove.ps1` | The part behind `Remove 2PCin1Case.cmd` |

## Scripts of the second PC (`For the second PC/files/`)

They run on Windows 7 SP1 (PowerShell 2.0) and newer.

| File | What it does |
|---|---|
| `install.ps1` | The part behind `INSTALL.cmd`. It writes `log-<PC name>.txt` on the USB stick |
| `play.ps1` | "My Windows". Turns the main PC on, waits for the second Windows, opens it, and opens it again after a restart, a lost connection or a change of the screens. It also chooses the size of the monitor and sends the sound there |
| `frame.ps1` | Takes away the black frame that old AMD/ATI drivers put around the picture on an HDMI monitor |
| `usb.ps1` | Runs in the background. Shares the USB drives in the home network, and reports the screens, the lid, sleep and sound to the second Windows |
| `usb-setup.ps1` | Runs once as administrator. Prepares the USB part, the power settings and the lid. With `-Remove` it takes them away as far as described in the README |
| `lid-test.ps1` | The part behind `LID-TEST.cmd` |
| `remove.ps1` | The part behind `REMOVE.cmd` |

### Settings of the second PC

They are in `%LOCALAPPDATA%\MyWindows\settings.txt`. INSTALL keeps your choice when it runs again. To choose before the first INSTALL, change the same line in `files\settings.txt` on the USB stick.

| Line | Meaning |
|---|---|
| `LIGHT_GAMES=auto` | A lighter picture (1600x900) during games and internet programs. `auto`: only before Windows 10. `on`, `off` |
| `LID_FIX=auto` | Turns off Dell QuickSet and the AMD/ATI service "External Events Utility" on a laptop, because they made the monitor dark when the lid was closed. `auto`: only before Windows 10. `on`, `off`. Run INSTALL again after changing it |

The keys for brightness or volume of a Dell laptop may need QuickSet. Use `LID_FIX=off` if you miss them.

### The lid test

Some laptops turn an external monitor dark when the lid is closed, although Windows is set to do nothing. `LID-TEST.cmd` finds out what helps:

1. It stops the two programs named above for a short time.
2. You close the lid. It tries six ways, one after the other, and shows the number of each one on the monitor.
3. You open the lid and choose the first number that you saw. The page then says what it means.

At the end everything is set back. The result is also in `lid-test-<PC name>.txt` on the USB stick. On the laptop of this project number 1 was the answer: it was enough to stop the two programs.

### Finding the cause of a problem

| Where | What is in it |
|---|---|
| `C:\ProgramData\MyWindowsUSB\second-pc-history.txt` in the second Windows | What the second PC reported: screens, lid, sleep, sound, and how smooth the picture was |
| `log-<PC name>.txt` on the USB stick | What INSTALL did, the last notes of Moonlight, and why the second PC slept or turned off before |
| `data\logs` on the main PC | What setup and the service did |

These files contain names and addresses of your PCs. Look through them before you post a part of them.

## Tests (`tests/`)

They install nothing, open no window and leave nothing behind. For a short time they make files in the temporary folder and one key in the registry of the user.

| File | What it does |
|---|---|
| `Run-Tests.ps1` | Runs everything, in about a minute. `-Quick` leaves out the simulations |
| `Simulate-SecondPC.ps1` | Plays a second PC with a pretend monitor, lid, sound and Moonlight, and checks what `play.ps1` and `lid-test.ps1` do |
| `Run-Hidden.ps1` | Runs a script on a desktop that is never shown, with a time limit. For tests of windows |

What `Run-Tests.ps1` checks:

- Every script can be read, no script contains a command that can change a disk, and everything works in a folder with `[` and `]` in its name.
- The scripts of the second PC use only what Windows 7 knows, also in their C# parts.
- The choices of setup: memory, threads, graphics card, drives, sizes, and the ISO file.
- The service: when memory moves, the signal that turns the PC on, and that removing it can be repeated.
- The messages between the PCs: only signed ones with a fixed form are accepted.
- The lighter picture: which programs are games or use the internet, and when the sharp picture comes back.
- INSTALL: your choices stay, passwords are protected, and the two lid programs are turned on again exactly as before.
- Sound, the logs of Moonlight, and the sizes of the picture.
- The bundled programs are unchanged (when the folder `programs` is there).

The 13 simulations:

| Name | What happens |
|---|---|
| `closed`, `opened`, `refused`, `alone` | The lid was moved: nothing to repair, size set back, the graphics driver refuses, no monitor |
| `stay`, `lid` | The lid is moved while the second Windows is shown, without and with a change of the screens |
| `dark`, `ended`, `off` | No picture comes, the connection is lost, the second Windows is shut down |
| `game` | A game is opened, so the lighter picture is needed |
| `full`, `early`, `never` | The lid test: done completely, the lid opened too early, the lid never closed |

One simulation by hand:

```powershell
powershell -ExecutionPolicy Bypass -File tests\Run-Hidden.ps1 -Script tests\Simulate-SecondPC.ps1 -Each stay
```

The tests cannot show how a real graphics driver, monitor or laptop behaves. Please [report](https://github.com/mhrshadfm/2PC-in-1Case/issues) what you see on yours.
