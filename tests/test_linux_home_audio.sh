#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d /tmp/uxplay-linux-home-audio-test.XXXXXX)"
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
echo "$$" >"$UXPLAY_FAKE_PID"
echo start >>"$UXPLAY_FAKE_STARTS"
trap 'exit 0' TERM INT HUP
while true; do sleep 1; done
INNER_EOF
chmod 0755 "$test_root/package/bin/uxplay"

cat >"$test_root/tools/gst-inspect-1.0" <<'INNER_EOF'
#!/usr/bin/env bash
case "${1:-}" in
    avdec_h264|kmssink) exit 0 ;;
    alsasink) [[ -e "$UXPLAY_TEST_ALSASINK" ]] ;;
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
    UXPLAY_DISPLAY_POLL_SECONDS=1
    UXPLAY_FAKE_STARTS="$test_root/starts"
    UXPLAY_FAKE_PID="$test_root/child.pid"
    UXPLAY_LOG_FILE="$test_root/uxplay.log"
    UXPLAY_TEST_ALSASINK="$test_root/alsasink.available"
)

set +e
env "${common_env[@]}" UXPLAY_REQUIRE_HDMI_AUDIO=0 \
    "$test_root/package/uxplay-home" --diagnose \
    >"$test_root/missing-alsasink.out" 2>&1
status=$?
set -e
[[ "$status" -ne 0 ]]
grep -q "alsasink is unavailable" "$test_root/missing-alsasink.out"

touch "$test_root/alsasink.available"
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
printf 'state: RUNNING\nowner_pid   : %s\n' "$$" >"$test_root/asound/card0/pcm3p/sub0/status"
env "${common_env[@]}" UXPLAY_REQUIRE_HDMI_AUDIO=0 \
    "$test_root/package/uxplay-home" --diagnose \
    >"$test_root/busy-pcm.out" 2>&1
grep -q "ALSA PCM:    RUNNING (owner PID: $$)" "$test_root/busy-pcm.out"
grep -q 'Status:       waiting for display/audio' "$test_root/busy-pcm.out"

env "${common_env[@]}" UXPLAY_REQUIRE_HDMI_AUDIO=0 \
    "$test_root/package/uxplay-home" \
    >"$test_root/launcher.out" 2>&1 &
launcher_pid=$!
sleep 2
[[ ! -e "$test_root/starts" ]]
grep -q 'pcm=RUNNING' "$test_root/launcher.out"

printf 'closed\n' >"$test_root/asound/card0/pcm3p/sub0/status"
for _ in {1..10}; do
    [[ -r "$test_root/starts" ]] && break
    sleep 1
done
[[ "$(grep -c '^start$' "$test_root/starts")" -eq 1 ]]
grep -q 'HDMI PCM is free; confirming on the next poll' "$test_root/launcher.out"

printf 'state: RUNNING\nowner_pid   : %s\n' "$(<"$test_root/child.pid")" \
    >"$test_root/asound/card0/pcm3p/sub0/status"
sleep 2
kill -0 "$(<"$test_root/child.pid")"
! grep -q 'HDMI audio was taken by another process' "$test_root/launcher.out"

printf 'state: RUNNING\n' >"$test_root/asound/card0/pcm3p/sub0/status"
sleep 2
[[ "$(grep -c '^start$' "$test_root/starts")" -eq 1 ]]
! grep -q 'HDMI audio was taken by another process' "$test_root/launcher.out"

printf 'state: RUNNING\nowner_pid   : %s\n' "$$" >"$test_root/asound/card0/pcm3p/sub0/status"
for _ in {1..10}; do
    grep -q 'HDMI audio was taken by another process' "$test_root/launcher.out" && break
    sleep 1
done
grep -q 'HDMI audio was taken by another process' "$test_root/launcher.out"
sleep 2
[[ "$(grep -c '^start$' "$test_root/starts")" -eq 1 ]]

printf 'closed\n' >"$test_root/asound/card0/pcm3p/sub0/status"
for _ in {1..10}; do
    [[ "$(grep -c '^start$' "$test_root/starts")" -ge 2 ]] && break
    sleep 1
done
[[ "$(grep -c '^start$' "$test_root/starts")" -eq 2 ]]

kill -TERM "$launcher_pid"
wait "$launcher_pid" 2>/dev/null || true
launcher_pid=""

echo "linux home audio validation test: PASS"
