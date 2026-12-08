# NEEDS_HUMAN.md -- things the agent can't decide (feel, taste, design)

Each entry: date | task | what to look at | where | why the agent stopped.
Delete an entry once you've answered it (or answer inline and the agent will act).

- 2026-11-09 | T350 | Elite pilots now bring their own hangars and styles (scripts/BotNames.gd ELITE_KIT). E.g. Vantablack: 5 sniper mechs, fights from 1.8x the usual distance; Wraith: Cesh / Slip shotguns, closes to 0.6x; Inexorable: heavy MG / shotgun rushers that barely retreat; Bastion and Obsidian: shielded / Patience defenders; Sable and Deadlock: rocket / arc / aerial lock-on flankers. Every kit sticks to weapons that fit its mechs. Say if any pilot should fly something else. | scripts/BotNames.gd | FYI / taste
### This will take a while to check on. Leaving here for now.

- 2026-11-12 | 0.4.0 | The Windows build was only tested under Wine (it starts, runs as a server, a client signs up and joins). Someone on real Windows should start it once, open FIND MATCH, and play a match; say what breaks. | GitHub release v0.4.0 | needs a Windows machine (user 2026-11-12: "will do at some point")

- 2026-11-13 | T377 | Each Elite now has a death match hangar (`squad_dm` in `scripts/BotNames.gd`), my picks from their personas: e.g. Inexorable brawls in Taurus / shotguns, Deadlock swaps aerial strikes for missiles. Edit any line if you want a different squad.








- 2026-11-20 | T533 weapon flicker at range | After T533 no weapon face sits closer than 1.5 mm to a mech-body face (a 24-bit depth buffer keeps those apart out to ~25 m), but 1.5-5 mm pairs remain (e.g. Denali + MG HV: 2 mm) and can shimmer on mechs 30+ m away. Moving hardpoints can't clear them (the gaps are dense). Full fix: draw weapons a hair (~1 cm, view space) in front of the body -- the weapon kit materials become a small ShaderMaterial. Look in game for flicker on distant mechs and say if it's worth it. | tools/gd_probes/weapon_zfight.gd, scripts/WeaponVisuals.gd | user 2026-11-20: "Leave the flicker in needs-human, I'll see when I can."

- 2026-12-08 | T425 / T525 (audit, T638) | Both rows are the browser speed push: T525 aims at 60 fps 5v5 in Firefox, T425 at the browser tick. The browser stopped being a target on 2026-12-03 (T620). Close both, or keep them open for slow desktops (some steps, like the bots thinking every 2nd tick, already helped there)? Until you say, the loop leaves them alone. | SPEC.md T425, T525 | your call: what counts as the slow-machine target now
