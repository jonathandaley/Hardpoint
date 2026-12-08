# Weapon sustained DPS vs range (T539)

Measured in the engine (`python3 tools/weapon_dps_range.py`): an Elite bot holds the trigger 60 s at a mech-sized target (no shields, no skills / powerups) at each distance; reloads, spread, falloff, travel time, splash and lock time all count. Each cell: **still** / strafing target (walks left / right across the line of fire, turning every 1.5 s); the median of 3 runs. Blank = past 95% of the weapon's range (bots don't fire there); "-" = no run.

## Light

| weapon | 10 m | 30 m | 60 m | 110 m | 180 m |
|---|--:|--:|--:|--:|--:|
| RIFLE LT | **7.4** / 7.3 | **7.8** / 4.6 | **5.3** / 2.0 |  |  |
| SNIPER LT | **11.3** / 11.3 | **12.0** / 12.0 | **11.3** / 8.0 | **11.3** / 4.0 | **12.0** / 1.6 |
| MG LT | **9.6** / 9.2 | **6.7** / 6.4 | **2.4** / 0.9 |  |  |
| SHOTGUN LT | **16.0** / 19.0 | **8.1** / 2.7 |  |  |  |
| MISSILE LT | **10.0** / 8.1 |  |  |  |  |
| ROCKET LT | **3.0** / 3.0 | **3.0** / 3.0 | **3.0** / 3.0 | **3.0** / 3.0 |  |
| LASER LT | **2.9** / 2.9 | **3.0** / 3.0 | **2.9** / 2.9 | **3.0** / 3.0 |  |
| ARC LT | **8.5** / 8.5 | **6.6** / 6.6 | **3.4** / 3.2 |  |  |
| INFERNO LT | **14.7** / 14.7 |  |  |  |  |

## Heavy

| weapon | 10 m | 30 m | 60 m | 110 m | 180 m |
|---|--:|--:|--:|--:|--:|
| RIFLE HV | **6.7** / 6.7 | **7.5** / 3.7 | **5.2** / 0.6 |  |  |
| SNIPER HV | **12.0** / 12.0 | **13.0** / 13.5 | **13.0** / 9.0 | **13.0** / 7.0 | **14.0** / 4.0 |
| MG HV | **18.9** / 18.4 | **16.1** / 12.3 | **5.7** / 2.4 |  |  |
| SHOTGUN HV | **33.2** / 42.1 | **5.2** / 2.2 |  |  |  |
| MISSILE HV | **13.5** / 11.2 |  |  |  |  |
| LASER HV | **5.5** / 5.5 | **5.7** / 5.7 | **5.4** / 5.4 | **5.8** / 5.8 |  |
| ARC HV | **12.4** / 12.4 | **9.6** / 9.7 | **4.9** / 4.9 |  |  |
| MORTAR HV | **16.8** / 8.1 | **17.6** / 13.0 | **17.2** / 13.2 | **13.9** / 12.9 |  |
| INFERNO HV | **32.5** / 32.5 |  |  |  |  |
| ORBITAL HV | **14.8** / 12.2 | **12.5** / 10.3 | **16.7** / 11.9 | **8.1** / 10.3 | **11.1** / 10.1 |
| SWARM HV | **3.8** / 4.0 | **3.7** / 4.0 | **4.4** / 4.3 | **4.2** / 4.6 | **3.2** / 3.1 |
| PATIENCE HV | **8.7** / 8.7 | **8.7** / 8.7 | **8.7** / 8.7 | **8.7** / 4.5 | **8.7** / 8.7 |


## Reading it (2026-12-08 re-measure, after T594-T607; first run 2026-11-20)

- One 60 s bot duel swings a lot even as a median of three: read differences under ~30% as noise.
- Moved as the balance rounds meant: rifles up (T595: HV 4.8 -> 6.7, LT 5.5 -> 7.4 at 10 m), arc down (T594: HV 14.6 -> 12.4), orbital down with its 350 -> 250 strike (T540: 8-17, was 13-17).
- Visible-body hits (T596 / T605) show at the edges: shotgun HV 22 -> 33 at 10 m, MG HV 13 -> 16 at 30 m, and Patience against a strafing target past 60 m is no longer 0 (4.5-8.7).
- Short reach still falls off a cliff: shotguns, missiles and Inferno only count at 10 m; rifles and MGs fade by 60 m.
- Steady at every distance: Laser (~3 LT / ~5.5 HV), Mortar (14-18), Patience (~8.7), Sniper (11-14 still; strafing halves it past 60 m).
- ROCKET LT is now a steady 3.0 everywhere (the first run's erratic 0.1 / 0.0 cells are gone); SWARM HV is still only ~3-4 DPS at any range.
