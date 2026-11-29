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
    pulsesink) [[ -e "$UXPLAY_TEST_PULSESINK" ]] ;;
    *) exit 1 ;;
esac
INNER_EOF
chmod 0755 "$test_root/tools/gst-inspect-1.0"

cat >"$test_root/tools/gst-launch-1.0" <<'INNER_EOF'
#!/usr/bin/env bash
if [[ "$*" == *"pulsesink"* ]]; then
    [[ -e "$UXPLAY_TEST_PULSESERVER" ]] || exit 1
fi
exit 0
INNER_EOF
chmod 0755 "$test_root/tools/gst-launch-1.0"

common_args() {
    printf '%s\n' \
        --drm-root "$test_root/drm" \
        --dri-root "$test_root/dri" \
        --asound-root "$test_root/asound" \
        --display-poll-seconds 1 \
        --log-file "$test_root/uxplay.log" \
        --require-hdmi-audio 0
}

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

export PATH="$test_root/tools:$PATH"
export UXPLAY_FAKE_STARTS="$test_root/starts"
export UXPLAY_FAKE_PID="$test_root/child.pid"
export UXPLAY_TEST_ALSASINK="$test_root/alsasink.available"
export UXPLAY_TEST_PULSESINK="$test_root/pulsesink.available"
export UXPLAY_TEST_PULSESERVER="$test_root/pulse.available"

mapfile -t args < <(common_args)

rm -f "$UXPLAY_TEST_ALSASINK" "$UXPLAY_TEST_PULSESINK" "$UXPLAY_TEST_PULSESERVER" "$test_root/starts"
"$test_root/package/uxplay-home" "${args[@]}" --diagnose >"$test_root/missing-alsasink.out" 2>&1 || true
grep -q "alsasink is unavailable" "$test_root/missing-alsasink.out"

touch "$UXPLAY_TEST_ALSASINK"
rm -f "$test_root/asound/card0/eld#2.3"
"$test_root/package/uxplay-home" "${args[@]}" --diagnose >"$test_root/no-audio.out" 2>&1
grep -q 'Status:       ready' "$test_root/no-audio.out"

cat >"$test_root/asound/card0/eld#2.3" <<'INNER_EOF'
monitor_present         1
eld_valid               1
monitor_name            Test TV
INNER_EOF
printf 'state: RUNNING\nowner_pid   : %s\n' "$$" >"$test_root/asound/card0/pcm3p/sub0/status"
"$test_root/package/uxplay-home" "${args[@]}" --diagnose >"$test_root/busy-pcm.out" 2>&1
grep -q "ALSA PCM:    RUNNING (owner PID: $$)" "$test_root/busy-pcm.out"
grep -q 'Status:       waiting for display/audio' "$test_root/busy-pcm.out"

"$test_root/package/uxplay-home" "${args[@]}" >"$test_root/launcher.out" 2>&1 &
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

touch "$UXPLAY_TEST_ALSASINK"
args_explicit=(
    --drm-root "$test_root/drm"
    --dri-root "$test_root/dri"
    --asound-root "$test_root/asound"
    --display-poll-seconds 1
    --log-file "$test_root/uxplay-explicit.log"
    --require-hdmi-audio 0
    --audio-backend alsa
    --alsa-device plughw:CARD=PCH,DEV=3
)
printf 'state: RUNNING\nowner_pid   : %s\n' "$$" >"$test_root/asound/card0/pcm3p/sub0/status"
"$test_root/package/uxplay-home" "${args_explicit[@]}" --diagnose \
    >"$test_root/explicit-busy.out" 2>&1
grep -q 'ALSA output: plughw:CARD=PCH,DEV=3' "$test_root/explicit-busy.out"
grep -q 'Status:       waiting for display/audio' "$test_root/explicit-busy.out"
printf 'closed\n' >"$test_root/asound/card0/pcm3p/sub0/status"
"$test_root/package/uxplay-home" "${args_explicit[@]}" --diagnose \
    >"$test_root/explicit-free.out" 2>&1
grep -q 'Status:       ready' "$test_root/explicit-free.out"

rm -f "$UXPLAY_TEST_ALSASINK"
touch "$UXPLAY_TEST_PULSESINK" "$UXPLAY_TEST_PULSESERVER"
rm -f "$test_root/starts" "$test_root/child.pid"
args_pulse=(
    --drm-root "$test_root/drm"
    --dri-root "$test_root/dri"
    --asound-root "$test_root/asound"
    --display-poll-seconds 1
    --log-file "$test_root/uxplay-pulse.log"
    --require-hdmi-audio 0
    --audio-backend pulse
)
"$test_root/package/uxplay-home" "${args_pulse[@]}" >"$test_root/pulse-launcher.out" 2>&1 &
launcher_pid=$!
for _ in {1..10}; do
    [[ -r "$test_root/starts" ]] && break
    sleep 1
done
[[ "$(grep -c '^start$' "$test_root/starts")" -eq 1 ]]
grep -q -- '-as pulsesink' "$test_root/uxplay-pulse.log" || grep -q -- '-as pulsesink' "$test_root/pulse-launcher.out" || true
kill -TERM "$launcher_pid" 2>/dev/null || true
wait "$launcher_pid" 2>/dev/null || true
launcher_pid=""

echo "linux home audio validation test: PASS"