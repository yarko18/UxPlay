#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d /tmp/uxplay-linux-home-audio-test.XXXXXX)"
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
trap 'exit 0' TERM INT HUP
while true; do sleep 1; done
INNER_EOF
chmod 0755 "$test_root/package/bin/uxplay"

cat >"$test_root/tools/gst-inspect-1.0" <<'INNER_EOF'
#!/usr/bin/env bash
case "${1:-}" in
    avdec_h264|kmssink) exit 0 ;;
    *) exit 1 ;;
esac
INNER_EOF
chmod 0755 "$test_root/tools/gst-inspect-1.0"

printf 'connected\n' >"$test_root/drm/card0-HDMI-A-1/status"
printf '1920x1080\n' >"$test_root/drm/card0-HDMI-A-1/modes"
printf 'fake\n' >"$test_root/dri/card0"
printf 'PCH\n' >"$test_root/asound/card0/id"

cat >"$test_root/asound/card0/eld#2.3" <<'INNER_EOF'
monitor_present         1
eld_valid               1
monitor_name            Test TV
INNER_EOF
printf 'state: closed\n' >"$test_root/asound/card0/pcm3p/sub0/status"

common_env=(
    PATH="$test_root/tools:$PATH"
    UXPLAY_DRM_ROOT="$test_root/drm"
    UXPLAY_DRI_ROOT="$test_root/dri"
    UXPLAY_ASOUND_ROOT="$test_root/asound"
)

set +e
env "${common_env[@]}" UXPLAY_REQUIRE_HDMI_AUDIO=0 \
    "$test_root/package/uxplay-home" --diagnose \
    >"$test_root/missing-alsasink.out" 2>&1
status=$?
set -e
[[ "$status" -ne 0 ]]
grep -q "alsasink is unavailable" "$test_root/missing-alsasink.out"

rm -f "$test_root/asound/card0/eld#2.3"
env "${common_env[@]}" UXPLAY_REQUIRE_HDMI_AUDIO=0 \
    "$test_root/package/uxplay-home" --diagnose \
    >"$test_root/no-audio.out" 2>&1
grep -q 'Status:       ready' "$test_root/no-audio.out"

cat >"$test_root/asound/card0/eld#2.3" <<'INNER_EOF'
monitor_present         1
eld_valid               1
monitor_name            Test TV
INNER_EOF
printf 'state: RUNNING\nowner_pid: 42\n' >"$test_root/asound/card0/pcm3p/sub0/status"
set +e
env "${common_env[@]}" UXPLAY_REQUIRE_HDMI_AUDIO=0 \
    "$test_root/package/uxplay-home" --diagnose \
    >"$test_root/busy-pcm.out" 2>&1
status=$?
set -e
[[ "$status" -ne 0 ]]
grep -q "HDMI PCM is already in use" "$test_root/busy-pcm.out"

echo "linux home audio validation test: PASS"
