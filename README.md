# GeddesWorks Maxed

Collin's Horizon (Minecraft 26.4.1) setup for friends who play on mcsurvival.geddesworks.com. For Windows.

## For friends

1. Install [Horizon](https://github.com/horizon-rust/horizon/releases/latest) and sign in with the Microsoft account that owns Minecraft: Java Edition.
2. Download [Maxed-Setup.cmd](https://raw.githubusercontent.com/GeddesWorks/maxed-friends-pack/main/Maxed-Setup.cmd) (right-click, Save link as) and open it. Windows may warn that the publisher is unknown, because the file isn't signed. You can read it first in Notepad.
3. From then on, start the game with the **Maxed** shortcut on your desktop. It gets the newest pack, then starts Horizon.

Your worlds, settings and anything you add stay when the pack updates. A mod you turn off stays off. The pack has its own profile, "GeddesWorks Maxed", so your other Horizon profiles are not touched.

If the game is slow, turn the shader off or lower the render distance in Video Settings.

To remove it, delete the "GeddesWorks Maxed" profile in the launcher, the desktop shortcut, and the folder `%LOCALAPPDATA%\GeddesWorksMaxed`.

**What the script does:** `Maxed.ps1` runs without administrator rights and changes no Windows setting. It downloads only from this repository, Horizon's mod registry and Modrinth, checks every file against the SHA-256 in `pack.json`, and accepts only sandboxed mods, resource packs and shader packs.

## For Collin

Change Maxed, close Horizon, and open `Publish.cmd`. It shows what changed and asks before it publishes. Mods must be in Horizon's registry or listed under `ownMods` in `tools/pack.config.json`; packs and shaders must be on Modrinth.

## Credits and licenses

Mods, resource packs and the shader belong to their authors and download from their own pages (the links are in `pack.json`). Hosted here:

- **Elytra Banking**: GPL-3.0-only, source in `source/elytra_banking`. Behaves like [Do a Barrel Roll](https://github.com/enjarai/do-a-barrel-roll) by enjarai.
- **Rain on Blocks**: MIT, source in `source/rain_on_blocks`.
- **JEI for Horizon** 0.5.1 with a fix: MIT, by mezz, Dinorap4009 and Hark. [Original source](https://github.com/redere1234/jei-horizon); our change is `source/jei_horizon/local-fix.patch`.
