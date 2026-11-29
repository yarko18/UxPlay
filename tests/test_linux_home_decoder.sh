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

args=(
    --drm-root "$test_root/drm"
    --dri-root "$test_root/dri"
    --asound-root "$test_root/asound"
    --display-poll-seconds 1
    --log-file "$test_root/uxplay.log"
    --audio-backend alsa
    --decoder v4l2h264dec
)
args_file="$test_root/args"
rm -f "$args_file"
env PATH="$test_root/tools:$PATH" \
    UXPLAY_FAKE_ARGS="$args_file" \
    "$test_root/package/uxplay-home" "${args[@]}" >/dev/null 2>&1 &
launcher_pid=$!
sleep 1
kill -TERM "$launcher_pid" 2>/dev/null || true
wait "$launcher_pid" 2>/dev/null || true

grep -q -- '-v4l2 -vc identity -bt709 -srgb no' "$args_file"
grep -q -- '-s 1920x1080' "$args_file"

cat >"$test_root/tools/modetest" <<'INNER_EOF'
#!/usr/bin/env bash
[[ "$*" == "-D $UXPLAY_TEST_DRI/card0 -c" ]] || exit 1
cat "$UXPLAY_TEST_MODETEST"
INNER_EOF
chmod 0755 "$test_root/tools/modetest"

check_modetest_profile() {
    local expected_profile="$1" expected_fps="$2"
    rm -f "$args_file"
    env PATH="$test_root/tools:$PATH" \
        UXPLAY_FAKE_ARGS="$args_file" \
        UXPLAY_TEST_DRI="$test_root/dri" \
        UXPLAY_TEST_MODETEST="$test_root/modes.modetest" \
        "$test_root/package/uxplay-home" "${args[@]}" >/dev/null 2>&1 &
    launcher_pid=$!
    sleep 1
    kill -TERM "$launcher_pid" 2>/dev/null || true
    wait "$launcher_pid" 2>/dev/null || true
    grep -q -- "-custom $expected_profile" "$args_file"
    grep -q -- "-fps $expected_fps" "$args_file"
}

cat >"$test_root/modes.modetest" <<'INNER_EOF'
Connectors:
id encoder status name size (mm) modes encoders
29 28 connected HDMI-A-1 890x500 1 94
  modes:
  #0 1920x1080 59.94 1920 2008 2052 2200 1080 1084 1089 1125 148352 flags: phsync, pvsync; type: preferred, driver
INNER_EOF
check_modetest_profile 'AVC:1080,1080;HEVC:0;VP9:0;AV1:0' 60

cat >"$test_root/modes.modetest" <<'INNER_EOF'
Connectors:
id encoder status name size (mm) modes encoders
29 28 connected HDMI-A-1 890x500 3 94
  modes:
  #0 1920x1080 30.00 1920 2008 2052 2200 1080 1084 1089 1125 74250 flags: phsync, pvsync; type: preferred, driver
  #1 1920x1080i 60.00 1920 2008 2052 2200 1080 1084 1094 1125 74250 flags: phsync, pvsync, interlace; type: driver
30 27 connected DP-1 160x90 1 27
  modes:
  #0 1920x1080 60.00 1920 2008 2052 2200 1080 1084 1089 1125 148500 flags: phsync, pvsync; type: preferred, driver
INNER_EOF
check_modetest_profile 'AVC:1080,0;HEVC:0;VP9:0;AV1:0' 30

echo "linux home decoder test: PASS"