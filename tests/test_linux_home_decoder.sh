#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d /tmp/uxplay-linux-home-decoder-test.XXXXXX)"
launcher_pid=""
cleanup() {
    if [[ -n "$launcher_pid" ]] && kill -0 "$launcher_pid" 2>/dev/null; then
        kill -TERM "$launcher_pid" 2>/dev/null || true
        wait "$launcher_pid" 2>/dev/null || true
    fi
    rm -rf -- "$test_root"
}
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

cat >"$test_root/tools/uname" <<'INNER_EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == "-m" ]]; then
    echo aarch64
else
    /usr/bin/uname "$@"
fi
INNER_EOF
chmod 0755 "$test_root/tools/uname"

cat >"$test_root/tools/kmsprint" <<'INNER_EOF'
#!/usr/bin/env bash
cat "$UXPLAY_FAKE_KMS_MODES"
INNER_EOF
chmod 0755 "$test_root/tools/kmsprint"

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
printf '0 1280x720@60.00\n' >"$test_root/kms-modes"
env \
    PATH="$test_root/tools:$PATH" \
    UXPLAY_DRM_ROOT="$test_root/drm" \
    UXPLAY_DRI_ROOT="$test_root/dri" \
    UXPLAY_ASOUND_ROOT="$test_root/asound" \
    UXPLAY_FAKE_ARGS="$args" \
    UXPLAY_FAKE_KMS_MODES="$test_root/kms-modes" \
    UXPLAY_DISPLAY_POLL_SECONDS=1 \
    UXPLAY_LOG_FILE="$test_root/uxplay.log" \
    "$test_root/package/uxplay-home" >/dev/null 2>&1 &
launcher_pid=$!
for _ in {1..10}; do
    [[ -r "$args" ]] && break
    sleep 1
done
kill -TERM "$launcher_pid" 2>/dev/null || true
wait "$launcher_pid" 2>/dev/null || true

grep -q -- '-v4l2 -vc identity -bt709 -srgb no' "$args"
grep -q -- '-s 1920x1080' "$args"
grep -q -- '-custom AVC:1080,720;HEVC:0;VP9:0;AV1:0' "$args"
grep -q -- '-fps 30' "$args"

rm -f "$args"
printf '0 1920x1080@60.00\n' >"$test_root/kms-modes"
env \
    PATH="$test_root/tools:$PATH" \
    UXPLAY_DRM_ROOT="$test_root/drm" \
    UXPLAY_DRI_ROOT="$test_root/dri" \
    UXPLAY_ASOUND_ROOT="$test_root/asound" \
    UXPLAY_FAKE_ARGS="$args" \
    UXPLAY_FAKE_KMS_MODES="$test_root/kms-modes" \
    UXPLAY_DISPLAY_POLL_SECONDS=1 \
    UXPLAY_LOG_FILE="$test_root/uxplay.log" \
    "$test_root/package/uxplay-home" >/dev/null 2>&1 &
launcher_pid=$!
for _ in {1..10}; do
    [[ -r "$args" ]] && break
    sleep 1
done
kill -TERM "$launcher_pid" 2>/dev/null || true
wait "$launcher_pid" 2>/dev/null || true

grep -q -- '-custom AVC:1080,1080;HEVC:0;VP9:0;AV1:0' "$args"
grep -q -- '-fps 60' "$args"

# Debian Bookworm has modetest rather than kmsprint.  The selected connector
# supports only 720p60: a different output and 1080i60 must not raise its limit.
cat >"$test_root/tools/modetest" <<'INNER_EOF'
#!/usr/bin/env bash
[[ "$*" == "-D $UXPLAY_DRI_ROOT/card0 -c" ]] || exit 1
cat "$UXPLAY_FAKE_MODETEST"
INNER_EOF
chmod 0755 "$test_root/tools/modetest"
cat >"$test_root/modetest-modes" <<'INNER_EOF'
Connectors:
id encoder status name size (mm) modes encoders
29 28 connected HDMI-A-1 160x90 3 28
  modes:
    index name refresh (Hz) hdisp hss hse htot vdisp vss vse vtot
  #0 1920x1080 30.00 1920 2008 2052 2200 1080 1084 1089 1125 74250 flags: phsync, pvsync; type: preferred, driver
  #1 1280x720 59.94 1280 1390 1430 1650 720 725 730 750 74176 flags: phsync, pvsync; type: driver
  #2 1920x1080i 60.00 1920 2008 2052 2200 1080 1084 1094 1125 74250 flags: phsync, pvsync, interlace; type: driver
  props:
    1 EDID:
      flags: immutable blob
30 27 connected DP-1 160x90 1 27
  modes:
  #0 1920x1080 60.00 1920 2008 2052 2200 1080 1084 1089 1125 148500 flags: phsync, pvsync; type: preferred, driver
INNER_EOF

check_modetest_profile() {
    local expected_profile="$1" expected_fps="$2"
    rm -f "$args"
    env \
        PATH="$test_root/tools:$PATH" \
        UXPLAY_DRM_ROOT="$test_root/drm" \
        UXPLAY_DRI_ROOT="$test_root/dri" \
        UXPLAY_ASOUND_ROOT="$test_root/asound" \
        UXPLAY_FAKE_ARGS="$args" \
        UXPLAY_FAKE_KMS_MODES="$test_root/kms-modes" \
        UXPLAY_FAKE_MODETEST="$test_root/modetest-modes" \
        UXPLAY_LOG_FILE="$test_root/uxplay.log" \
        UXPLAY_DISPLAY_POLL_SECONDS=1 \
        "$test_root/package/uxplay-home" >"$test_root/launcher.out" 2>&1 &
    launcher_pid=$!
    for _ in {1..10}; do
        [[ -r "$args" ]] && break
        sleep 1
    done
    kill -TERM "$launcher_pid" 2>/dev/null || true
    wait "$launcher_pid" 2>/dev/null || true
    launcher_pid=""
    grep -q -- "-custom $expected_profile" "$args"
    grep -q -- "-fps $expected_fps" "$args"
}

check_modetest_profile 'AVC:1080,720;HEVC:0;VP9:0;AV1:0' 30

cat >"$test_root/modetest-modes" <<'INNER_EOF'
Connectors:
id encoder status name size (mm) modes encoders
29 28 connected HDMI-A-1 160x90 1 28
  modes:
  #0 1920x1080 59.94 1920 2008 2052 2200 1080 1084 1089 1125 148352 flags: phsync, pvsync; type: preferred, driver
INNER_EOF
check_modetest_profile 'AVC:1080,1080;HEVC:0;VP9:0;AV1:0' 60

# A failed query provides no evidence for 60 fps, even if kmsprint lists it.
rm -f "$test_root/modetest-modes"
check_modetest_profile 'AVC:1080,0;HEVC:0;VP9:0;AV1:0' 30

echo "linux home decoder test: PASS"
