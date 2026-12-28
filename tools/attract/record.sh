#!/bin/bash
# T792: records the title reel -> attract/NN_Map.reel (state, not pixels: the camera, the netcode's snapshots and
# broadcast RPCs per 30 fps frame; the title replays them live, AttractReel.gd). Under xvfb, 20-60 minutes (retakes).
# ATTRACT_STAGE=<Map> records just that map. Re-run when a mech, map or ability changes shape (attract_reel goes red).
set -e
cd "$(dirname "$0")/../.."
UD=$PWD/build/attract/userdata; mkdir -p "$UD"
export XDG_DATA_HOME=$UD
# a full run replaces the set (the title plays every attract/*.reel: a renumbered or dropped stage must not linger)
[ -z "$ATTRACT_STAGE" ] && rm -f attract/*.reel
# T798: rendered (xvfb), never --headless: a headless run of the same seed plays out differently (its snow, effects
# and map prebuild are off), so the critic would judge a match the render never shows. ATTRACT_FRAMES=1 also saves
# the frames (build/attract/frames) and a picture sheet per shot (build/attract/sheets) for the visual review.
xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --path . --resolution 1280x720 --audio-driver Dummy --fixed-fps 30 \
	res://tools/attract/director.tscn
ls -la attract/
