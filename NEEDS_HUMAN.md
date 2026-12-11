# NEEDS_HUMAN.md -- things the agent can't decide (feel, taste, design)

Each entry: date | task | what to look at | where | why the agent stopped.
Delete an entry once you've answered it (or answer inline and the agent will act).

- 2026-11-09 | T350 | Elite pilots now bring their own hangars and styles (scripts/BotNames.gd ELITE_KIT). E.g. Vantablack: 5 sniper mechs, fights from 1.8x the usual distance; Wraith: Cesh / Slip shotguns, closes to 0.6x; Inexorable: heavy MG / shotgun rushers that barely retreat; Bastion and Obsidian: shielded / Patience defenders; Sable and Deadlock: rocket / arc / aerial lock-on flankers. Every kit sticks to weapons that fit its mechs. Say if any pilot should fly something else. | scripts/BotNames.gd | FYI / taste
### This will take a while to check on. Leaving here for now.

- 2026-11-12 | 0.4.0 | The Windows build was only tested under Wine (it starts, runs as a server, a client signs up and joins). Someone on real Windows should start it once, open FIND MATCH, and play a match; say what breaks. | GitHub release v0.4.0 | needs a Windows machine (user 2026-11-12: "will do at some point")

- 2026-11-13 | T377 | Each Elite now has a death match hangar (`squad_dm` in `scripts/BotNames.gd`), my picks from their personas: e.g. Inexorable brawls in Taurus / shotguns, Deadlock swaps aerial strikes for missiles. Edit any line if you want a different squad.








- 2026-11-20 | T533 weapon flicker at range | After T533 no weapon face sits closer than 1.5 mm to a mech-body face (a 24-bit depth buffer keeps those apart out to ~25 m), but 1.5-5 mm pairs remain (e.g. Denali + MG HV: 2 mm) and can shimmer on mechs 30+ m away. Moving hardpoints can't clear them (the gaps are dense). Full fix: draw weapons a hair (~1 cm, view space) in front of the body -- the weapon kit materials become a small ShaderMaterial. Look in game for flicker on distant mechs and say if it's worth it. | tools/gd_probes/weapon_zfight.gd, scripts/WeaponVisuals.gd | user 2026-11-20: "Leave the flicker in needs-human, I'll see when I can."

- 2026-12-09 | T655 Godot 4.6.3 | The project now runs on Godot 4.6.3 (suite 260/260, release builds export and start). Two things only you can do: (1) play or open a few maps on your real screen (say Giza, Corvette, Swamp) and say if anything looks different; (2) put 4.6.3 on your second machine too (official `Godot_v4.6.3-stable_linux.x86_64`, then `godot --headless --import` in its clone) -- LAN games need both on the same build. | ~/bin/godot | your screen, your other machine

- 2026-12-09 | T656 coin pace | You: "Those coins might be too generous, I'll see what it feels like." Skill upgrades now cost 15, 20, 25, 30, 35, 40, 50, 55, 65, 75, 85 coins (levels 2-12; ~120 matches to max every skill). A win pays 75 + pickups + kill coins, a loss 20. Say a multiplier (x2 = ~240 matches) or new numbers and I'll change the one list. | autoloads/game/Progression.gd _SKILL_COSTS | feel

- 2026-12-09 | T663 / T664 / T665 new content | Three new things, built by helper agents and merged: EIGER (heavy, WALL on SPACE: an 8 s barrier that blocks shots and mechs both ways), the FROST BEAM (light / heavy: low damage, slows what it holds), and QUARRY (a small 156 m map). Play a few matches with each and say what feels off -- numbers to tune: Eiger 850 HP / walk 1.3 / wall 8 s up, 20 s recharge; frost 4 / 8 DPS, 40 / 50 m, 60% walk speed; Quarry's colors and cover. Renders: docs/review/T663/ (Eiger). LAN: everyone needs this build (network version 10). | in game | feel

- 2026-12-10 T676: the fog curtains now stand outside the map walls (1-19 m out, MapScene.FOG_LAYERS). The horizon is still fogged, but a bit more sky shows above the edge and the ground near the wall is crisper -- see docs/review/T676/. Tune the distances / opacities if the edge looks too hard now.

- 2026-12-11 | T685 lore pass | The before / after list is in docs/review/T685/lore.md: 6 weapon texts and 2 mech texts change (no weapon names a mech any more, Kestrel no longer "hangs over a fight", ARC's close-range bonus gets a mention). Say yes, or say which lines to change, and I'll apply it. | docs/review/T685/lore.md | your yes

- 2026-12-11 | T683 scoped aim | The aim tool now tells scoped shots from unscoped ones, but every recording so far is unscoped. Play a match or two with RECORD MATCHES on (Settings) and use the sniper's scope a fair bit; I'll fit the bots' scoped aim from it. | Settings > RECORD MATCHES | a recording
