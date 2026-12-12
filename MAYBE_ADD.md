# MAYBE_ADD.md -- ideas the user may want later (not queued)

Not tasks yet: nothing here is built until the user moves it to HUMAN_FOUND_ISSUES.md or says so.

- **Support mechs: Sapper, Medic, Davone, and their bot rule** (user 2026-11-08, after the risk rundown: "defer these three indefinitely, into MAYBE. Not sure I want to get into that. (And that means the new bot rule can wait, also.)"). Notes from the rundown: Medic is simple (heal burst + a terrain-hugging range ring like the beacon rings); Sapper is moderate (mines are replicated objects like pickups; careful: late joiners, trigger timing on lag, bot mine placement); Davone is careful (heal-over-time network volume, a heal gun outside the damage-only weapon path, Inverter Shield inside the core damage function); all three need support AI. The user's descriptions, as written:

  Bot new rule:
  Mechs without weapons aren't picked by bots when team size <4.



  Sapper: lays proximity mines, visually subtle. Medium speed, low health, no regular weapons. Mines do area damage. Ability recharge 7s. can have 5 mines active at a time. Placing a 6th deletes the oldest one with no explosion. Visually resembles a miner: brown, squat, wide domed mining hat with front light. Like a really bulky star wars pit droid.



  Medic: small, medium-fast, low health, one light. ability: heal all allies within the same radius as a beacon. Green circle denoting range, visible only to medic, painted on the ground if feasible (so that it adapts to uneven terrain). Gray with green cross emblem, green emissive accents.



  Davone: medium size, medium speed, low health, no weapons. Passive: heal all allies with a slow heal-over-time, rate dropping linearly with distance. Active: inverter shield: apply "Inverter Shield" effect to ally closest to crosshair, for 2 seconds. Inverter shield makes all damage recieved heal proportionally instead. 20s recharge.

  Has a built-in "weapon" equipped that shoots slow-moving green canisters that heal the first ally they hit.

  White with green accents. Has two antennae pointing backward at an angle. Health gun is a green emissive bump in center of chest.

- **Browser-only speed work** (user 2026-11-15: "Only do the ones relevant to desktop for now, make a note of the others in maybe-add"; the browser build is parked: 5v5 ~35-49 fps in Firefox on the T3500, the bar is 5v5 on a potato with one version). Measured / found in T420-T425:
  - **Speed-optimized web engine build**: the official web templates are compiled for small size; a custom `optimize=speed` + LTO template is untested (guess 10-25%). Needs SCons + Emscripten under `build/` (~3 GB, the user's OK) and a rebuild per Godot upgrade.
  - **Shader warm-up behind the loading screen**: WebGL has no shader cache, so first use of each material / effect hitches (55-150 ms worst frames seen). Godot's docs: show every material once while loading.
  - **WebGPU**: not in official Godot 4.6 / 4.7; community forks only, and it means a heavier renderer. Revisit when it lands upstream.
  - **Tried, no gain**: the threaded web build (Corvette 5v5 37 vs 35 fps, Badlands 27 vs 35).
  - **Texture atlas for mechs** (after T427): one texture sheet + a custom shader so each moving mech part is one draw; worth it only if the browser comes back.

- **30 Hz physics with smoothing** (from T425): would roughly halve the physics cost per second on every platform, but it changes how the game feels and how the netcode predicts; a design call for the user, not a fix.

- **Death match kill score on the HUD** (T411 follow-up; user 2026-11-16: "Don't do the Deathmatch score for now, I think it makes more sense not to know who's winning.").
- **Capture the flag** (user 2026-11-16: "defer ctf"; beacon rush is T434, free-for-all dropped: "forget about ffa"): medium -- a replicated flag (carry / drop / return), scoring + HUD, and the big part, bot roles (fetch / escort / defend); slots into the T434 mode menu (Lobby.MODES); NET_VERSION bump.
- **Fog-free aiming** (user 2026-11-20: "If it would not be expensive, make it so that fog doesn't show within the crosshair, to make aiming easier without detracting from ambiance." / on the options: "1-3 all don't sound good. Into Maybe-add, leave for now."). An exact crosshair mask is expensive here (Environment fog is in every material's shader: a second scene render for the crosshair area, ~double the draw work, or custom shaders on every material). Rejected cheap variants: mechs / enemies / near mechs ignore fog (BaseMaterial3D.disable_fog).

- **Effects ideas from the 2026-12-12 handoff, section 9 (undecided)** (docs/plans/2026-12-12_handoff.md): bullet impacts by floor material (sparks on metal, dust on concrete; needs T709) and near-miss whizzes; damaged mechs smoking and sparking as health drops; landing thud with dust and a slight camera dip; cockpit sounds (low-health alarm, overheat warning, ability-ready chime); a respawn entrance (dropping in from above).
