#!/usr/bin/env bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
unit="$repo/scripts/linux-amd64/uxplay-home.service"

grep -q '^User=yarko$' "$unit"
grep -q '^Group=yarko$' "$unit"
grep -q '^SupplementaryGroups=video render audio$' "$unit"
grep -q '^WorkingDirectory=/home/yarko$' "$unit"
grep -q '^ExecStart=/usr/local/bin/uxplay-home$' "$unit"
grep -q '^Restart=on-failure$' "$unit"
grep -q '^RestartSec=5$' "$unit"
grep -q '^TimeoutStopSec=15$' "$unit"
grep -q '^WantedBy=multi-user.target$' "$unit"
grep -q '^After=network-online.target hassio-supervisor.service$' "$unit"

grep -q '/etc/systemd/system/uxplay-home.service' "$repo/scripts/linux-amd64/install.sh"
grep -q 'systemctl enable uxplay-home.service' "$repo/scripts/linux-amd64/install.sh"
! grep -q 'systemctl enable --now' "$repo/scripts/linux-amd64/install.sh"
grep -q 'uxplay-home.service' "$repo/scripts/linux-amd64/build.sh"

if command -v systemd-analyze >/dev/null 2>&1 && [[ -x /usr/local/bin/uxplay-home ]]; then
    systemd-analyze verify "$unit"
fi

echo "linux home service test: PASS"
