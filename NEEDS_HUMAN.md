# NEEDS_HUMAN.md -- things the agent can't decide (feel, taste, design)

Each entry: date | task | what to look at | where | why the agent stopped.
Delete an entry once you've answered it (or answer inline and the agent will act).

- 2026-11-09 | T350 | Elite pilots now bring their own hangars and styles (scripts/BotNames.gd ELITE_KIT). E.g. Vantablack: 5 sniper mechs, fights from 1.8x the usual distance; Wraith: Cesh / Slip shotguns, closes to 0.6x; Inexorable: heavy MG / shotgun rushers that barely retreat; Bastion and Obsidian: shielded / Patience defenders; Sable and Deadlock: rocket / arc / aerial lock-on flankers. Every kit sticks to weapons that fit its mechs. Say if any pilot should fly something else. | scripts/BotNames.gd | FYI / taste
### This will take a while to check on. Leaving here for now.

- 2026-11-12 | 0.4.0 | The Windows build was only tested under Wine (it starts, runs as a server, a client signs up and joins). Someone on real Windows should start it once, open FIND MATCH, and play a match; say what breaks. | GitHub release v0.4.0 | needs a Windows machine (user 2026-11-12: "will do at some point")

- 2026-11-13 | T377 | Each Elite now has a death match hangar (`squad_dm` in `scripts/BotNames.gd`), my picks from their personas: e.g. Inexorable brawls in Taurus / shotguns, Deadlock swaps aerial strikes for missiles. Edit any line if you want a different squad.









- 2026-12-09 | T655 Godot 4.6.3 | The project now runs on Godot 4.6.3 (suite 260/260, release builds export and start). Two things only you can do: (1) play or open a few maps on your real screen (say Giza, Corvette, Swamp) and say if anything looks different; (2) put 4.6.3 on your second machine too (official `Godot_v4.6.3-stable_linux.x86_64`, then `godot --headless --import` in its clone) -- LAN games need both on the same build. | ~/bin/godot | your screen, your other machine



- 2026-12-10 T676: the fog curtains now stand outside the map walls (1-19 m out, MapScene.FOG_LAYERS). The horizon is still fogged, but a bit more sky shows above the edge and the ground near the wall is crisper -- see docs/review/T676/. Tune the distances / opacities if the edge looks too hard now.


- 2026-12-12 | T650 balance, rounds 3-4 | Bots after your changes (swap 50 = average, elite / human): heavies stay weak wherever beacons matter -- beacons: Denali 3/1, Everest 6/1, Vesuvius 10/3, Kanchenjunga 15/13; BEACON RUSH ranks the same (fast mechs 76-100, Denali 3/2, Everest 3/2, Vesuvius 9/4), so rush doesn't favor heavies for bots. Deathmatch is the mirror (Denali 96/91, Vesuvius 92/92, Everest 89/74; Taurus still 10/7 there, 86/88 in beacons). Your call: accept heavies as deathmatch mechs, or a lever for them in beacon modes (e.g. capture faster with more of your team in the ring, or a heavy-only objective bonus)? I won't change balance until you say. USER 2026-12-13: "I'll keep thinking about it. I want them to be useful in rush, at least. Suggest a few fixes that don't change gameplay too much." -- USER 2026-12-13 on my four: "1 would make it worse, 2 there's no timer, 3 is ok, I'll think about it, 4 also doesn't make sense." -> still open: DUG IN (a heavy inside its own team's beacon ring takes ~15% less damage), or something else. | docs/review/T650/round4.txt | a design choice

- 2026-12-13 | T683 scoped aim | Your recordings aren't on this machine (only two from Nov 3 here, in ~/.local/share/godot/app_userdata/Hardpoint/sessions). Two things: (1) recordings only note the scope from a build made on/after Dec 11 -- the v0.9.0 release (Dec 8) doesn't, so ones from it can't be used; (2) if you play on another machine, copy its sessions folder (same path there; on Windows %APPDATA%\Godot\app_userdata\Hardpoint\sessions) into ~/hardpoint/build/recordings/ here. Each recording keeps only the newest 3 matches, so play a match or two using the scope from a current build, then copy. Want me to export a fresh build for that? | sessions folder | recordings from a new build

- 2026-12-13 | T713 / T716 LISTEN LIST -- ON HOLD: reverted 2026-12-15 (T760) | Stand-ins from your Kenney pack, cut by tools/audio/ability_sounds.py; the files are in audio/sfx/abilities/ (play them straight from there, or in a match). Abilities: dash (Swift) = dash; charge (Taurus) = charge_start, then charge_loop hums while charging; jump heal (Pegasus) = jump_heal; stealth (Cesh) = cloak_on / cloak_off; anchor (Denali) = anchor_lock / anchor_release; field repair (Heron) = repair_on, then repair_loop hums while it runs; avalanche (Kanchenjunga) = aval_windup / aval_land; wall (Eiger) = wall_raise / wall_sink. Death: death_boom (the wreck), eject_pop (alarm beeps + pyro bang) and eject_whoosh (the pod's rocket). Say which to keep, which to redo (and how: lower, sharper, less like X), or drop in your own file under the same name. | audio/sfx/abilities/ | your ears
- 2026-12-13 | T747 LISTEN LIST (footsteps + servo) -- ON HOLD: reverted 2026-12-15 (T760) | Same generator as the footsteps (tools/audio/footstep_sounds.py), files in audio/sfx/mech/. Each footstep now also plays a quiet floor layer 6 dB under the thud: step_metal (Factory, Corvette), step_grit (concrete and rock: City, Caldera, Quarry, Math Temple, Badlands and Forest rocks), step_dirt (Badlands, Forest), step_soft (Giza sand, Glacier snow), step_ice (Glacier ice and lake), step_wet (Swamp mud and water). servo_whir plays as each leg lifts, between the steps: higher and quieter on lights, lower on heavies, always under the steps (light -26 dB, medium -18, heavy -15). Easiest test: walk a Denali on Factory, then on Giza. Say louder / quieter / drop for the layers and the servo separately. | audio/sfx/mech/ | your ears
- 2026-12-14 | T754 LISTEN LIST + LOOK (drop pods) -- ON HOLD: reverted 2026-12-15 (T760) | Stand-in sounds, no new files: the descent plays eject_whoosh (pitch 0.9 light .. 0.55 heavy) as the pod starts to fall, the impact plays aval_land (pitch 1.25 light .. 0.65 heavy, +2 dB). Say if either should be its own sound. Also look at the ride: start a match in a light and in a heavy, watch the hangar (pod closes, hatch opens, ~2.3 s), the fall (~5 s, heat streaks) and the landing shake; say more / less shake, longer / shorter, and whether bystanders' tiny shake is noticeable. GRAPHICS > CINEMATICS off skips the hangar; the fall fills that time (the timing is the same for everyone). | scripts/DropPod.gd | your ears + eyes
