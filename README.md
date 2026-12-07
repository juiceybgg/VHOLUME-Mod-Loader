# VHOLUME Mod Loader

One window to install, update and remove my VHOLUME mods. Use it if you want more than one at the same time.

**[Download 0.2.0](https://github.com/juiceybgg/VHOLUME-Mod-Loader/releases/download/v0.2.0/VHOLUME-Mod-Loader-0.2.0.zip)**

Windows. [Changelog](CHANGELOG.md)

![The Mod Loader window](docs/mod-loader.png)

## Mods it handles

- [Shuffle%](https://github.com/juiceybgg/ShufflePercent): random runs, challenges and playlists
- [GhostView](https://github.com/juiceybgg/GhostView): keep leaderboard ghosts and watch two side by side
- [VHOLUME Ranked](https://github.com/juiceybgg/VHOLUME-Ranked): ranked 1v1 and Open matches (test build)

## Use it

1. Unzip anywhere (not inside the game folder).
2. Close VHOLUME and run `MOD-LOADER.cmd`.
3. Tick the mods you want, then press **Install / Update**.

| Button | What it does |
|---|---|
| Install / Update | Installs the ticked mods and updates the ones you already have. Press this after a VHOLUME update. |
| Uninstall | Removes the ticked mods. The others stay. |
| Reset game (no mods) | Removes every mod and puts the original game file back. |

The window also shows what is installed, what is out of date and anything that would clash. Click a mod to see what is new in it. New mods of mine show up in the list by themselves, and the loader offers its own update when there is one.

On 0.1.0? Download this one once; from here on it updates itself.

A game window opens and closes by itself while mods are built. Your saved data is kept.

## Good to know

- It downloads each mod's latest release from its GitHub page, checks the file against the published checksum and runs that mod's own installer.
- Python is needed for one install step. If a download does not include it and your PC has none, you are asked before a portable copy is fetched.
- Already installed a mod by hand? The loader picks it up. Do not run an old RESTORE.cmd after a game update.
- If anything goes wrong: Steam, right-click VHOLUME, Properties, Installed Files, Verify integrity of game files.
- Unofficial fan project. Use at your own risk.
