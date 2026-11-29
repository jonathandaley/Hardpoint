#!/bin/sh
# T566: let the web export run from a plain-http page off localhost (a LAN address; T421
# https). Godot's loader refuses any non-secure context, though this no-threads build needs none of
# what that guards -- except the AudioWorklet, which the sound setup calls unguarded (SoundManager
# switches to stream playback there). Fails loudly if a Godot upgrade changes either line.
#   tools/web_http.sh <web export dir>
set -eu
JS="$1/index.js"
for pat in 'if (!Features.isSecureContext()) {' 'GodotAudio.audioPositionWorkletPromise=ctx.audioWorklet.addModule(path);'; do
	grep -qF "$pat" "$JS" || { echo "web_http.sh: '$pat' not in $JS (Godot changed? see T566)"; exit 1; }
done
sed -i -e 's/if (!Features.isSecureContext()) {/if (false \&\& !Features.isSecureContext()) {  \/\/ T566/' \
	-e 's/GodotAudio.audioPositionWorkletPromise=ctx.audioWorklet.addModule(path);/GodotAudio.audioPositionWorkletPromise=ctx.audioWorklet?ctx.audioWorklet.addModule(path):Promise.resolve();/' "$JS"
