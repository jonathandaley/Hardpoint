# NEEDS_HUMAN.md -- things the agent can't decide (feel, taste, design)

Each entry: date | task | what to look at | where | why the agent stopped.
Delete an entry once you've answered it (or answer inline and the agent will act).

- 2026-11-09 | T350 | Elite pilots now bring their own hangars and styles (scripts/BotNames.gd ELITE_KIT). E.g. Vantablack: 5 sniper mechs, fights from 1.8x the usual distance; Wraith: Cesh / Slip shotguns, closes to 0.6x; Inexorable: heavy MG / shotgun rushers that barely retreat; Bastion and Obsidian: shielded / Patience defenders; Sable and Deadlock: rocket / arc / aerial lock-on flankers. Every kit sticks to weapons that fit its mechs. Say if any pilot should fly something else. | scripts/BotNames.gd | FYI / taste
### This will take a while to check on. Leaving here for now.

- 2026-11-12 | 0.4.0 | The Windows build was only tested under Wine (it starts, runs as a server, a client signs up and joins). Someone on real Windows should start it once, open FIND MATCH, and play a match; say what breaks. | GitHub release v0.4.0 | needs a Windows machine (user 2026-11-12: "will do at some point")

- 2026-11-13 | T377 | Each Elite now has a death match hangar (`squad_dm` in `scripts/BotNames.gd`), my picks from their personas: e.g. Inexorable brawls in Taurus / shotguns, Deadlock swaps aerial strikes for missiles. Edit any line if you want a different squad.









- 2026-12-09 | T655 Godot 4.6.3 | The project now runs on Godot 4.6.3 (suite 260/260, release builds export and start). Two things only you can do: (1) play or open a few maps on your real screen (say Giza, Corvette, Swamp) and say if anything looks different; (2) put 4.6.3 on your second machine too (official `Godot_v4.6.3-stable_linux.x86_64`, then `godot --headless --import` in its clone) -- LAN games need both on the same build. | ~/bin/godot | your screen, your other machine



- 2026-12-10 T676: the fog curtains now stand outside the map walls (1-19 m out, MapScene.FOG_LAYERS). The horizon is still fogged, but a bit more sky shows above the edge and the ground near the wall is crisper -- see docs/review/T676/. Tune the distances / opacities if the edge looks too hard now.


- 2026-12-12 | T650 balance, rounds 3-4 | Bots after your changes (swap 50 = average, elite / human): heavies stay weak wherever beacons matter -- beacons: Denali 3/1, Everest 6/1, Vesuvius 10/3, Kanchenjunga 15/13; BEACON RUSH ranks the same (fast mechs 76-100, Denali 3/2, Everest 3/2, Vesuvius 9/4), so rush doesn't favor heavies for bots. Deathmatch is the mirror (Denali 96/91, Vesuvius 92/92, Everest 89/74; Taurus still 10/7 there, 86/88 in beacons). Your call: accept heavies as deathmatch mechs, or a lever for them in beacon modes (e.g. capture faster with more of your team in the ring, or a heavy-only objective bonus)? I won't change balance until you say. USER 2026-12-13: "I'll keep thinking about it. I want them to be useful in rush, at least. Suggest a few fixes that don't change gameplay too much." -- My suggestions (in rush a team spawns at any beacon it holds, and any enemy in the ring already blocks a capture, so a heavy holds a beacon just by surviving there): (1) BOTS GUARD HELD BEACONS -- AI only: slow bots sit on a beacon their team holds instead of hunting; the weak numbers are all bot-flown, so this may be most of it, and humans play exactly as before. (2) QUICKER RESPAWN AT A HELD BEACON for heavies, ~2 s off the timer: they can't walk to the fight fast, but they arrive sooner. (3) DUG IN -- a heavy inside its own team's beacon ring takes ~15% less damage; nothing changes anywhere else. (4) ABILITY READY ON A BEACON SPAWN -- a heavy that spawns at a beacon has its ability charged (Denali can anchor, Kanchenjunga avalanche at once). My pick: 1 first (no gameplay change), add 2 if the numbers still lag. None of them touch capture speed. Pick any, all or none. | docs/review/T650/round4.txt | a design choice
