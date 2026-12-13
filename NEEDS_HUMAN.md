# NEEDS_HUMAN.md -- things the agent can't decide (feel, taste, design)

Each entry: date | task | what to look at | where | why the agent stopped.
Delete an entry once you've answered it (or answer inline and the agent will act).

- 2026-11-09 | T350 | Elite pilots now bring their own hangars and styles (scripts/BotNames.gd ELITE_KIT). E.g. Vantablack: 5 sniper mechs, fights from 1.8x the usual distance; Wraith: Cesh / Slip shotguns, closes to 0.6x; Inexorable: heavy MG / shotgun rushers that barely retreat; Bastion and Obsidian: shielded / Patience defenders; Sable and Deadlock: rocket / arc / aerial lock-on flankers. Every kit sticks to weapons that fit its mechs. Say if any pilot should fly something else. | scripts/BotNames.gd | FYI / taste
### This will take a while to check on. Leaving here for now.

- 2026-11-12 | 0.4.0 | The Windows build was only tested under Wine (it starts, runs as a server, a client signs up and joins). Someone on real Windows should start it once, open FIND MATCH, and play a match; say what breaks. | GitHub release v0.4.0 | needs a Windows machine (user 2026-11-12: "will do at some point")

- 2026-11-13 | T377 | Each Elite now has a death match hangar (`squad_dm` in `scripts/BotNames.gd`), my picks from their personas: e.g. Inexorable brawls in Taurus / shotguns, Deadlock swaps aerial strikes for missiles. Edit any line if you want a different squad.









- 2026-12-09 | T655 Godot 4.6.3 | The project now runs on Godot 4.6.3 (suite 260/260, release builds export and start). Two things only you can do: (1) play or open a few maps on your real screen (say Giza, Corvette, Swamp) and say if anything looks different; (2) put 4.6.3 on your second machine too (official `Godot_v4.6.3-stable_linux.x86_64`, then `godot --headless --import` in its clone) -- LAN games need both on the same build. | ~/bin/godot | your screen, your other machine


- 2026-12-09 | T663 / T664 / T665 new content | Three new things, built by helper agents and merged: EIGER (heavy, WALL on SPACE: an 8 s barrier that blocks shots and mechs both ways), the FROST BEAM (light / heavy: low damage, slows what it holds), and QUARRY (a small 156 m map). Play a few matches with each and say what feels off -- numbers to tune: Eiger 850 HP / walk 1.3 / wall 8 s up, 20 s recharge; frost 4 / 8 DPS, 40 / 50 m, 60% walk speed; Quarry's colors and cover. Renders: docs/review/T663/ (Eiger). LAN: everyone needs this build (network version 10). | in game | feel

- 2026-12-10 T676: the fog curtains now stand outside the map walls (1-19 m out, MapScene.FOG_LAYERS). The horizon is still fogged, but a bit more sky shows above the edge and the ground near the wall is crisper -- see docs/review/T676/. Tune the distances / opacities if the edge looks too hard now.


- 2026-12-11 | T683 scoped aim | The aim tool now tells scoped shots from unscoped ones, but every recording so far is unscoped. Play a match or two with RECORD MATCHES on (Settings) and use the sniper's scope a fair bit; I'll fit the bots' scoped aim from it. | Settings > RECORD MATCHES | a recording

- 2026-12-12 | T650 balance, rounds 3-4 | Bots after your changes (swap 50 = average, elite / human): heavies stay weak wherever beacons matter -- beacons: Denali 3/1, Everest 6/1, Vesuvius 10/3, Kanchenjunga 15/13; BEACON RUSH ranks the same (fast mechs 76-100, Denali 3/2, Everest 3/2, Vesuvius 9/4), so rush doesn't favor heavies for bots. Deathmatch is the mirror (Denali 96/91, Vesuvius 92/92, Everest 89/74; Taurus still 10/7 there, 86/88 in beacons). Your call: accept heavies as deathmatch mechs, or a lever for them in beacon modes (e.g. capture faster with more of your team in the ring, or a heavy-only objective bonus)? I won't change balance until you say. | docs/review/T650/round4.txt | a design choice

- 2026-12-13 | T740 Badlands navmesh | I couldn't find "a couple of hills wrong" on my own. The bots' map (navmesh) follows the ground almost everywhere: it's on less than 0.5% of the ground over 50 deg, and the canyon walls are correctly off it. What's left is a thin rim along the canyon walls and the map's edge slopes, where it sits 1-6 m above the steep ground (blue in docs/review/T740/badlands_nav.png: green = on the map, red = buildings / rocks, gray = too steep, magenta = steep ground with navmesh). Which hills did you mean -- where on the map (near a spawn, a canyon end, a beacon), and what went wrong there: bots walking up something they can't climb, avoiding ground they could walk, or the debug navmesh drawn floating / buried? | docs/review/T740/badlands_nav.png | need the location
