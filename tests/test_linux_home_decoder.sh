#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d /tmp/uxplay-linux-home-decoder-test.XXXXXX)"
cleanup() { rm -rf -- "$test_root"; }
trap cleanup EXIT

mkdir -p \
    "$test_root/package/bin" \
    "$test_root/tools" \
    "$test_root/drm/card0-HDMI-A-1" \
    "$test_root/dri" \
    "$test_root/asound/card0/pcm3p/sub0"
cp "$repo/uxplay-home" "$test_root/package/uxplay-home"

cat >"$test_root/package/bin/uxplay" <<'INNER_EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$UXPLAY_FAKE_ARGS"
trap 'exit 0' TERM INT HUP
while true; do sleep 1; done
INNER_EOF
chmod 0755 "$test_root/package/bin/uxplay"

cat >"$test_root/tools/gst-inspect-1.0" <<'INNER_EOF'
#!/usr/bin/env bash
case "${1:-}" in
    v4l2h264dec|kmssink|alsasink|avdec_h264) exit 0 ;;
    *) exit 1 ;;
esac
INNER_EOF
chmod 0755 "$test_root/tools/gst-inspect-1.0"

printf 'connected\n' >"$test_root/drm/card0-HDMI-A-1/status"
printf '3840x2160\n1920x1080\n' >"$test_root/drm/card0-HDMI-A-1/modes"
printf 'fake\n' >"$test_root/dri/card0"
printf 'PCH\n' >"$test_root/asound/card0/id"
cat >"$test_root/asound/card0/eld#2.3" <<'INNER_EOF'
monitor_present         1
eld_valid               1
monitor_name            Test TV
INNER_EOF
printf 'state: closed\n' >"$test_root/asound/card0/pcm3p/sub0/status"

args="$test_root/args"
rm -f "$args"
env \
    PATH="$test_root/tools:$PATH" \
    UXPLAY_DRM_ROOT="$test_root/drm" \
    UXPLAY_DRI_ROOT="$test_root/dri" \
    UXPLAY_ASOUND_ROOT="$test_root/asound" \
    UXPLAY_DECODER=v4l2h264dec \
    UXPLAY_FAKE_ARGS="$args" \
    UXPLAY_DISPLAY_POLL_SECONDS=1 \
    UXPLAY_LOG_FILE="$test_root/uxplay.log" \
    "$test_root/package/uxplay-home" >/dev/null 2>&1 &
launcher_pid=$!
sleep 1
kill -TERM "$launcher_pid" 2>/dev/null || true
wait "$launcher_pid" 2>/dev/null || true

grep -q -- '-v4l2 -vc identity -bt709 -srgb no' "$args"
grep -q -- '-s 1920x1080' "$args"

echo "linux home decoder test: PASS"
