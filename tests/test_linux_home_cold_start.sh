#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d /tmp/uxplay-home-cold-start.XXXXXX)"
trap 'rm -rf -- "$test_root"' EXIT

mkdir -p "$test_root/package/bin" "$test_root/tools" \
    "$test_root/drm/card0-HDMI-A-1" "$test_root/dri" \
    "$test_root/asound/card0/pcm3p/sub0" "$test_root/runtime/pulse"
cp "$repo/uxplay-home" "$test_root/package/uxplay-home"

cat >"$test_root/package/bin/uxplay" <<'INNER_EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$UXPLAY_TEST_ARGS"
INNER_EOF
chmod 0755 "$test_root/package/bin/uxplay"

cat >"$test_root/tools/gst-inspect-1.0" <<'INNER_EOF'
#!/usr/bin/env bash
case "$1" in
    avdec_h264|kmssink|alsasink|pulsesink) exit 0 ;;
    *) exit 1 ;;
esac
INNER_EOF
cat >"$test_root/tools/gst-launch-1.0" <<'INNER_EOF'
#!/usr/bin/env bash
if [[ "${UXPLAY_TEST_DEFAULT_PULSE:-0}" == 1 ]]; then
    [[ "$*" != *"server="* ]]
    exit
fi
[[ "$*" == *"server=$UXPLAY_TEST_SOCKET"* ]]
INNER_EOF
cat >"$test_root/tools/pactl" <<'INNER_EOF'
#!/usr/bin/env bash
[[ -r "$UXPLAY_TEST_PACTL" ]] || exit 1
cat "$UXPLAY_TEST_PACTL"
INNER_EOF
cat >"$test_root/tools/wpctl" <<'INNER_EOF'
#!/usr/bin/env bash
cat "$UXPLAY_TEST_WPCTL"
INNER_EOF
chmod 0755 "$test_root/tools/"*

printf 'connected\n' >"$test_root/drm/card0-HDMI-A-1/status"
printf 'disabled\n' >"$test_root/drm/card0-HDMI-A-1/enabled"
printf 'Off\n' >"$test_root/drm/card0-HDMI-A-1/dpms"
printf '1920x1080\n' >"$test_root/drm/card0-HDMI-A-1/modes"
printf 'fake DRM card\n' >"$test_root/dri/card0"
printf 'PCH\n' >"$test_root/asound/card0/id"
cat >"$test_root/asound/card0/eld#2.3" <<'INNER_EOF'
monitor_present 0
eld_valid 0
INNER_EOF
printf 'closed\n' >"$test_root/asound/card0/pcm3p/sub0/status"

export PATH="$test_root/tools:$PATH"
export XDG_RUNTIME_DIR="$test_root/runtime"
export UXPLAY_TEST_SOCKET="$XDG_RUNTIME_DIR/pulse/native"
export UXPLAY_TEST_WPCTL="$test_root/wpctl.out"
export UXPLAY_TEST_PACTL="$test_root/pactl.out"
export UXPLAY_TEST_ARGS="$test_root/uxplay.args"
args=(--drm-root "$test_root/drm" --dri-root "$test_root/dri"
      --asound-root "$test_root/asound" --log-file "$test_root/uxplay.log")

"$test_root/package/uxplay-home" "${args[@]}" --audio-backend alsa \
    --alsa-device plughw:CARD=PCH,DEV=3 --diagnose >"$test_root/forced.out"
grep -q 'DRM enabled:  disabled' "$test_root/forced.out"
grep -q 'DRM DPMS:     Off' "$test_root/forced.out"
grep -q 'ALSA output: plughw:CARD=PCH,DEV=3' "$test_root/forced.out"
grep -q 'Status:       ready' "$test_root/forced.out"
"$test_root/package/uxplay-home" "${args[@]}" --audio-backend alsa \
    --alsa-device=plughw:CARD=PCH,DEV=3 --diagnose >"$test_root/forced-equals.out"
grep -q 'ALSA output: plughw:CARD=PCH,DEV=3' "$test_root/forced-equals.out"
"$test_root/package/uxplay-home" "${args[@]}" --audio-backend alsa \
    --alsa-device plughw:CARD=PCH,DEV=3 >"$test_root/start.out"
grep -Fq -- '-as alsasink device=plughw:CARD=PCH,DEV=3' "$UXPLAY_TEST_ARGS"

rm "$UXPLAY_TEST_ARGS"
if "$test_root/package/uxplay-home" "${args[@]}" --audio-backend alsa \
    --no-wait >"$test_root/missing-eld.out" 2>&1; then
    printf 'Launcher unexpectedly started without ELD or explicit audio device\n' >&2
    exit 1
fi
grep -q 'audio=unavailable' "$test_root/missing-eld.out"
[[ ! -e "$UXPLAY_TEST_ARGS" ]]

python3 - "$UXPLAY_TEST_SOCKET" <<'PY'
import socket
import sys

s = socket.socket(socket.AF_UNIX)
s.bind(sys.argv[1])
s.close()
PY
cat >"$UXPLAY_TEST_WPCTL" <<'INNER_EOF'
Audio
 ├─ Sinks:
 │  *  45. Built-in Audio Digital Stereo (HDMI)
 ├─ Sink endpoints:
Settings
         0. Audio/Sink    auto_null
INNER_EOF
"$test_root/package/uxplay-home" "${args[@]}" --audio-backend auto \
    --diagnose >"$test_root/pulse.out"
grep -Fq "Audio backend: pulse ($UXPLAY_TEST_SOCKET)" "$test_root/pulse.out"
grep -q 'Status:       ready' "$test_root/pulse.out"
"$test_root/package/uxplay-home" "${args[@]}" --audio-backend auto \
    >"$test_root/pulse-start.out"
grep -Fq -- "-as pulsesink server=$UXPLAY_TEST_SOCKET" "$UXPLAY_TEST_ARGS"

export UXPLAY_TEST_DEFAULT_PULSE=1
rm "$UXPLAY_TEST_ARGS"
"$test_root/package/uxplay-home" "${args[@]}" --audio-backend auto \
    --diagnose >"$test_root/default-pulse.out"
grep -Fq 'Audio backend: pulse (default)' "$test_root/default-pulse.out"
grep -q 'Status:       ready' "$test_root/default-pulse.out"
"$test_root/package/uxplay-home" "${args[@]}" --audio-backend auto \
    >"$test_root/default-pulse-start.out"
grep -Fq -- '-as pulsesink' "$UXPLAY_TEST_ARGS"
! grep -Fq -- 'server=' "$UXPLAY_TEST_ARGS"
unset UXPLAY_TEST_DEFAULT_PULSE

cat >"$UXPLAY_TEST_WPCTL" <<'INNER_EOF'
Audio
 ├─ Sinks:
 │  *  47. Dummy Output
 ├─ Sink endpoints:
INNER_EOF
rm "$UXPLAY_TEST_ARGS"
if "$test_root/package/uxplay-home" "${args[@]}" --audio-backend auto \
    --no-wait >"$test_root/dummy.out" 2>&1; then
    printf 'Launcher unexpectedly accepted dummy PulseAudio sink\n' >&2
    exit 1
fi
grep -q 'backend=alsa' "$test_root/dummy.out"
[[ ! -e "$UXPLAY_TEST_ARGS" ]]

printf 'Default Sink: alsa_output.hdmi\n' >"$UXPLAY_TEST_PACTL"
"$test_root/package/uxplay-home" "${args[@]}" --audio-backend auto \
    --diagnose >"$test_root/pactl-hdmi.out"
grep -Fq "Audio backend: pulse ($UXPLAY_TEST_SOCKET)" "$test_root/pactl-hdmi.out"
printf 'Default Sink: auto_null\n' >"$UXPLAY_TEST_PACTL"
"$test_root/package/uxplay-home" "${args[@]}" --audio-backend auto \
    --diagnose >"$test_root/pactl-dummy.out"
grep -Fq 'Audio backend: alsa' "$test_root/pactl-dummy.out"
grep -q 'Status:       waiting for display/audio' "$test_root/pactl-dummy.out"

echo 'linux home ELD cold-start test: PASS'
