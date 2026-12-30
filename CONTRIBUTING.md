# Contributing to 2PCin1Case

Thank you for helping. Bug reports, ideas and pull requests are all welcome.

## What helps most

- Reports of **complete installations**, good or bad. Nobody has done one with exactly this version yet.
- Results with **AMD or Intel graphics**, which are untested.
- Results with other old PCs and laptops as the second PC, above all the answer of `LID-TEST.cmd`.

## Report a problem or share an idea

[Open an issue](https://github.com/mhrshadfm/2PC-in-1Case/issues/new/choose) and say what you did, what you expected and what happened instead. A screenshot often helps. Please don't post anything from `data\` or from the folder `For the second PC`. They contain passwords and the pairing code.

For questions, use [Discussions](https://github.com/mhrshadfm/2PC-in-1Case/discussions).

## Run it from source

```powershell
git clone https://github.com/mhrshadfm/2PC-in-1Case.git
cd 2PC-in-1Case
```

The scripts that run on the main PC are in `scripts/`. The ones for the second PC are in `For the second PC/files/`. [docs/SCRIPTS.md](docs/SCRIPTS.md) says what each one does.

## Test your change

```powershell
powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
```

The tests install nothing and open no window. They take about a minute; `-Quick` leaves out the simulations.

For a change of `play.ps1` or `lid-test.ps1`, add a case to `tests/Simulate-SecondPC.ps1`. Please test windows with `tests/Run-Hidden.ps1`, so they don't appear in front of somebody's work.

## Please keep

- Scripts for the second PC must run on Windows 7 SP1.
- No script may contain a command that can change a disk.
- Nothing may hide the virtual PC from anti-cheat programs.
- A new script gets a line in `docs/SCRIPTS.md`. The tests check that.
- What INSTALL changes on the second PC must be named in the README, and REMOVE must take it back or say that it stays.
- Never commit `data/` or a prepared `For the second PC` folder: they contain passwords.

## Send a pull request

1. Fork the repository and make a branch.
2. Keep it to one topic. For something big, open an issue first.
3. Say what changed and how you tested it.

By contributing, you agree that your work is shared under the [MIT License](LICENSE).
