#!/bin/bash
# T792: records the title reel -> attract/NN_Map.reel (state, not pixels: the camera, the netcode's snapshots and
# broadcast RPCs per 30 fps frame; the title replays them live, AttractReel.gd). Headless, a few minutes.
# ATTRACT_STAGE=<Map> records just that map. Re-run when a mech, map or ability changes shape (attract_reel goes red).
set -e
cd "$(dirname "$0")/../.."
UD=$PWD/build/attract/userdata; mkdir -p "$UD"
export XDG_DATA_HOME=$UD
~/bin/godot --headless --path . --audio-driver Dummy --fixed-fps 30 res://tools/attract/director.tscn
ls -la attract/
