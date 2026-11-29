# UxPlay on an AMD64 home server

This package targets Debian Bookworm on `amd64`/`x86_64`. It cannot run on an
ARM64 Raspberry Pi; use the `linux-arm64` package there.

## Install

From the extracted package directory:

```sh
./install.sh
```

For a package update after dependencies are installed:

```sh
./install.sh --no-deps
```

If `apt-get update` is blocked by an unrelated third-party repository and the
Debian package indexes are already current, install from those indexes with:

```sh
./install.sh --no-update
```

Unlike `--no-deps`, this still installs every GStreamer runtime dependency.

## Headless service

The installer copies `uxplay-home.service` to `/etc/systemd/system` and enables
it for subsequent boots, but does not start it immediately. The unit runs
`uxplay-home` as `yarko` with access to `video`, `render`, and `audio` groups,
and is ordered after the network and Home Assistant supervisor. It does not
change Home Assistant, its audio configuration, or the KMS mode.

For a console-free server, disable the display manager and use
`multi-user.target`; no autologin is needed. Home Assistant Supervisor, Docker,
and containerd continue running in that target.

Stop any manually running UxPlay first, then start and inspect the service:

```sh
sudo systemctl start uxplay-home.service
sudo systemctl status uxplay-home.service
journalctl -u uxplay-home.service
```

When HDMI is absent, the service keeps waiting and periodically prints
`Waiting for HDMI/DP hot-plug`. It does not start an AirPlay server until a
connector and usable audio are available. Connecting HDMI later starts UxPlay
without rebooting. Unplugging it stops only the child receiver and waits again.

The launcher itself retries a failed child. Systemd restarts only a failed
launcher; HDMI hot-plug remains the launcher's responsibility. The log file is
`/home/yarko/uxplay.log` by default and is append-only.

## HDMI hot-plug

`uxplay-home` may be started while HDMI/DP is disconnected. It waits for a DRM
connector and valid HDMI audio ELD, then starts UxPlay. If the cable is removed,
the launcher stops only UxPlay, waits for the display to return, and starts it
again with the new EDID. Rebooting the computer is not required.

The automatically selected HDMI PCM must also be free. If another process
(for example Home Assistant audio) owns it, the launcher waits instead of
starting a receiver that cannot output sound. If another process takes the PCM
while UxPlay is running, the launcher stops UxPlay and resumes automatically
after the PCM is observed free on two consecutive polls. It never stops the
other process or forces it to release PCM. This reduces retries during brief
device closures; it does not reserve the device against other applications.

The launcher can be used directly from the extracted package:

```sh
./uxplay-home --diagnose
./uxplay-home --debug
```

`./install.sh` installs the GStreamer runtime dependencies and copies the same
launcher to `/usr/local/bin/uxplay-home`.

Check the current state without starting the receiver:

```sh
./uxplay-home --diagnose
```

Start the receiver with debug logging:

```sh
./uxplay-home --debug
```

The default video output is `kmssink`. The default `auto` audio backend prefers
a reachable PulseAudio server with a usable default sink, then falls back to
the ALSA HDMI device selected from `/proc/asound/*/eld*`. For a server whose
default sink cannot be queried, successful connection alone does not confirm
physical audio output. Both backends may be overridden:

```sh
uxplay-home --video-sink glimagesink
uxplay-home --alsa-device plughw:CARD=PCH,DEV=3
```

With a connected display but invalid ELD, the automatic ALSA path waits for
ELD. `--alsa-device` selects an explicit output even before ELD is valid;
`--diagnose` reports the connector's `enabled` and DPMS status. To check the
audio path without automatic restart on failure:

```sh
uxplay-home --audio-backend alsa --alsa-device plughw:CARD=PCH,DEV=3 --diagnose
uxplay-home --audio-backend alsa --alsa-device plughw:CARD=PCH,DEV=3 --restart-on-failure 0
```

For recognized `hw`/`plughw` devices, the launcher derives the PCM status path
from `CARD`/`DEV` and checks for a foreign owner. Custom endpoints without an
available proc status remain unchecked. A `ready` diagnostic does not prove
the TV will receive sound; check ELD and playback after UxPlay starts. The
launcher does not change the KMS display mode or other processes' audio
settings to make ELD valid.

Useful controls:

- `--require-hdmi-audio 0` allows a display with no HDMI audio ELD.
- `--display-poll-seconds 2` changes the hot-plug polling interval.
- `--log-file ~/uxplay.log` selects the append-only log file.
- `--decoder avdec_h264` forces software H.264 decoding.
- `--audio-backend pulse --pulse-server URI` uses PulseAudio when available.
- `--restart-on-failure 0` disables automatic restart after an unexpected
  UxPlay exit. It is enabled by default.
- `--restart-delay-seconds 5` changes the delay before that restart.

The launcher derives separate 30 fps and 60 fps HLS limits from the display
modes reported by DRM/KMS. Mirroring uses 60 fps only when the selected
resolution is advertised at 59 Hz or faster; otherwise it uses 30 fps.
The Debian package `libdrm-tests` supplies `modetest` for this read-only query.
`kms++-utils` is not required on AMD64. Without either `modetest` or `kmsprint`,
the launcher conservatively selects 30 fps and does not advertise 60 fps HLS.

KMS output requires access to `/dev/dri/card*`; ALSA output requires access to
`/dev/snd/*`. The service user therefore normally belongs to the `video`,
`render`, and `audio` groups. A running desktop compositor may own KMS and must
be accounted for when the final service is configured.
