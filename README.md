<div align="center">

<img src="docs/images/icon-512.png" alt="2PCin1Case Logo" width="110" height="110" />

# 2PCin1Case

**One gaming PC, two Windows, two people at the same time**  
Created & Owned by **[@mhrshadfm](https://www.instagram.com/mhrshadfm/)**

[![Windows 11](https://img.shields.io/badge/Main_PC-Windows_11-0078D4?style=for-the-badge)](#what-you-need)
[![Creator](https://img.shields.io/badge/Created_by-%40mhrshadfm-E4405F?style=for-the-badge&logo=instagram&logoColor=white)](https://www.instagram.com/mhrshadfm/)
[![Second PC](https://img.shields.io/badge/Second_PC-Windows_7_or_newer-37A98C?style=for-the-badge)](#what-you-need)
[![License: MIT](https://img.shields.io/badge/License-MIT-f59e0b?style=for-the-badge)](LICENSE)

<br />

<img src="docs/images/social-preview.png" alt="2PCin1Case by @mhrshadfm Banner" width="100%" />

</div>

---

## Overview

You have one strong PC, and somebody at home has only an old laptop. 2PCin1Case installs a second, separate Windows 11 on your PC and shows it on the old laptop, full screen, with its own mouse, keyboard and sound. Both of you work or play at the same time. You don't need a second graphics card, processor or memory.

> [!WARNING]
> **This is a beta (v0.10.0).** It grew out of one real home: an i5-13400F with 32 GB and an RTX 3080, and a 2010 laptop with Windows 7. These scripts are the cleaned-up version of that installation. They pass their tests, but nobody has done a complete installation with exactly this version yet. Back up important files first, and please [report](https://github.com/mhrshadfm/2PC-in-1Case/issues) how it goes.

## Key Features

- **Two people, one graphics card.** Both Windows use the card of the main PC at the same time.
- **An old PC is enough as the screen.** Windows 7 (32-bit too) up to Windows 11. It only shows the picture.
- **It is there when it is needed.** When the second PC is turned on, the second Windows starts by itself. After 30 minutes without the second PC it shuts down, and everything belongs to you again.
- **Memory moves by itself.** If the second Windows runs out of RAM, you get a question. While you are away it takes what is free, and gives it back when you need it.
- **USB sticks and hard disks** of the second PC appear in "This PC" of the second Windows.
- **Lid closed, external monitor on.** A laptop can stay closed under the desk. If its monitor gets dark, `LID-TEST.cmd` finds out what helps.
- **Lighter picture during games and internet programs** for old graphics chips, and the sharp one again afterwards.
- **Sound where the picture is.** With a monitor that has sound, the sound goes there by itself.
- **It repairs itself.** If the picture stays dark, the connection breaks or the screens change, the second Windows is opened again.
- **Your disks stay as they are.** Setup never partitions, formats or erases a disk. The second Windows is one big file on a drive that you choose.
- **Two separate Windows.** The second user has no access to your desktop, your files or your monitor.

## What You Need

| | Main PC | Second PC |
|---|---|---|
| Windows | 64-bit Windows 11 | Windows 7 SP1 or newer |
| Memory | 16 GB, better 32 GB | 2 GB |
| Graphics | NVIDIA (tested with an RTX 3080). AMD and Intel are untested | Any that plays 1080p video |
| Disk | 100 GB free on an internal NTFS drive | 200 MB |
| Network | **LAN cable** to the router | LAN cable to the same router. Wi-Fi may stutter |

You also need a **Windows 11 Pro license for the second Windows**, and a USB stick to carry one folder to the second PC. Setup opens the Microsoft page for the Windows ISO.

## Installation

### 1. Get it

- **Option A (easiest):** download `2PCin1Case-v0.10.0.zip` from [Releases](https://github.com/mhrshadfm/2PC-in-1Case/releases) and unzip it into a folder that can stay there, for example `C:\2PCin1Case`. All programs are inside.
- **Option B:** `git clone https://github.com/mhrshadfm/2PC-in-1Case.git`. Setup then takes the programs from the release of this project and checks each one.

### 2. On the main PC

1. Run **`1 - SET UP this PC.cmd`**. It asks where the second Windows should live, then works mostly alone for about an hour.
2. When it says so, copy the folder **`For the second PC`** to a USB stick.
3. Leave the window open. It waits for the second PC.

### 3. On the second PC

1. Run **`INSTALL.cmd`** from the USB stick and choose Yes when Windows asks.
2. The second Windows opens. From now on it opens every time this PC is turned on.

### 4. On the main PC again

Run **`2 - Always ready ON.cmd`**. From then on the second Windows is only on while it is used. Without this step it starts whenever you sign in.

If something stops, read the red line, fix it, and run the same file again. Finished steps are skipped.

### Update from an older version

1. Shut the second Windows down with `Second Windows OFF.cmd`, then unzip the new version **over the old folder**. Your settings in `data\` stay.
2. Run `1 - SET UP this PC.cmd` again. It skips the installation of Windows and restarts the second Windows once.
3. Copy `For the second PC` to the USB stick again and run `INSTALL.cmd` on the second PC.
4. If you use "Always ready", run `2 - Always ready ON.cmd` again.

## Usage

| You want to | Do this |
|---|---|
| Leave the second Windows on the second PC | **Ctrl + Alt + Shift + Q** |
| Open it again | "My Windows" on the desktop of the second PC |
| Turn the second Windows on or off yourself | `Second Windows ON.cmd`, `Second Windows OFF.cmd` |
| Connect a new or freshly installed second PC | `Connect the second PC again.cmd`, then `INSTALL.cmd` there |
| See the passwords of the second Windows | `data\Passwords.txt` |
| Change the lighter picture | `LIGHT_GAMES` in `%LOCALAPPDATA%\MyWindows\settings.txt` on the second PC: `auto` (only before Windows 10), `on` or `off` |
| Find out why the monitor of a laptop gets dark with the lid closed | `LID-TEST.cmd` on the second PC. It takes about 3 minutes and changes nothing for good |
| Find the cause of a problem | [What is written where](docs/SCRIPTS.md#finding-the-cause-of-a-problem) |
| Turn the main PC on from the second PC | Turn on "Wake on LAN" in the BIOS of the main PC. Not tested from fully off yet |
| Remove it | `Remove 2PCin1Case.cmd` on the main PC, `REMOVE.cmd` on the second PC |

## How It Works

```mermaid
flowchart TB
  subgraph Main["Main PC (Windows 11)"]
    You["Your Windows"]
    Service["2PCin1Case service<br/>on, off, memory"]
    VM["Second Windows<br/>(virtual PC)"]
    GPU["Graphics card"]
    You --- GPU
    VM --- GPU
    Service --> VM
  end
  subgraph Second["Second PC"]
    Screen["Moonlight, full screen"]
    USB["USB drives"]
  end
  VM -- "picture and sound" --> Screen
  Screen -- "mouse, keyboard, wake signal" --> VM
  USB -- "home network" --> VM
```

The second Windows is a virtual PC made with App Sandbox, which shares the graphics card between both sides. Sunshine inside it sends the picture, and Moonlight on the second PC shows it. The scripts here install and connect these parts, start and stop the second Windows, move memory, bring the USB drives over and repair the picture when screens change.

## Good to Know

- **Some online games refuse virtual PCs.** VALORANT, League of Legends and FACEIT don't work in the second Windows. 2PCin1Case does not hide the virtual PC from anti-cheat programs and never will. Counter-Strike 2 ran smoothly, but it is not confirmed whether its official servers always accept it.
- **Both share one PC.** Two heavy games at once share the power of one card and one processor.
- **When the second Windows starts or stops,** the internet of the main PC may pause for some seconds.
- **Do you already use App Sandbox yourself?** Then don't use 2PCin1Case on that PC yet. Both would control the same program.
- **What setup changes on the second PC:**
  - Closing the lid does nothing, it does not sleep while plugged in, and AutoPlay is off. `REMOVE.cmd` leaves these as they are; you find them in the Control Panel.
  - The password after sleep is turned off only if you answer the question of INSTALL with Y. `REMOVE.cmd` leaves that as it is too.
  - With a monitor that has sound, it becomes the standard sound device. If you choose another one later, your choice stays until the next INSTALL.
  - Only on a laptop before Windows 10: Dell QuickSet and the AMD/ATI service "External Events Utility" are turned off, because they can make the monitor dark when the lid is closed, and also the lid switch if Windows allows it. `LID_FIX=off` [prevents it](docs/SCRIPTS.md#settings-of-the-second-pc), `REMOVE.cmd` turns them on again.
  - To show its USB drives in the second Windows, it gets a hidden account (`mywindows-usb`, only for these drives), file sharing with a firewall rule for the home network, and a background task. `REMOVE.cmd` takes the account, the rule and the task away.
- **What the second PC tells the second Windows:** its screens, lid, sleep times and sound devices, so a problem can be found. This stays in your home network, in a text file inside the second Windows.
- **What "Always ready" changes on the main PC:** a Windows service, one firewall rule for the home network, "fast startup" off, and the network card may wake the PC.

### Security

- The folder `For the second PC` contains the password and pairing code of the second Windows. Keep the USB stick private, or delete the folder from it after installing.
- Everything stays in your home network. Do not open ports for it on your router.
- Passwords are made at random on your PC and are not sent to the internet. `data\` belongs to your PC: do not publish it.
- Messages between the two PCs are signed, and every bundled program is checked with SHA-256 before it is used.

## Project Structure

```text
2PCin1Case/
├── 1 - SET UP this PC.cmd            start here
├── 2 - Always ready ON.cmd           the service: on when needed, off when not
├── Always ready OFF.cmd
├── Second Windows ON.cmd / OFF.cmd
├── Connect the second PC again.cmd
├── Remove 2PCin1Case.cmd
├── For the second PC/                copy this folder to the USB stick
│   ├── INSTALL.cmd                   install or update the second PC
│   ├── LID-TEST.cmd                  the monitor gets dark with the lid closed?
│   ├── REMOVE.cmd
│   └── files/                        everything that runs on the second PC
├── scripts/                          everything that runs on the main PC
├── programs/                         bundled programs (only in the release ZIP)
├── licenses/                         licenses of the bundled programs
├── docs/SCRIPTS.md                   what every script and test does
├── docs/images/
├── tests/                            automatic tests and a pretend second PC
└── data/                             made by setup: settings, passwords, logs
```

[docs/SCRIPTS.md](docs/SCRIPTS.md) explains every file, every setting and every test.

## Testing

```powershell
powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
```

It installs nothing, opens no window and takes about a minute. It checks the decisions of the scripts (sizes, memory, signals, signed messages, sound, picture), that no script contains a command that can change a disk, that the second PC's scripts fit Windows 7, and that the bundled programs are unchanged. It also plays 13 situations with a pretend second PC, for example "the lid is closed", "no picture comes" and "a game is opened". [More about the tests](docs/SCRIPTS.md#tests-tests)

## Contributing

Found a bug or have an idea? [CONTRIBUTING.md](CONTRIBUTING.md) explains how to report it, run the project from source and send a change.

## Author & License

- **Creator & Owner:** [@mhrshadfm](https://www.instagram.com/mhrshadfm/)
- **License:** the 2PCin1Case scripts are under the [MIT License](LICENSE).
- **Bundled programs** (App Sandbox, Sunshine, Moonlight, ViGEmBus, OpenSSH) belong to their own authors and keep their own licenses. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). 2PCin1Case is not affiliated with them or with Microsoft.
