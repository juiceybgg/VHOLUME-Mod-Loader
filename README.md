# VHOLUME Mod Loader

One window to install, update and remove my VHOLUME mods. Use it if you want more than one at the same time.

**[Download 0.2.3](https://github.com/juiceybgg/VHOLUME-Mod-Loader/releases/download/v0.2.3/VHOLUME-Mod-Loader-0.2.3.zip)**

Windows. [Changelog](CHANGELOG.md). [Older versions](https://github.com/juiceybgg/VHOLUME-Mod-Loader/releases)

![The Mod Loader window](docs/mod-loader.png)

## Mods it handles

- [Shuffle%](https://github.com/juiceybgg/ShufflePercent): random runs, challenges and playlists
- [GhostView](https://github.com/juiceybgg/GhostView): keep leaderboard ghosts and watch two side by side
- [Run Clipper](https://github.com/juiceybgg/RunClipper): cuts a clip of every finished run out of your OBS recording (made for my own setup)
- [Routebook](https://github.com/juiceybgg/Routebook): routes, checkpoints, splits and run history (pre-release)
- [CoopRun](https://github.com/juiceybgg/CoopRun): run the campaign together in a lobby, host only (pre-release, early test)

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

## Game updated?

Press **Install / Update**. If a mod still does not work, check its page for a new version.

<details>
<summary>No new version yet? Go back to the matching game version</summary>

1. Press Win+R, enter `steam://open/console`.
2. Run the command for those mod versions from the table and wait for *Depot download complete*. The download lands in `steamapps\content\app_4131730\depot_4131731` inside your Steam folder.
3. Copy the downloaded files over your VHOLUME folder, then press **Install / Update**.

Steam can update the game again later. Verify integrity of game files gets you back to the latest version.

<!-- versions -->
| Mod versions | VHOLUME Steam build | Game updated | Steam console command for that game version |
|---|---|---|---|
| [Shuffle% 1.2.1](https://github.com/juiceybgg/ShufflePercent/releases/tag/v1.2.1), [GhostView 1.6.1](https://github.com/juiceybgg/GhostView/releases/tag/v1.6.1), [Run Clipper 0.4.2](https://github.com/juiceybgg/RunClipper/releases/tag/v0.4.2), [Routebook 3.17.1](https://github.com/juiceybgg/Routebook/releases/tag/v3.17.1), [CoopRun 0.5.0](https://github.com/juiceybgg/CoopRun/releases/tag/v0.5.0) | 27527208 | 2026-12-19 | `download_depot 4131730 4131731 6880566466159715338` |

<!-- /versions -->

</details>

## Good to know

- It downloads each mod's latest release from its GitHub page, checks the file against the published checksum and runs that mod's own installer.
- Python is needed for one install step. If a download does not include it and your PC has none, you are asked before a portable copy is fetched.
- Already installed a mod by hand? The loader picks it up. Do not run an old RESTORE.cmd after a game update.
- If anything goes wrong: Steam, right-click VHOLUME, Properties, Installed Files, Verify integrity of game files.
- Unofficial fan project. Use at your own risk.
