# Hardpoint

Squad-based mech battles in chunky pixel 3D. Pick five mechs, bolt guns onto their hardpoints,
and fight 5 v 5 over beacons -- against bots or other people.

![A match on Giza](docs/screenshot.jpg)

- **15 mechs** from a 175 HP scout to a 1000 HP shielded wall, most with an ability on SPACE:
  stealth, a dash, a healing jump, field repair, a ramming charge, a planted ANCHOR, an AVALANCHE leap, a WALL.
- **14 weapon families**: rifle, sniper, machine gun, shotgun, inferno, rockets, lock-on missiles,
  swarm, laser, rime (a freezing spray: slows what it holds), arc, mortar, orbital strike and Patience.
- **11 maps** (one small, for 1 v 1s), **3 modes**, bots from Easy to Elite (on Hard and Elite, named pilots with their own hangars and styles).
- Runs on old hardware: built and tested on a 2009 workstation, aiming for 5 v 5 on a potato.

## Play

Download the newest build from [Releases](https://github.com/jonathandaley/Hardpoint/releases):
`hardpoint_X.Y.Z.x86_64` (Linux) or `hardpoint_X.Y.Z.exe` (Windows). No install.

```bash
chmod +x hardpoint_X.Y.Z.x86_64 && ./hardpoint_X.Y.Z.x86_64   # Linux
```

On Windows the `.exe` isn't code-signed: at "Windows protected your PC" click **More info**,
then **Run anyway**.

- **Single player:** FIND MATCH > SINGLE PLAYER -- pick a map, a mode and how many bots.
- **LAN:** FIND MATCH > HOST on one machine, JOIN from the others (or a headless host: the flags in
  [`docs/DEVELOPING.md`](docs/DEVELOPING.md)). Your rating, XP and coins live in your local profile.
- The official online server and accounts were retired (2026-11-28); the code is kept at the git
  tag `online-archive`.

## Modes

| Mode | Win |
|---|---|
| **Beacons** | Both teams start at 1300 points; every beacon you hold drains the enemy's. First to 0 loses -- or run out of mechs. |
| **Beacon rush** | Beacons, and your team can also spawn at any beacon it holds (unless it's contested). |
| **Death match** | No beacons. Most kills when the 15 minute clock runs out; wiping out a team ends it early. |

Each player brings a squad of up to five mechs. When one dies you pick the next and where it drops in.

## Mechs

| Mech | Class | HP | Hardpoints | Special |
|---|---|---|---|---|
| Slip | Light | 175 | 1 light | the fastest chassis |
| Cesh | Light | 175 | 1 light | STEALTH: invisible to enemy sensors for 24 s |
| Swift | Light | 200 | 1 light | DASH: two quick 5 m bursts, recharging one at a time |
| Seeker | Light | 175 | 1 heavy | a big gun on a small frame |
| Hornet | Medium | 450 | 2 light | quick skirmisher |
| Hippogriff | Medium | 500 | 3 light | steady all-rounder |
| Pegasus | Medium | 300 | 2 light | JUMP + HEAL: a high leap that repairs it |
| Kestrel | Medium | 300 | 2 light | energy shield (150) that refills |
| Heron | Medium | 380 | 2 light | FIELD REPAIR: 5 s of repair for itself and every ally within 18 m |
| Taurus | Medium | 650 | 2 light | CHARGE: head down, rams the first mech in its way -- harder the longer it charged |
| Everest | Heavy | 1000 | 2 heavy | physical front shield, slowest |
| Vesuvius | Heavy | 850 | 3 heavy | the most firepower |
| Denali | Heavy | 900 | 2 heavy | ANCHOR (toggle): plants at once, frees 3 s after the second press; 80% less damage taken, 30% more dealt |
| Kanchenjunga | Heavy | 950 | 2 heavy | AVALANCHE: leaps, and lands as a shockwave through enemies within 12 m that slows them |
| Eiger | Heavy | 850 | 2 heavy | WALL (2 charges): a 6 m barrier ahead for 8 s that stops shots, beams and mechs both ways |

Heavy weapons hit about twice as hard and fire slower. The "i" next to a mech or weapon in the hangar
has its numbers and lore.

## Controls

| Key | Action |
|---|---|
| W A S D / mouse | move / look |
| Left click | fire all weapons |
| Right click | fire the selected weapons |
| 1 2 3 4 | add / remove a weapon from the selection |
| R | reload |
| Mouse wheel / up, down | mortar range; scope zoom (pilot skill) |
| T | tracer rounds on / off (pilot skill) |
| Space | ability |
| V | cycle the view: center, right shoulder, left shoulder, first person |
| Tab | spectate the next mech |
| Esc | pause |

Mouse sensitivity, view, graphics and audio are under SETTINGS.

## Build from source

Godot 4.6.3, in this folder: `godot --headless --import`, then `godot .` to play. Run the import again
after every pull: the game doesn't import new art itself, so a new mech's textures go missing without it. Tests,
releases and the code's layout are in [`docs/DEVELOPING.md`](docs/DEVELOPING.md).

## License

Code and art: MIT ([`LICENSE`](LICENSE)). The engine, font and sound effects keep their own terms
([`THIRD_PARTY.md`](THIRD_PARTY.md)). The music is NOT MIT: it was generated with Eleven Music (created in
collaboration with ElevenLabs) and is for non-commercial use only ([`audio/music/LICENSE-MUSIC`](audio/music/LICENSE-MUSIC)).
