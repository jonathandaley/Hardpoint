#!/bin/bash
# T789: records the title screen's attract video -> video/attract.ogv (1280x720, 30 fps, the theme's 91.2 s).
# Pass 1 stages the shots in live arenas and saves frames (build/attract/frames, ~0.5 GB); pass 2 crossfades
# them under Movie Maker (project.godot [editor] movie_writer: quality 0.5, ~61 MB -- GitHub refuses files over 100 MB;
# 0.75 made 155 MB, 0.6 85 MB, 0.2 21 MB but blurry: T791). Software GL under xvfb: ~30-40 min in all. Re-run when the art changes.
set -e
cd "$(dirname "$0")/../.."
UD=$PWD/build/attract/userdata; mkdir -p "$UD"
export XDG_DATA_HOME=$UD
rm -rf build/attract/frames
xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --path . --resolution 1280x720 --audio-driver Dummy \
	--fixed-fps 30 res://tools/attract/director.tscn
mkdir -p video
xvfb-run -a -s "-screen 0 1280x720x24" ~/bin/godot --path . --resolution 1280x720 --audio-driver Dummy \
	--write-movie video/attract.ogv --fixed-fps 30 res://tools/attract/compose.tscn
ls -la video/attract.ogv
if [ "$(stat -c %s video/attract.ogv)" -gt 95000000 ]; then echo "attract.ogv is over 95 MB: lower movie_writer/video_quality (GitHub refuses 100 MB)"; exit 1; fi
