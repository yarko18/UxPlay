#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d /tmp/uxplay-linux-home-args-test.XXXXXX)"
pulse_a="$(mktemp -d /tmp/pulse-uxplay-test-a.XXXXXX)"
pulse_b="$(mktemp -d /tmp/pulse-uxplay-test-b.XXXXXX)"
cleanup() { rm -rf -- "$test_root" "$pulse_a" "$pulse_b"; }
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
    avdec_h264|kmssink|alsasink|pulsesink) exit 0 ;;
    *) exit 1 ;;
esac
INNER_EOF
chmod 0755 "$test_root/tools/gst-inspect-1.0"

cat >"$test_root/tools/gst-launch-1.0" <<'INNER_EOF'
#!/usr/bin/env bash
if [[ "$*" == *"pulsesink"* ]]; then
    case "$*" in
        *"/tmp/pulse-uxplay-test"*) exit 0 ;;
        *) [[ -e "$UXPLAY_TEST_PULSE_AVAILABLE" ]] || exit 1; exit 0 ;;
    esac
fi
exit 1
INNER_EOF
chmod 0755 "$test_root/tools/gst-launch-1.0"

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

base_args=(
    --drm-root "$test_root/drm"
    --dri-root "$test_root/dri"
    --asound-root "$test_root/asound"
    --display-poll-seconds 1
    --log-file "$test_root/uxplay.log"
)

# Unknown arguments are errors.
set +e
env PATH="$test_root/tools:$PATH" \
    "$test_root/package/uxplay-home" "${base_args[@]}" --bogus-argument \
    >"$test_root/unknown.out" 2>&1
status=$?
set -e
[[ "$status" -ne 0 ]]
grep -q 'Unknown argument: --bogus-argument' "$test_root/unknown.out"

# Explicit PulseAudio backend uses pulsesink.
args_file="$test_root/args-pulse"
rm -f "$args_file"
touch "$test_root/pulse.available"
env PATH="$test_root/tools:$PATH" \
    UXPLAY_FAKE_ARGS="$args_file" \
    UXPLAY_TEST_PULSE_AVAILABLE="$test_root/pulse.available" \
    "$test_root/package/uxplay-home" "${base_args[@]}" \
    --audio-backend pulse --pulse-server /tmp/uxplay-test-pulse \
    >/dev/null 2>&1 &
launcher_pid=$!
sleep 1
kill -TERM "$launcher_pid" 2>/dev/null || true
wait "$launcher_pid" 2>/dev/null || true
grep -q -- '-as pulsesink server=/tmp/uxplay-test-pulse' "$args_file"

# Auto falls back to ALSA when PulseAudio is unavailable.
env PATH="$test_root/tools:$PATH" \
    UXPLAY_FAKE_ARGS="$test_root/args-auto" \
    "$test_root/package/uxplay-home" "${base_args[@]}" \
    --audio-backend auto \
    >/dev/null 2>&1 &
launcher_pid=$!
sleep 1
kill -TERM "$launcher_pid" 2>/dev/null || true
wait "$launcher_pid" 2>/dev/null || true
grep -q -- '-as alsasink device=plughw:CARD=PCH,DEV=3' "$test_root/args-auto"

# Multiple PulseAudio servers require an explicit choice in noninteractive mode.
touch "$test_root/pulse.available"
python3 - "$pulse_a/native" "$pulse_b/native" <<'PY'
import os, socket, sys
for path in sys.argv[1:]:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
    s = socket.socket(socket.AF_UNIX)
    s.bind(path)
    s.close()
PY
set +e
env PATH="$test_root/tools:$PATH" \
    UXPLAY_TEST_PULSE_AVAILABLE="$test_root/pulse.available" \
    "$test_root/package/uxplay-home" "${base_args[@]}" \
    --audio-backend auto \
    >"$test_root/multiple.out" 2>&1 < /dev/null
status=$?
set -e
[[ "$status" -ne 0 ]]
grep -q 'Multiple PulseAudio servers found' "$test_root/multiple.out"

echo "linux home args test: PASS"