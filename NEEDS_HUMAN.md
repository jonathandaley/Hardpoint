# NEEDS_HUMAN.md -- things the agent can't decide (feel, taste, design)

Each entry: date | task | what to look at | where | why the agent stopped.
Delete an entry once you've answered it (or answer inline and the agent will act).

- 2026-11-09 | T350 | Elite pilots now bring their own hangars and styles (scripts/BotNames.gd ELITE_KIT). E.g. Vantablack: 5 sniper mechs, fights from 1.8x the usual distance; Wraith: Cesh / Slip shotguns, closes to 0.6x; Inexorable: heavy MG / shotgun rushers that barely retreat; Bastion and Obsidian: shielded / Patience defenders; Sable and Deadlock: rocket / arc / aerial lock-on flankers. Every kit sticks to weapons that fit its mechs. Say if any pilot should fly something else. | scripts/BotNames.gd | FYI / taste
### This will take a while to check on. Leaving here for now.

- 2026-11-12 | 0.4.0 | The Windows build was only tested under Wine (it starts, runs as a server, a client signs up and joins). Someone on real Windows should start it once, open FIND MATCH, and play a match; say what breaks. | GitHub release v0.4.0 | needs a Windows machine (user 2026-11-12: "will do at some point")

- 2026-11-13 | T377 | Each Elite now has a death match hangar (`squad_dm` in `scripts/BotNames.gd`), my picks from their personas: e.g. Inexorable brawls in Taurus / shotguns, Deadlock swaps aerial strikes for missiles. Edit any line if you want a different squad.








- 2026-11-20 | T533 weapon flicker at range | After T533 no weapon face sits closer than 1.5 mm to a mech-body face (a 24-bit depth buffer keeps those apart out to ~25 m), but 1.5-5 mm pairs remain (e.g. Denali + MG HV: 2 mm) and can shimmer on mechs 30+ m away. Moving hardpoints can't clear them (the gaps are dense). Full fix: draw weapons a hair (~1 cm, view space) in front of the body -- the weapon kit materials become a small ShaderMaterial. Look in game for flicker on distant mechs and say if it's worth it. | tools/gd_probes/weapon_zfight.gd, scripts/WeaponVisuals.gd | user 2026-11-20: "Leave the flicker in needs-human, I'll see when I can."

- 2026-12-08 | T647 design review | Your picks, any order (details in my reply / SPEC T647): (1) progression horizon -- XP stops mattering at level 20 (~65 matches, 3 skill points never usable) while maxing skills by coins takes ~9,000 matches: cap the level at 17, turn XP past the cap into coins, flatten the coin costs, or leave it? (2) LAN fairness -- skills give a veteran up to +18% damage / +24% HP / -72% spread over a new friend: add a lobby "equal footing" switch (skills off for everyone), or leave it? (3) Taurus / Denali in beacons, now that faster capture is out -- my pick: change how balance is measured first (beacons runs with mixed squads, as real teams are; one-mech teams make beacons a speed race); or a small walk-speed bump; or accept them as deathmatch / defense mechs. (4) replayability -- an Elite gauntlet (beat each of the 12 named Elite pilots in their own hangars and styles, tracked in the profile), career stats in the hangar, a random map + mode quick match: which, if any? (5) T648 renames the MEDIUM difficulty to SKILLED -- say a different word if you like. | SPEC T646 / T647 / T648 | design calls

- 2026-12-09 | T645 Godot upgrade | Godot 4.6.3 and 4.7.2 both pass the full suite (260/260, same as our 4.6.2) and render the same in a test scene. 4.6.3 is a drop-in maintenance update (it has a thread-safety fix that may be behind the rare crash, T611); 4.7.2 brings a newer Jolt physics with many fixes. Upgrade to 4.6.3 now, 4.7.2 later, or stay? (An upgrade means a new ~/bin/godot, new export templates, and a quick look at a few maps on your screen.) | SPEC T645 | your machine, your call
