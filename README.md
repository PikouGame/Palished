# Palished

Small UI improvements for a smoother day in Palworld.

- **R** repairs the selected item at a repair bench.
- **Ctrl+R** opens the normal **Repair All** confirmation.
- Repair buttons show their keyboard shortcuts while preserving the game's current language.
- The main weapon tile shows Palworld's own fist and localized Unarmed name when you select your bare hands.
- A compact bar and percentage show the equipped tool's durability in the weapon HUD. Blue normally, red below 20%, like the game's own item gauge.
- Accessory and Food slots align with Weapon, with consistent spacing between the three equipment sections.
- The right equipment column has evenly spaced groups, with Sphere Module's bottom aligned to the last accessory row.
- The craft ring over a workbench glides from one progress update to the next instead of jumping, and finishes its turn before the next item starts.
- A workbench's craft panel shows the time left on its whole queue next to the count ("48 /110  0:32"), counting down every second at the game's own pace.
- On the compass, a supply drop shows what really fell: a bandit crate or a meteorite.
- On the compass, a field boss or bounty within 300 m (the same distance as a fast-travel statue) shows with the world map's own icon: "?" while its place is still hidden, its portrait once found, with a boss badge until you defeat it, then the game's blue check.
- The base panel counts Pal beds against the Pals that actually sleep. Insomnia Pals and Dark Pals work through the night, so they no longer set off "Pals without Pal beds will get stressed!".
- Every feature can be turned off in `config.lua`.

Repair shortcuts only act in the repair-bench menu. Disabled buttons remain disabled, the pending-repair overlay blocks repeat requests, and the game/server keeps its normal repair costs. The HUD reads durability; it does not change it. The craft ring, the craft time, the compass icons and the bed count only change what is drawn: crafting, supply drops, bosses, Pals, beds and rewards stay the game's.

## Install

**Client only.** Requires a compatible [UE4SS Experimental (Palworld)](https://www.nexusmods.com/palworld/mods/2237) installation; no server mod is required. UE4SS is not bundled. The loader must provide `ExecuteInGameThreadWithDelay` and `LoopInGameThreadWithDelay` (available in the tested Palworld fork **2281fa31**); otherwise Palished stops at load with a message in the log. The craft ring and the craft time also need `CancelDelayedAction` from the same fork; without it only those two are left out, with a line in the log.

1. Close Palworld. Extract the `Palished` folder into your existing UE4SS `Mods` folder, usually `Pal/Binaries/Win64/ue4ss/Mods/`. Keep its `Icons` folder beside `Scripts`: the compass pictures are read from it.
2. Use the loader you already have. For a Workshop-installed UE4SS loader, its mod folder may instead be `Mods/NativeMods/UE4SS/Mods/`.
3. Keep the included `enabled.txt`. If your loader uses an explicit mods list, enable `Palished` there without replacing the other entries.
4. UE4SS hot reload uses Ctrl+R by default, which conflicts with Repair All. In your existing `UE4SS-settings.ini`, set `EnableHotReloadSystem = 0`, or change `HotReloadKey`.
5. Restart Palworld. Open a repair bench to use R or Ctrl+R; equip a tool to see its durability; work at a bench to see the ring and the time left.

**Turning a feature off:** open `config.lua` in the `Palished` folder, set that feature's line to `false`, and restart Palworld. A missing line keeps the feature on. Keep your `config.lua` when you update.

**Updating from 1.1.2 or earlier?** Delete the old mod folder and its line in the loader's mods list first, so that two copies never run together; see `INSTALL.txt`.

Remove only the `Palished` folder and its loader-list entry while the game is closed. No direct save or item edits are performed.

## Version and testing

Current release: **1.3.1-beta**: it fixes a game crash with the compass boss icons after a return to the title screen (25 trips from the author's server to the title screen and back ran without it; 1.3.0 crashed on the 7th). New in 1.3.0, seen in game by the author on his dedicated server: the craft ring's glide, the time left at a workbench, the compass pictures for supply drops, boss icons on the compass, and the bed count at two bases. On 1.2.0 the author confirmed R and Ctrl+R at the repair bench, and that session's log and captures show the key hints, the durability display and the equipment alignment at work. The unarmed HUD was last confirmed in game on 1.1.2.
Tested on Palworld **1.0.5.102999**, UE4SS Palworld fork **2281fa31**, running Windows executables through Wine/Proton. Automated checks cover menu/disabled-button guards, native repair routes, Ctrl priority, cooldown, localized button hints, the durability HUD, the unarmed icon, the equipment layout, the craft ring (also at a dedicated server's uneven pace), the craft time, the compass markers and boss icons, the bed count, and the feature switches of `config.lua`.

Not verified across other game/loader versions, native Windows OS installations, controller bindings, or other HUD mods. The new features have not been checked in a single-player world yet. A randomizer world's substitute bosses are not followed: the compass shows the boss of the game's own boss list. UI names may change in future game updates. The durability HUD is for the equipped tool/weapon, not every inventory item.

## Share your experience

We’d love to hear how Palished feels in your game! Leave a comment, share your experience, or [report a bug](https://github.com/leloraxe/Palished/issues) so we can investigate and improve it. For bugs, include your game/UE4SS versions, what you expected, and steps to reproduce. Remove personal information before sharing logs.

## Credits and permissions

Made with OpenAI Codex and Claude under LeLorax's direction. The Lua code, tests and documentation are AI-generated. The author tested the mod in game. The screenshot is actual gameplay, not generated imagery. No AI service runs inside the mod.

Unofficial Palworld mod, not affiliated with Pocketpair. All rights reserved; download and use are allowed. Reuploads, published modifications and reuse require permission. See [LICENSE.txt](LICENSE.txt).

## Build

```sh
lua tests/test_repair.lua ./
lua tests/test_durability.lua ./
lua tests/test_unarmed.lua ./
lua tests/test_equipment_layout.lua ./
lua tests/test_craft_ring.lua ./
lua tests/test_craft_time.lua ./
lua tests/test_supply_markers.lua ./
lua tests/test_boss_markers.lua ./
lua tests/test_bed_count.lua ./
lua tests/test_settings.lua ./
python3 tools/package.py
```

The archive contains only the mod's Lua scripts, its settings file, its two compass pictures, enable marker, installation notes and license. Development tools and game assets are not bundled.
